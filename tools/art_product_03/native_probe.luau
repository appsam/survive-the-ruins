assert(game.GameId==0 and game.PlaceId==0 and game.RunService:IsStudio())
local p=game.Players.LocalPlayer
local art=p.PlayerScripts.Client.art
local acquire=art.AcquireVisual
local results={}
for _,k in {"FAC-17","BOT-01","MAT-07","ENEMY-SPITTER","BOT-06_THEME-03","TOOL-02","THEME-01"} do
 local m=acquire:Invoke(k,1,"LOD0")
 if k=="FAC-17" or k=="BOT-01" then
    task.wait(1.5)
    m:Destroy()
    m=acquire:Invoke(k,1,"LOD0")
 end
 local item={source=m:GetAttribute("RenderPath"),native=m:GetAttribute("RegisteredPilot")==true,unsafe=0,bones=0}
 for _,x in m:GetDescendants() do
    if x:IsA("BasePart") and (x.CanCollide or x.CanTouch or x.CanQuery) then item.unsafe+=1 end
    if x:IsA("Bone") then item.bones+=1 end
 end
 results[k]=item
 m:Destroy()
end
local rig=Instance.new("Model")
local shell=assert(workspace:FindFirstChild("DEFAULT_R15",true)):Clone()
local stage=Instance.new("Folder")
rig.Parent=stage;shell.Parent=stage
local count=0
for _,body in p.Character:GetChildren() do
 if body:IsA("BasePart") then
    local v=body:Clone();v:ClearAllChildren();v.LocalTransparencyModifier=.17;v.Parent=rig
    if body.Name~="HumanoidRootPart" then count+=1 end
 end
end
local tools={}
for _,kind in {"Tool","Accessory"} do
 local obj=Instance.new(kind,rig)
 local h=Instance.new("Part",obj)
 h.Name="Handle";h.LocalTransparencyModifier=.25
 table.insert(tools,h)
end
local step,undo=require(art.Pilot02.Appearance).character(shell,rig,require(art.Pilot02.Layout).fit)
assert(step and undo and step())
for _,h in tools do assert(h.LocalTransparencyModifier==.25 and h.Parent.Parent==rig) end
local at=shell:FindFirstChild("RightHand",true).Position
rig.RightHand.CFrame+=Vector3.new(1,0,0)
assert(step())
local follow=(shell:FindFirstChild("RightHand",true).Position-at).Magnitude
undo()
results.body={parts=count,handles=#tools,handDelta=follow,undo=math.abs(rig.RightHand.LocalTransparencyModifier-.17)<.0001}
shell:Destroy();rig:Destroy()
return game.HttpService:JSONEncode(results)
