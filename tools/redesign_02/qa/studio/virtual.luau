--!strict
-- Run only in a separate local Studio play client. No OS input, commands, server writes or time changes.
local run=game:GetService("RunService")
assert(game.PlaceId==0 and game.GameId==0 and run:IsStudio() and run:IsClient())
local player=game.Players.LocalPlayer
local hud=player.PlayerGui.SurvivalHUD
assert(workspace:FindFirstChild("RD02B_Solids") and workspace:FindFirstChild("RD02_Ground"))
local world=workspace.WorldView
local panel=hud.Panel
local input=game:GetService("UserInputService"):CreateVirtualInput()
local function waitFor(t:number)task.wait(t)end
local function key(code:string,s:number?)
    local k=Enum.KeyCode[code]
    input:SendKey(true,k,false)
    waitFor(s or .11)
    input:SendKey(false,k,false)
    waitFor(.32)
end
local function find(root:Instance,tag:string)
    local o=assert(root:FindFirstChild(tag,true),tag)
    return o
end
local function press(part:any,s:number?)
    assert(part:IsA("GuiButton") and part.AbsoluteSize.X>0)
    local p=part.AbsolutePosition+part.AbsoluteSize*.5+game:GetService("GuiService"):GetGuiInset()
    input:SendMousePosition(p)
    waitFor(.1)
    input:SendMouseButton(p,Enum.UserInputType.MouseButton1,true,0)
    waitFor(s or .15)
    input:SendMouseButton(p,Enum.UserInputType.MouseButton1,false,0)
    waitFor(.4)
end
local function read()
    local root=player.Character.HumanoidRootPart
    local n,d=nil,math.huge
    for _,part in world.Entities:GetChildren() do
        if part:IsA("BasePart") and part.Name:find("ENEMY") then
            local near=(part.Position-root.Position).Magnitude
            if near<d then n=part d=near end
        end
    end
    local loose={}
    for _,model in workspace.RD02_Ground:GetChildren() do table.insert(loose,model.Name) end
    return {page=panel.Visible and panel.Title.Text or "HUD",phase=world:GetAttribute("Phase"),
        timer=world:GetAttribute("ActiveSeconds"),health=player.Character.Humanoid.Health,
        x=math.round(root.Position.X),z=math.round(root.Position.Z),nearest=math.round(d),enemy=n and n.Name,
        items=loose,picked=player:GetAttribute("RDPickup"),notice=hud.Notice.Text,hudVisible=hud.Vicinity.Visible}
end
