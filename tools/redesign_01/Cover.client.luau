--!strict
-- Local, reversible cutaway only for the static street models. Never change the shadow or collision proxies.
if game.PlaceId~=0 or game.GameId~=0 or not game:GetService("RunService"):IsStudio() then return end
local clip=require("./presentation/PresentationMath")
local player=game.Players.LocalPlayer
local models={}
local function add(m)
    if not m or not m:IsA("Model") then return end
    -- The shared canopy model also has paving across the spawn. Low trim must neither
    -- trigger a cutaway nor disappear with the overhead shell.
    local low,high=Vector3.one*1e6,Vector3.one*(-1e6)
    local visible={}
    for _,p in m:GetDescendants() do
        if p:IsA("BasePart") and p.Transparency<1 and p.Position.Y>1 then
            local s=p.Size*.5
            local f=p.CFrame
            local e=f.RightVector:Abs()*s.X+f.UpVector:Abs()*s.Y+f.LookVector:Abs()*s.Z
            low=low:Min(p.Position-e)
            high=high:Max(p.Position+e)
            visible[p]=p.LocalTransparencyModifier
        end
    end
    if not next(visible) then return end
    local cf,size=CFrame.new((low+high)*.5),high-low
    table.insert(models,{cf=cf,half=size*.5,root=m,parts=visible,alpha=0})
end
for _,m in workspace:WaitForChild("RD08"):GetChildren() do add(m) end
add(workspace:WaitForChild("RD_B01"):FindFirstChild("SplitCanopy"))
add(workspace:FindFirstChild("RD_B01_Transit"))
local time=0
local loop=game:GetService("RunService").RenderStepped:Connect(function(dt)
    time+=dt
    if time<.05 then return end
    local t=time
    time=0
    local camera=workspace.CurrentCamera
    local root=player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    for _,m in models do
        local hide=false
        if camera and root and root:IsA("BasePart") and m.root.Parent then
            local v=m.cf:PointToObjectSpace(camera.CFrame.Position)
            local h=m.half
            for _,offset in {-2.3,0,1.75} do
                local d=m.cf:PointToObjectSpace(root.Position+Vector3.yAxis*offset)-v
                if clip.crosses(v.X,v.Y,v.Z,d.X,d.Y,d.Z,h.X+.35,h.Y,h.Z+.35) then
                    hide=true;break
                end
            end
        end
        local before=m.alpha
        m.alpha=math.clamp(before+(if hide then 9 else -5)*t,0,.82)
        if m.alpha~=before then
            for part,alpha in m.parts do
                part.LocalTransparencyModifier=alpha+(1-alpha)*m.alpha
            end
        end
    end
end)
script.Destroying:Once(function()
    loop:Disconnect()
    for _,m in models do for part,alpha in m.parts do
        if part.Parent then part.LocalTransparencyModifier=alpha end
    end end
end)
