-- Studio observation fixture. Does not enable Entry, rebind the game or write gameplay state.
local rs = game:GetService("RunService")
assert(rs:IsClient() and rs:IsStudio() and game.GameId == 10785089729 and game.PlaceId == 134180887388155)
local user = game:GetService("Players").LocalPlayer
assert(user.UserId == 11384580889 and #game:GetService("Players"):GetPlayers() == 1)
assert(game:GetService("StudioService"):GetUserId() == user.UserId)
local storage = game:GetService("ReplicatedStorage")
local f = assert(storage:WaitForChild("ArtPilot04", 6))
local templates = assert(storage:WaitForChild("PilotTemplates", 6))
local entry = require(f.Entry)
local host = require(f.PresentationHost)
local native = require(f.NativeVisual)
local appearance = require(f.Appearance)
local book = require(f.Registry)
local layout = require(f.Layout)
local rig = assert(user.Character)
local root = assert(rig:FindFirstChild("HumanoidRootPart"))
local hum = assert(rig:FindFirstChildOfClass("Humanoid"))
local gui = user:FindFirstChildOfClass("PlayerGui")
assert(not workspace:FindFirstChild("Art04Probe") and not gui:FindFirstChild("Art04HUD"))
local report = {entryEnabled=entry.enabled, reason=entry.reason, rig=hum.RigType.Name,
    hp=hum.Health, speed=hum.WalkSpeed, failures={}, channels=0, meshes=0}
local scene = Instance.new("Folder")
scene.Name = "Art04Probe"
local starting = Vector3.new(root.Position.X, root.Position.Y - hum.HipHeight - root.Size.Y/2, root.Position.Z)
local list = {}
for _, template in templates:GetChildren() do
    local id = template.Name
    local allowed = host.appearance(book.profile, book.rows, book.target, id)
    local model, why = appearance.prepare(template, native.fromUris(allowed), id)
    if not model then
        report.failures[id] = why or "NO_COPY"
    else
        for _, mesh in model:GetChildren() do
            assert(not mesh.CanQuery and not mesh.CanTouch and not mesh.CanCollide and mesh.Anchored)
            report.meshes += 1
            for _ in allowed.channels do report.channels += 1 end
        end
        list[id] = model
    end
end
local placements = {["S01-BL04.FrontWall"]={0,-10}, ["FAC-17"]={-5,0}, ["BOT-01"]={5,0}}
for id, point in placements do
    local model = list[id]
    if not model then continue end
    local _, size = model:GetBoundingBox()
    local tilt = if id == "S01-BL04.FrontWall" then 0 else math.pi
    model:PivotTo(CFrame.new(starting + Vector3.new(point[1], size.Y/2, point[2])) * CFrame.Angles(0,tilt,0))
    model.Parent = scene
end
scene.Parent = workspace
local shell = list.DEFAULT_R15
local follow
if shell and hum.RigType == Enum.HumanoidRigType.R15 then
    follow = appearance.character(shell, rig, layout.fit)
    if follow then
        shell.Parent = scene
        report.shell = follow()
    end
end
local camera = workspace.CurrentCamera
camera.CameraType = Enum.CameraType.Scriptable
camera.CFrame = CFrame.lookAt(starting + Vector3.new(2,6,17), starting + Vector3.new(0,3,-1))
camera.FieldOfView = 55
local hud = Instance.new("ScreenGui")
hud.Name = "Art04HUD"
hud.ResetOnSpawn = false
hud.Parent = gui
local function card(name, x, w)
    local image = Instance.new("ImageLabel")
    image.Name = name
    image.BackgroundColor3 = Color3.fromRGB(33,37,39)
    image.Size = UDim2.fromOffset(w,w)
    image.Position = UDim2.new(0,x,1,-w-14)
    image.ScaleType = Enum.ScaleType.Fit
    image.Parent = hud
    return image
end
local slot = card("Atlas",16,64)
local selected = card("Detail",90,136)
local detail = host.nativeImages(book.profile,book.rows,book.target,{
    showSlot=function() selected.Image="" end,
    showDetail=function(id,uri)
        selected.Image=uri
        selected:SetAttribute("Shown",id)
        selected:SetAttribute("LoadedMs",math.round((os.clock()-selected:GetAttribute("Started"))*1000))
    end,
},require(f.ImageFetch),6)
local function choose(id)
    local uri, rect = host.slot(book.profile,book.rows,book.target,id)
    if uri and rect then
        slot.ImageRectOffset = Vector2.new(rect[1],rect[2])
        slot.ImageRectSize = Vector2.new(rect[3],rect[4])
        slot.Image = uri
        slot:SetAttribute("Shown",id)
    end
    selected:SetAttribute("Started",os.clock())
    detail.selectItem(id)
end
local switch = Instance.new("BindableEvent")
switch.Name = "Choose"
switch.Parent = hud
switch.Event:Connect(choose)
choose("BOT-01")
local bot = list["BOT-01"]
local t0 = os.clock()
local connection
connection = rs.RenderStepped:Connect(function()
    if not scene.Parent then connection:Disconnect(); detail.close(); return end
    if follow then follow() end
    if bot then native.robotArm(bot, CFrame.Angles(math.rad(-32+32*math.cos((os.clock()-t0)*2.5)),0,0)) end
end)
return report
