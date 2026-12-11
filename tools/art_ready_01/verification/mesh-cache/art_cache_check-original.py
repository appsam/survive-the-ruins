"""Run the actual client cache entry point with a deterministic device-budget fixture."""
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[3]
SOURCE = ROOT / "src/client/art/MeshLibrary.client.luau"

# Visual creation succeeds cheaply until the simulated device memory fills up.
# Exhaustion and permission errors go through the production CreateEditableMesh call.
ENGINE = """
local capacity, occupied, time = 2, 0, 100
local attempts, meshDestroyed, partDestroyed, queued = {}, {}, {}, {}
local suspended = false
local function signal()
    local listener
    return {
        Connect=function(_,f) listener=f end,
        Once=function(_,f) listener=f end,
        Fire=function() if listener then table.insert(queued,listener) end end,
    }
end
local function flush()
    local callbacks = queued
    queued = {}
    for _,f in callbacks do f() end
end
local task = {wait=function() time+=.02 flush() end,defer=function(f) table.insert(queued,f) end}
local os = {clock=function() return time end}
local function object(class)
    local o = {class=class, attrs={}, Destroying=signal()}
    function o:IsA(which) return self.class==which end
    function o:SetAttribute(k,v) self.attrs[k]=v end
    function o:GetAttribute(k) return self.attrs[k] end
    function o:FindFirstChild(_) return nil end
    function o:Clone() return object(class) end
    function o:Fire() end
    function o:Destroy() self.Destroying:Fire() end
    return o
end
local Instance = {new=object}
local CFrame = {identity={}}
local catalog = {FindFirstChild=function() return object("Model") end}
local packets = {FindFirstChild=function(_,id) local p=object("StringValue");p.Value=id;return p end}
local script = object("LocalScript")
script.Parent={WaitForChild=function(_,n) return if n=="Catalog" then catalog else packets end}
local services={
    EncodingService={Base64Decode=function() return buffer.create(5) end},
    HttpService={JSONDecode=function(_,id) return {geometry=id,joints={}} end},
    AssetService={CreateEditableMesh=function()
        if suspended then error("Permission denied") end
        return nil
    end}
}
local game={GetService=function(_,s) return services[s] end}
"""

ALLOCATOR = """
local engineDecode = decode
decode = function(id, rest)
    attempts[id] = (attempts[id] or 0) + 1
    if suspended or occupied >= capacity or id == "ALWAYS_FULL" then return engineDecode(id, rest) end
    occupied += 1
    local part = object("MeshPart")
    part.Destroy = function()
        assert(not partDestroyed[id], id)
        partDestroyed[id] = true
    end
    local mesh = {Destroy = function()
        assert(not meshDestroyed[id], id)
        meshDestroyed[id] = true
        occupied -= 1
    end}
    return {part=part,mesh=mesh,references=0,used=time}
end
"""

SCENARIOS = """
local function get(id, path)
    local model=acquire.OnInvoke(id,1)
    assert(model:GetAttribute("RenderPath")==path,id)
    return model
end
local mesh, proxy = "GLB_MESHPART", "NATIVE_PROXY"
local a = get("A",mesh)
local b = get("B",mesh)
b:Destroy() -- callback is deferred until the allocator yields
local c = get("C",mesh)
assert(attempts.C==2 and partDestroyed.B and meshDestroyed.B and not meshDestroyed.A and occupied==2)
get("D",proxy):Destroy() -- both A and C are still visible
assert(attempts.D==1 and not meshDestroyed.C)
c:Destroy()
time+=1
local d = get("D",mesh)
assert(attempts.D==3 and meshDestroyed.C and occupied==2)
d:Destroy()
a:Destroy()
flush()
suspended=true
get("DENIED",proxy):Destroy()
get("DENIED",proxy):Destroy()
assert(attempts.DENIED==1 and occupied==2 and not meshDestroyed.D and not meshDestroyed.A)
suspended=false
capacity=10
for _,id in {"E","F","G","H"} do time+=1;get(id,mesh):Destroy();flush() end
get("ALWAYS_FULL",proxy):Destroy()
assert(attempts.ALWAYS_FULL==4 and occupied==3)
for id in meshDestroyed do assert(partDestroyed[id],id) end
print("PASS mobile mesh cache: delayed release, pressure below 24, pinned clones, denied permission, bounded retries and fallback recovery")
"""

if __name__ == "__main__":
    source = SOURCE.read_text()
    idx = source.index("local acquire = Instance.new")
    with TemporaryDirectory() as folder:
        target = Path(folder) / "mobile-cache.luau"
        target.write_text(ENGINE + source[:idx] + ALLOCATOR + source[idx:] + SCENARIOS)
        subprocess.run(["luau", str(target)], check=True)
