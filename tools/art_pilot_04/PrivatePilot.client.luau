-- Private DEV visual pilot. No remotes, player-state writes, camera control, or storage.
local players = game:GetService("Players")
local user = players.LocalPlayer
if game.GameId ~= 10785089729 or game.PlaceId ~= 134180887388155
    or user.UserId ~= 11384580889 or #players:GetPlayers() ~= 1 then return end
local storage = game:GetService("ReplicatedStorage")
local f = storage:WaitForChild("ArtPilot04", 10)
local templates = storage:WaitForChild("PilotTemplates", 10)
if not f or not templates then return end
local entry = require(f.Entry)
if not entry.enabled then
    warn("ART-PILOT-04 disabled", entry.reason)
    return
end
local avatar = user.Character or user.CharacterAdded:Wait()
local root = avatar:WaitForChild("HumanoidRootPart", 10)
local humanoid = avatar:FindFirstChildOfClass("Humanoid")
if not root or not humanoid or user.Character ~= avatar then return end
local origin = root.Position
local base = CFrame.new(origin.X, origin.Y - humanoid.HipHeight - root.Size.Y/2, origin.Z)
local stage = Instance.new("Folder")
stage.Name = "PilotDisplay"
stage.Parent = workspace
local hud = Instance.new("ScreenGui")
hud.Name = "PilotPreview"
hud.ResetOnSpawn = true
hud.Parent = user:WaitForChild("PlayerGui")
local function card(x, pixels)
    local card = Instance.new("ImageLabel")
    card.Size = UDim2.fromOffset(pixels,pixels)
    card.Position = UDim2.new(0,x,1,-pixels-14)
    card.BackgroundColor3 = Color3.fromRGB(33,37,39)
    card.ScaleType = Enum.ScaleType.Fit
    card.Parent = hud
    return card
end
local atlas = card(16,64)
local preview = card(88,120)
local fallback
local release
local closed = false
local function selectImage(id)
    if release then release() end
    atlas:SetAttribute("ContentId",id)
    atlas.Image = ""
    entry.slot(atlas,id)
    preview.Image = ""
    release = entry.detail(id, function()
        fallback = Instance.new("TextLabel")
        fallback.Size = UDim2.fromScale(1,1)
        fallback.Text = id
        fallback.Parent = preview
        local label = fallback
        return function() label:Destroy() end
    end, function(uri) preview.Image = uri end)
end
local deliver = require(f.PresentationHost)
local book = require(f.Registry)
local arm = require(f.NativeVisual).robotArm
local native = require(f.NativeVisual)
local appearance = require(f.Appearance)
local ids = {["BOT-01"]=5,["FAC-17"]=-5,["S01-BL04.FrontWall"]=0}
local models = {}
local gates = {}
local function finish()
    if closed then return end
    closed = true
    for _, gate in gates do gate.clear() end
    if release then release() end
    entry.close()
    stage:Destroy()
    hud:Destroy()
end
players.PlayerAdded:Connect(finish)
user.CharacterRemoving:Once(finish)
script.Destroying:Once(finish)
selectImage("BOT-01")
for id, x in ids do
    local gate = require(f.Selection).new(require(f.ImageFetch),12)
    gates[id] = gate
    local resources = deliver.appearance(book.profile,book.rows,book.target,id)
    gate.start(resources,function(ok)
        if closed or not ok then return end
        local template = templates:FindFirstChild(id)
        if not template then return end
        local visual = appearance.prepare(template,native.fromUris(resources),id)
        if not visual then return end
        local _, size = visual:GetBoundingBox()
        local wall = x == 0
        visual:PivotTo(base * CFrame.new(x,size.Y/2,if wall then -15 else -5)
            * CFrame.Angles(0,if wall then 0 else math.pi,0))
        visual.Parent = stage
        models[id] = visual
    end)
end
local connection
local started = os.clock()
local last = 0
local nextBind = 0
connection = game:GetService("RunService").RenderStepped:Connect(function()
    if closed then connection:Disconnect(); return end
    local elapsed = os.clock() - started
    if elapsed > nextBind then
        entry.scene(avatar,false,nil,stage)
        nextBind = elapsed+0.5
    end
    entry.step()
    if models["BOT-01"] then
        arm(models["BOT-01"],CFrame.Angles(math.rad(-32+32*math.cos(elapsed*2.5)),0,0))
    end
    local n = math.floor(elapsed/6)
    if n ~= last then
        selectImage(if n%2==0 then "BOT-01" else "FAC-01")
        last = n
    end
end)
