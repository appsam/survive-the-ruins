--!strict
local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")

local player = Players.LocalPlayer
local gui = player:WaitForChild("PlayerGui") :: PlayerGui
local world = Workspace:WaitForChild("WorldView")
local routing = require("./CueRouting")
type Cue = {start: number, finish: number, bus: string, fallback: string, fallbackSpeed: number, visual: string?}
local cues: {[string]: Cue} = require("./Cues")
local rng = Random.new()
local mix = Instance.new("Folder")
mix.Name = "DistrictFeedback"
mix.Parent = SoundService
local visuals = Instance.new("Folder")
visuals.Name = "Content05LocalEffects"
visuals.Parent = Workspace

local function root(): BasePart?
    local character = player.Character
    return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end
local function gain(attribute: string): number
    local n = gui:GetAttribute(attribute)
    return if type(n) == "number" then math.clamp(n, 0, 1)^2 else 1
end

local function wire(source: Instance, destination: Instance, parent: Instance)
    local connection = Instance.new("Wire")
    connection.SourceInstance, connection.TargetInstance, connection.Parent = source, destination, parent
end
local function anchor(name: string): Part
    local p = Instance.new("Part")
    p.Name, p.Anchored = name, true
    p.Size = Vector3.one * .1
    p.Transparency = 1
    p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = false, false, false, false
    p.Parent = visuals
    return p
end

local output = Instance.new("AudioDeviceOutput")
output.Player, output.Parent = player, mix
local listenerAnchor = anchor("Listener")
local listener = Instance.new("AudioListener")
listener.AudioInteractionGroup = "Content05World"
listener.Parent = listenerAnchor
wire(listener, output, mix)

type Voice = {audio: AudioPlayer, emitterPart: BasePart?, untilTime: number, level: number}
local voices: {[string]: {Voice}} = {UI={}, Effects={}, Ambient={}}
local busAttribute = {UI="Content05EffectsVolume", Effects="Content05EffectsVolume", Ambient="Content05AmbientVolume"}
local levels = {UI=.40, Effects=.56, Ambient=.23}
local function updateVolumes()
    local master = gain("Content05MasterVolume")
    for bus, group in voices do
        for _, voice in group do
            voice.audio.Volume = master * gain(busAttribute[bus]) * voice.level
        end
    end
end
for _, attribute in {"Content05MasterVolume", "Content05EffectsVolume", "Content05AmbientVolume"} do
    gui:GetAttributeChangedSignal(attribute):Connect(updateVolumes)
end
for bus, count in {UI=2, Effects=4, Ambient=2} do
    for index=1,count do
        local audio = Instance.new("AudioPlayer")
        audio.Name = bus .. index
        audio.Parent = mix
        local emitterPart = nil
        if bus == "UI" then
            wire(audio, output, mix)
        else
            emitterPart = anchor(bus .. index)
            local emitter = Instance.new("AudioEmitter")
            emitter.AudioInteractionGroup = "Content05World"
            emitter:SetDistanceAttenuation({[0]=1,[8]=1,[26]=.35,[58]=0})
            emitter.Parent = emitterPart
            wire(audio, emitter, mix)
        end
        table.insert(voices[bus], {audio=audio, emitterPart=emitterPart, untilTime=0, level=0})
    end
end
local function bank(): string?
    local uri = SoundService:GetAttribute("Content05AudioBank")
    if type(uri) ~= "string" then return nil end
    if string.match(uri, "^rbxassetid://%d+$") then return uri end
    if RunService:IsStudio() and game.GameId==0 and game.PlaceId==0 and string.match(uri, "^rbxtemp://") then return uri end
    return nil
end
local function preloadBank()
    local uri = bank()
    if not uri then return end
    for _, group in voices do
        for _, voice in group do
            voice.audio.Asset = uri
        end
    end
end
SoundService:GetAttributeChangedSignal("Content05AudioBank"):Connect(preloadBank)
preloadBank()

-- Each preset describes a small, short-lived silhouette; none participates in queries or collisions.
type Effect = {color: Color3, count: number, scale: Vector3, spread: number, rise: number, time: number, bright: boolean}
local function preset(color: string, count: number, scale: Vector3, spread: number, rise: number, time: number, bright: boolean): Effect
    return {color=Color3.fromHex(color),count=count,scale=scale,spread=spread,rise=rise,time=time,bright=bright}
end
local v = Vector3.new
local effects: {[string]: Effect} = {
    slash=preset("D4C9B2",4,v(.11,.08,1.25),1.8,.1,.14,false),
    muzzle=preset("E6B66C",3,v(.11,.14,.65),1.0,.12,.085,true),
    impact=preset("C99F7E",4,v(.16,.16,.47),1.6,.65,.18,false),
    dust=preset("98917A",4,v(.42,.16,.40),1.25,.44,.28,false),
    splinters=preset("B79365",6,v(.13,.13,.61),1.7,.9,.28,false),
    chips=preset("99A9A4",5,v(.26,.19,.36),1.48,.66,.25,false),
    sparks=preset("D6A060",5,v(.075,.075,.55),1.65,.86,.21,true),
    glint=preset("A6C9A9",3,v(.10,.4,.10),.48,1.1,.29,true),
    servo=preset("8DA9A1",4,v(.15,.2,.45),.79,.65,.25,false),
    charge=preset("8EB9B6",5,v(.13,.31,.13),.57,1.25,.35,true),
    rubble=preset("9C8871",6,v(.42,.27,.37),1.9,.9,.35,false),
}
local activeBits = 0
-- One short, tapered ribbon traces the confirmed swing, with no light source or hit geometry.
local function swing(at: Vector3, forward: Vector3, low: boolean)
    local pivot = anchor("BladeSweep")
    pivot.CFrame = CFrame.lookAt(at, at + forward)
    local left = Instance.new("Attachment")
    left.CFrame = CFrame.new(-1.25, -.45, -1.1) * CFrame.Angles(0, math.rad(65), 0)
    left.Parent = pivot
    local right = Instance.new("Attachment")
    right.CFrame = CFrame.new(1.35, .4, -1.25) * CFrame.Angles(0, math.rad(-65), 0)
    right.Parent = pivot
    local edge = Instance.new("Beam")
    edge.Attachment0, edge.Attachment1 = left, right
    edge.CurveSize0, edge.CurveSize1 = 1.6, 1.4
    edge.Width0, edge.Width1 = .025, .28
    edge.FaceCamera, edge.Segments = true, if low then 4 else 8
    edge.Color = ColorSequence.new(Color3.fromRGB(133, 142, 143), Color3.fromRGB(255, 222, 155))
    edge.Transparency = NumberSequence.new(.68, .28)
    edge.LightEmission = .24
    edge.Parent = pivot
    activeBits += 1
    pivot.Destroying:Once(function() activeBits -= 1 end)
    TweenService:Create(edge, TweenInfo.new(.14), {Width1 = 0}):Play()
    Debris:AddItem(pivot, .16)
end

local function burst(name: string, at: Vector3, forward: Vector3, receiving: boolean)
    local style = effects[name]
    if not style then return end
    local low = gui:GetAttribute("Content05Quality") == "Low"
    local n = if low then math.max(1,math.floor(style.count/2)) else style.count
    local cap = if low then 12 else 30
    if name == "slash" and activeBits < cap then
        swing(at, forward, low)
        return
    end
    local angle = math.atan2(forward.X,forward.Z)
    for i=1,math.min(n,cap-activeBits) do
        local a = if name == "impact" then angle + (i/n-.5)*2.1 else rng:NextNumber(0,math.pi*2)
        local direction = if name == "muzzle" then forward else v(math.sin(a),0,math.cos(a))
        local start = at
        if name == "muzzle" then start += direction*1.3 end
        if name == "servo" or name == "charge" then
            local radius = if name == "charge" then .58 else .84
            start += direction * radius
            direction = if name == "charge" then -direction else v(-direction.Z, 0, direction.X)
        end
        local target = start + direction * style.spread * rng:NextNumber(.5,1) + Vector3.yAxis * style.rise
        if receiving and name == "glint" then
            -- A pickup closes toward the receiver only after the transfer is accepted.
            start += direction * 1.15 - Vector3.yAxis * .55
            target = at + Vector3.yAxis * .45
        elseif name == "splinters" or name == "chips" then
            -- Keep fragments on the side of the node facing the working tool.
            start -= forward * .65
            target = start + (direction - forward) * style.spread + Vector3.yAxis * style.rise
        end
        local bit = Instance.new("Part")
        bit.Name = name
        bit.Anchored = true
        bit.CanCollide, bit.CanTouch, bit.CanQuery, bit.CastShadow = false, false, false, false
        bit.Color, bit.Size = style.color, style.scale
        if name == "charge" or name == "muzzle" then bit.Shape = Enum.PartType.Ball end
        if name == "sparks" or name == "impact" then
            bit.Color = style.color:Lerp(Color3.fromRGB(253, 210, 132), rng:NextNumber(0, .5))
        end
        bit.Material = if style.bright then Enum.Material.Neon else Enum.Material.SmoothPlastic
        bit.Transparency = if style.bright then .2 else .16
        local flight = target - start
        bit.CFrame = CFrame.lookAt(start, target) * CFrame.Angles(0,0,rng:NextNumber(-.5,.5))
        bit.Parent = visuals
        activeBits += 1
        bit.Destroying:Once(function() activeBits -= 1 end)
        TweenService:Create(bit,TweenInfo.new(style.time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            {CFrame=bit.CFrame+flight, Transparency=1, Size=style.scale*.45}):Play()
        Debris:AddItem(bit,style.time+.03)
    end
end

local nextCue: {[string]: number} = {}
local function play(name: string?, at: Vector3?, forward: Vector3?)
    if not name then return end
    local cue = cues[name]
    if not cue then return end
    local subject = root()
    local position = at or (subject and subject.Position)
    if cue.bus ~= "UI" and (not subject or not position or (position-subject.Position).Magnitude>58) then return end
    local now = os.clock()
    if now < (nextCue[name] or 0) then return end
    nextCue[name] = now + (if cue.bus=="Ambient" then .16 else .06)
    if position and cue.visual then burst(cue.visual,position,forward or (subject and subject.CFrame.LookVector) or Vector3.zAxis, name == "pickup" or name == "craft_claim") end
    if gain("Content05MasterVolume")*gain(busAttribute[cue.bus]) == 0 then return end
    local group = voices[cue.bus]
    local voice = group[1]
    for _, candidate in group do
        if candidate.untilTime < voice.untilTime then voice = candidate end
    end
    local audio = voice.audio
    local uri = bank()
    local first = if uri then cue.start else 0
    local duration = cue.finish-cue.start
    local asset = uri or ("rbxasset://sounds/" .. cue.fallback)
    audio:Stop()
    if audio.Asset ~= asset then audio.Asset = asset end
    audio.PlaybackRegion = NumberRange.new(first,first+duration)
    audio.TimePosition = first
    local rate = if uri then 1 else cue.fallbackSpeed
    audio.PlaybackSpeed = rate * (if cue.bus=="UI" then 1 else rng:NextNumber(.97,1.03))
    voice.untilTime = now+duration/audio.PlaybackSpeed
    voice.level = levels[cue.bus] * (if uri then 1 else .53)
    audio.Volume = gain("Content05MasterVolume") * gain(busAttribute[cue.bus]) * voice.level
    if voice.emitterPart and position then voice.emitterPart.Position = position end
    mix:SetAttribute("LastCue",name)
    mix:SetAttribute("AudioSource",if uri then "ORIGINAL_BANK" else "ENGINE_FALLBACK")
    audio:Play()
end

local hud = gui:WaitForChild("SurvivalHUD") :: ScreenGui
local cueEvent = hud:WaitForChild("Content05CommandCue") :: BindableEvent
local function showReceipt(quantity: number)
    local panel = hud:FindFirstChild("Panel")
    if not panel or not panel:IsA("Frame") or not panel.Visible then return end
    local previous = hud:FindFirstChild("TransferReceipt")
    if previous then previous:Destroy() end

    -- With Sibling ZIndexBehavior a child of Panel cannot be drawn above the HUD's status notice.
    local origin = panel.AbsolutePosition - hud.AbsolutePosition
    local center = origin + panel.AbsoluteSize * .5
    local target = UDim2.fromOffset(center.X, center.Y)
    local badge = Instance.new("CanvasGroup")
    badge.Name = "TransferReceipt"
    badge.AnchorPoint = Vector2.new(.5, .5)
    badge.Position = target + UDim2.fromOffset(0, 8)
    badge.Size = UDim2.fromOffset(78 + 11 * #tostring(quantity), 38)
    badge.Active = false
    badge.Interactable = false
    badge.ZIndex = 40
    badge.BackgroundColor3 = Color3.fromRGB(30, 54, 48)
    badge.BorderSizePixel = 0
    badge.GroupTransparency = .65
    badge.Parent = hud
    local closed = panel:GetPropertyChangedSignal("Visible"):Connect(function()
        if not panel.Visible then badge:Destroy() end
    end)
    badge.Destroying:Once(function() closed:Disconnect() end)
    local edge = Instance.new("UIStroke")
    edge.Color = Color3.fromRGB(157, 209, 179)
    edge.Parent = badge

    local function stroke(width: number, height: number, x: number, y: number, angle: number)
        local line = Instance.new("Frame")
        line.AnchorPoint = Vector2.new(.5, .5)
        line.Size = UDim2.fromOffset(width, height)
        line.Position = UDim2.fromOffset(x, y)
        line.Rotation = angle
        line.BackgroundColor3 = edge.Color
        line.BorderSizePixel = 0
        line.Parent = badge
        return line
    end
    stroke(10, 3, 14, 21, 43)
    stroke(18, 3, 23, 18, -47)
    stroke(1, 18, 36, 19, 0).BackgroundTransparency = .6
    local count = Instance.new("TextLabel")
    count.Size = UDim2.new(1, -38, 1, 0)
    count.Position = UDim2.fromOffset(38, 0)
    count.BackgroundTransparency = 1
    count.Font = Enum.Font.GothamBold
    count.TextSize = 20
    count.TextColor3 = Color3.fromRGB(236, 243, 217)
    count.Text = "+" .. tostring(quantity)
    count.Parent = badge
    TweenService:Create(badge, TweenInfo.new(.13, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        {Position = target, GroupTransparency = 0}):Play()
    task.delay(.84, function()
        if badge.Parent then
            TweenService:Create(badge, TweenInfo.new(.21), {GroupTransparency = 1}):Play()
        end
    end)
    Debris:AddItem(badge, 1.08)
end
local function selectedMap(): Instance?
    local mapName = Workspace:GetAttribute("ActiveMapName")
    return (if type(mapName) == "string" then Workspace:FindFirstChild(mapName) else nil)
        or Workspace:FindFirstChild("RuinsDistrict") or Workspace:FindFirstChild("DEV-PROTO-07")
end
cueEvent.Event:Connect(function(name, payload, ok, code, ranged, accepted)
    if ok and (name == "Loot.Take" or name == "Loot.TakeAll" or name == "Craft.Claim") then
        if type(accepted) == "number" and accepted > 0 then showReceipt(accepted) end
    end
    local point: Vector3? = nil
    local entityId = payload.robotId or payload.facilityId or payload.stationId or payload.targetId
    local entities = world:FindFirstChild("Entities")
    if type(entityId) == "string" and entities then
        for _, entity in entities:GetChildren() do
            if entity:IsA("BasePart") and entity:GetAttribute("EntityId") == entityId then
                point = entity.Position
                break
            end
        end
    end
    if type(payload.targetId)=="string" then
        local map = selectedMap()
        local nodes = if map then map:FindFirstChild("ResourceNodes") else nil
        local target = if nodes then nodes:FindFirstChild(payload.targetId) else nil
        if target and target:IsA("PVInstance") then point=target:GetPivot().Position end
    end
    play(routing.command(name,payload,ok,code,ranged),point)
end)

local function watchUi(obj: Instance)
    if not obj:IsA("GuiButton") then return end
    obj.Activated:Connect(function()
        local name=obj.Name
        if name=="Close" or name=="CancelBuild" or name=="CancelNewRun" then
            play("ui_close")
        elseif name=="Bag" or name=="Facilities" or name=="Menu" or name=="Map" then
            play("ui_open")
        elseif name~="Action" and name~="Interact" and not string.match(name,"^Slot%d$") then
            play("ui_switch")
        end
    end)
end
for _, obj in hud:GetDescendants() do watchUi(obj) end
hud.DescendantAdded:Connect(watchUi)

local entities = world:WaitForChild("Entities")
local function watchEntity(part: Instance)
    if not part:IsA("BasePart") then return end
    local hp = part:GetAttribute("HP")
    local activity = part:GetAttribute("Activity")
    part:GetAttributeChangedSignal("HP"):Connect(function()
        local nextHp = part:GetAttribute("HP")
        if type(hp)=="number" and type(nextHp)=="number" and nextHp<hp then
            if nextHp<=0 then play("collapse",part.Position)
            elseif part.Name:find("BOSS",1,true) then play("boss_hit",part.Position)
            elseif part.Name:find("ENEMY",1,true) then play("enemy_hit",part.Position)
            else play("scrap_strike",part.Position) end
        end
        hp = nextHp
    end)
    part:GetAttributeChangedSignal("Activity"):Connect(function()
        local nextState = part:GetAttribute("Activity")
        play(routing.activity(activity,nextState),part.Position)
        activity = nextState
    end)
    local function watchLight(obj: Instance)
        if part.Name=="FAC-21" and obj:IsA("PointLight") then
            obj:GetPropertyChangedSignal("Enabled"):Connect(function()
                play(if obj.Enabled then "lamp_on" else "lamp_off",part.Position)
            end)
        end
    end
    for _, obj in part:GetChildren() do watchLight(obj) end
    part.ChildAdded:Connect(watchLight)
end
for _, entity in entities:GetChildren() do watchEntity(entity) end
entities.ChildAdded:Connect(watchEntity)
for _, id in {"A","B"} do
    local attribute="Region"..id
    local previous=world:GetAttribute(attribute)
    world:GetAttributeChangedSignal(attribute):Connect(function()
        local status=world:GetAttribute(attribute)
        if previous and previous~="OPEN" and status=="OPEN" then
            local map=selectedMap()
            local gates=if map then map:FindFirstChild("Gates") else nil
            local gate=if gates then gates:FindFirstChild(id) else nil
            if not gate and id == "A" and map then
                local arena = map:FindFirstChild("BossArena")
                local barrier = if arena then arena:FindFirstChild("ExpansionBarrier") else nil
                gate = if barrier then barrier:FindFirstChild("Bulkhead") else nil
            end
            if gate and gate:IsA("BasePart") then play("gate_open",gate.Position) end
        end
        previous=status
    end)
end

local function watchCharacter(character: Model)
    local hum=character:WaitForChild("Humanoid",10)
    if not hum or not hum:IsA("Humanoid") then return end
    local last=hum.Health
    hum.HealthChanged:Connect(function(hp)
        if hp>0 and hp<last and world:GetAttribute("Phase")=="ACTIVE" then
            play("survivor_hit")
        end
        last=hp
    end)
end
if player.Character then task.spawn(watchCharacter,player.Character) end
player.CharacterAdded:Connect(watchCharacter)
local lastPhase = world:GetAttribute("Phase")
world:GetAttributeChangedSignal("Phase"):Connect(function()
    local phase = world:GetAttribute("Phase")
    if lastPhase == "ACTIVE" and phase == "DEAD_PENDING" then play("down") end
    lastPhase = phase
end)

local elapsed,footDistance,nextWind=0,0,os.clock()+10
local previousPosition: Vector3?=nil
local ambientIndex=0
RunService.Heartbeat:Connect(function(dt)
    elapsed += dt
    if elapsed<.1 then return end
    elapsed=0
    local subject=root()
    local camera=Workspace.CurrentCamera
    if not subject or not camera then previousPosition=nil;footDistance=0;return end
    listenerAnchor.CFrame = CFrame.new(subject.Position)*camera.CFrame.Rotation
    local position=subject.Position
    local previous=previousPosition
    previousPosition=position
    if world:GetAttribute("Phase")~="ACTIVE" then footDistance=0;return end
    local hum=subject.Parent and subject.Parent:FindFirstChildOfClass("Humanoid")
    if previous and hum and hum.FloorMaterial~=Enum.Material.Air then
        local distance=(Vector3.new(position.X,0,position.Z)-Vector3.new(previous.X,0,previous.Z)).Magnitude
        if distance<6 and hum.MoveDirection.Magnitude>.1 then
            footDistance+=distance
            if footDistance>5.8 then
                footDistance=0
                local earth=hum.FloorMaterial==Enum.Material.Grass or hum.FloorMaterial==Enum.Material.Ground
                play(if earth then "step_earth" else "step_concrete",position-Vector3.yAxis*2)
            end
        end
    end
    if os.clock()>=nextWind then
        nextWind=os.clock()+rng:NextNumber(14,24)
        ambientIndex+=1
        local cue=if ambientIndex%4==0 then "metal_creak" elseif world:GetAttribute("Period")=="NIGHT" then "wind_night" else "wind_day"
        play(cue,position+Vector3.new(rng:NextNumber(-7,7),2,rng:NextNumber(-7,7)))
    end
end)

script.Destroying:Connect(function()
    visuals:Destroy()
    mix:Destroy()
end)
