"""Exercise the product cache selection and the shared D05 budget without Roblox/network access.

Arguments: repository root and the patched MeshLibrary.client.luau file.
"""
from pathlib import Path
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory

repo, library = map(Path, sys.argv[1:])
existing = runpy.run_path(str(repo/"tests/integration/content05/art_cache_check.py"))
engine=existing["ENGINE"] + '''
local high, touch = false,false
local group={}
function group:FindFirstChild(lod)
    local src=object("StringValue")
    src.Value="FAC-01/"..lod
    return src
end
packets.Parent={FindFirstChild=function() return {
    FindFirstChild=function(_,id) return if id=="FAC-01" then group else nil end
} end}
services.Players={LocalPlayer={FindFirstChildOfClass=function()return {
    GetAttribute=function() return if high then "High" else "Auto" end
}end}}
services.UserInputService={TouchEnabled=false}
services.HttpService.JSONDecode=function(_,v) return {geometry=v,joints={},sourceSha256=v} end
'''
cases='''
local function get(id,lod)
    return acquire.OnInvoke(id,1,lod)
end
local a=get("FAC-01",nil)
assert(a:GetAttribute("ProductMeshLOD")=="LOD1" and a:GetAttribute("ProductSourceSHA")=="FAC-01/LOD1")
high=true
local b=get("FAC-01",nil)
assert(b:GetAttribute("RenderPath")=="GLB_MESHPART" and b:GetAttribute("ProductMeshLOD")=="LOD0")
local second=get("FAC-01","LOD1")
assert(second:GetAttribute("ProductMeshLOD")=="LOD1" and attempts["FAC-01/LOD1"]==1)
services.UserInputService.TouchEnabled=true
local mobile=get("FAC-01","LOD0")
assert(mobile:GetAttribute("ProductMeshLOD")=="LOD1" and occupied==2)
local c=get("FAC-99",nil)
assert(c:GetAttribute("RenderPath")=="NATIVE_PROXY" and c:GetAttribute("ProductSourceSHA")==nil)
second:Destroy(); mobile:Destroy(); a:Destroy(); b:Destroy(); flush()
time+=2
local d=get("FAC-99",nil)
assert(d:GetAttribute("RenderPath")=="GLB_MESHPART" and d:GetAttribute("ProductSourceSHA")==nil)
print("PASS packaged C IDs use independent pinned LODs, mobile clamps LOD1, missing C ID reuses D and global budget")
'''
source=library.read_text()
split=source.index("local acquire = Instance.new")
with TemporaryDirectory() as folder:
    script=Path(folder)/"cache.luau"
    script.write_text(engine+source[:split]+existing["ALLOCATOR"]+source[split:]+cases)
    subprocess.run(["luau",str(script)],check=True)
