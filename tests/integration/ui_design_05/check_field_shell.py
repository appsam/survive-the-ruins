"""Check the field casing sprite pixels and run its shipping UI functions against a Luau engine fixture.

PNG decoding and Zstd unpacking are real CLI operations. Roblox UI objects, rendering
services, allocator failures and GUI lifetime signals are headless fixture observations.
"""
import argparse
import base64
from hashlib import sha256
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory


PREPARE = r"""
local function signal()
    local callbacks={}
    local self={}
    function self:Connect(fn) table.insert(callbacks,fn) end
    function self:Once(fn)
        local called=false
        self:Connect(function(...) if not called then called=true; fn(...) end end)
    end
    function self:fire(...) for _,fn in callbacks do fn(...) end end
    return self
end

local created=0
local methods={}
function methods:FindFirstChild(name)
    for _,v in self.children do if v.Name==name then return v end end
end
function methods:FindFirstChildOfClass(cls)
    for _,v in self.children do if v.class==cls then return v end end
end
function methods:IsA(cls) return self.class==cls or cls=="GuiObject" end
function methods:SetAttribute(name,value) self.attributes[name]=value end
function methods:GetPropertyChangedSignal(name)
    self.signals[name]=self.signals[name] or signal()
    return self.signals[name]
end
local Instance={}
function Instance.new(cls)
    created+=1
    return setmetatable({class=cls,children={},signals={},attributes={},Visible=true,Enabled=true}, {
        __index=methods,
        __newindex=function(self,k,v)
            if k=="Parent" and v then table.insert(v.children,self) end
            rawset(self,k,v)
        end,
    })
end

local function child(parent,cls,name)
    local n=Instance.new(cls);n.Name=name;n.Parent=parent;return n
end
local function box(p,n,size,pos)
    local v=child(p,"Frame",n);v.Size=size;v.Position=pos;return v
end
local function label(p,n,text,size,pos)
    local v=child(p,"TextLabel",n);v.Text=text;v.Size=size;v.Position=pos;return v
end
local function xy(x,y) return {X=x,Y=y} end
local Vector2={new=xy,zero=xy(0,0)}
local Color3={fromRGB=function(r,g,b) return {r,g,b} end}
local Rect={new=function(...) return {...} end}
local UDim2={}
function UDim2.new(s,x,t,y) return xy({Scale=s,Offset=x},{Scale=t,Offset=y}) end
function UDim2.fromOffset(x,y) return UDim2.new(0,x,0,y) end
function UDim2.fromScale(s,t) return UDim2.new(s,0,t,0) end
local Enum={Font={GothamBold="GothamBold",RobotoCondensed="RobotoCondensed"},
    GuiState={Press="Press",Idle="Idle",Hover="Hover"},CompressionAlgorithm={Zstd="Zstd"},
    ScaleType={Slice="Slice",Tile="Tile"}}
local palette={amber="amber",paper="paper"}
local gui=Instance.new("ScreenGui")
gui.AbsoluteSize=if compact then xy(749,330) else xy(1057,550)
gui.Destroying=signal()
local panel=child(gui,"Frame","Panel")
local outline=child(panel,"UIStroke","Outline")
local title=child(panel,"TextLabel","Title")
local old=child(panel,"ImageLabel","FieldCase")
local seam=child(panel,"Frame","Seam")
local close=child(panel,"TextButton","Close")
local back=child(panel,"TextButton","Back")
close.Text="Close";back.Text="Back"
for _,node in {close,back} do child(node,"UIStroke","Outline");node.Activated=signal() end
local activations=0
close.Activated:Connect(function()activations+=1 end)
local allocations,writes,decoded,releases,resident=0,0,0,0,0
local stockFixture=require("./interface/FieldFinish")
local codec={}
function codec:Base64Decode(payload)
    assert(buffer.tostring(payload)==stockFixture.rgbaZstd)
    return buffer.create(1)
end
function codec:DecompressBuffer(payload,algorithm)
    assert(buffer.len(payload)==1 and algorithm=="Zstd")
    decoded+=1
    if mode=="decode-error" then error("synthetic decompression failure") end
    return buffer.create(if mode=="short-frame" then 7 else stockFixture.edge^2*4)
end
local service={}
function service:CreateEditableImage(opts)
    assert(opts.Size.X==256 and opts.Size.Y==256);allocations+=1
    if mode=="no-budget" then return nil end
    if mode=="allocate-error" then error("synthetic allocator refusal") end
    assert(resident==0);resident+=1
    local img={live=true}
    function img:WritePixelsBuffer(start,size,raw)
        assert(self.live and start.X==0 and start.Y==0 and size.X==256 and size.Y==256 and buffer.len(raw)==262144)
        writes+=1
        if mode=="write-error" then error("synthetic write failure") end
    end
    function img:Destroy()
        assert(self.live,"double release");self.live=false;resident-=1;releases+=1
    end
    return img
end
local Content={fromObject=function(img) assert(img.live and resident==1);return img end}
local game={}
function game:GetService(name)
    if name=="EncodingService" then return codec end
    assert(name=="AssetService",name);return service
end
"""

TEST = r"""
FieldShell.update(nil)
assert(allocations==0 and decoded==0 and resident==0)
assert(back.TextTransparency==0 and close.TextTransparency==0 and outline.Enabled==true)
FieldShell.update("Bag")
local ok=mode=="normal"
assert(panel.attributes.FieldFinish==(if ok then "LocalAtlas" else "Native"))
local startAttempts=allocations
assert(decoded==1 and allocations==(if mode=="decode-error" or mode=="short-frame" then 0 else 1))
assert(writes==(if ok or mode=="write-error" then 1 else 0))
assert(releases==(if mode=="write-error" then 1 else 0))
assert(resident==(if ok then 1 else 0))
local rim=panel:FindFirstChild("PressedRim")
assert((rim~=nil)==ok)
for _,key in {back,close} do
    local die=key:FindFirstChild("Die")
    assert((die~=nil)==ok)
    assert(key:FindFirstChildOfClass("UIStroke").Enabled==not ok)
    assert(key.TextTransparency==(if ok then 1 else 0))
    assert(key.Size.X.Offset>=44 and key.Size.Y.Offset>=44)
end
assert(seam.Visible==not ok and old.Visible==not ok)
assert(panel.BackgroundTransparency==(if ok then 1 else 0))
local count=created
for _,kind in {"Robot","Power","Death","Craft","Bag"} do
    FieldShell.update(kind)
    if ok then
        local ix=stockFixture.glyphs[kind]
        local offset=rim:FindFirstChild("Stamp").ImageRectOffset
        assert(offset.X==ix%8*32 and offset.Y==192+math.floor(ix/8)*32)
    end
    FieldShell.update(nil)
    assert(not old.Visible and seam.Visible and outline.Enabled)
    assert(close.Text=="Close" and close.TextTransparency==0 and back.Text=="Back" and back.TextTransparency==0)
    assert(not rim or not rim.Visible)
    close.Activated:fire()
end
assert(activations==5 and created==count,"Repeated open/close leaked objects or replaced original buttons")
FieldShell.update("Power")
local tab=child(panel,"TextButton","Power");tab.Text="Power"
FieldShell.section(tab,"Power",true)
assert(tab:FindFirstChild("Caption").Text=="Power" and tab:FindFirstChild("Latch"))
assert((tab:FindFirstChild("Selector")~=nil)==ok)
assert(allocations==startAttempts and decoded==1,"Repeated entry retried a rejected allocation")
gui.Destroying:fire();gui.Destroying:fire()
assert(resident==0 and releases==(if ok or mode=="write-error" then 1 else 0))
print("PASS",mode,if compact then "749x330 safe rect" else "1057x550 safe rect",allocations,writes,releases)
"""


def pixels(finish, png):
    text=finish.read_text()
    frame=base64.b64decode(re.search(r'rgbaZstd\s*=\s*"([A-Za-z0-9+/=]+)"',text).group(1),validate=True)
    assert frame[:4]==bytes.fromhex("28b52ffd")
    raw=subprocess.check_output(["zstd","-qd","-c"],input=frame)
    source=subprocess.check_output(["ffmpeg","-v","error","-i",str(png),"-frames:v","1","-f","rawvideo","-pix_fmt","rgba","pipe:1"])
    expected=re.search(r"Raw RGBA SHA-256 ([a-f0-9]{64})",text).group(1)
    assert raw==source and len(raw)==256*256*4 and sha256(raw).hexdigest()==expected
    print(f"PASS source PNG == runtime Zstd RGBA, {len(raw)} bytes, SHA-256 {expected}",flush=True)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--bootstrap",default=Path("src/client/Bootstrap.client.luau"),type=Path)
    p.add_argument("--finish",default=Path("src/client/interface/FieldFinish.luau"),type=Path)
    p.add_argument("--png",default=Path("assets/source/art-prod-01/ui/field-kit/field.png"),type=Path)
    a=p.parse_args()
    pixels(a.finish,a.png)
    product=a.bootstrap.read_text()
    start=product.index("local FieldShell = (function()")
    section=product[start:product.index("\nend)()",start)+len("\nend)()")]
    assert 'require("./interface/FieldFinish")' in section
    with TemporaryDirectory() as temp:
        folder=Path(temp)
        (folder/"interface").mkdir()
        shutil.copyfile(a.finish,folder/"interface/FieldFinish.luau")
        for mode in ("normal","no-budget","allocate-error","write-error","decode-error","short-frame"):
            for compact in ("false","true"):
                code=f'local mode,compact="{mode}",{compact}\n'+PREPARE+section+"\n"+TEST
                path=folder/"case.luau";path.write_text(code)
                subprocess.run(["luau",str(path)],cwd=folder,check=True)


if __name__=="__main__":
    main()
