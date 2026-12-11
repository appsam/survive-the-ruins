--!strict
-- Render only from replicated world markers, accepted commands and the current server projection.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local input = game:GetService("UserInputService")
local rendering = UserSettings():GetService("UserGameSettings")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local world = Workspace:WaitForChild("WorldView")
local entities = world:WaitForChild("Entities")
local catalog = script.Parent:WaitForChild("Catalog")
local acquire = script.Parent:WaitForChild("AcquireVisual") :: BindableFunction
local clientState = require("../ClientState")
local projection = require("../Projection")
local itemNames = require("../interface/ItemNames")
local tracks: { [string]: { { number } } } = require("./Motions")
local joints = { "Body", "Head", "Left", "Right", "ArmL", "ArmR" }
local folder = Instance.new("Folder")
folder.Name, folder.Parent = "Content05LocalArt", Workspace

type View = projection.View & { wardrobe: { owned: { [string]: boolean }, equipped: { [string]: string } }? }
local view: View? = nil
local function currentView(): View?
	local state, last = clientState.read(), view
	if not state or not last or state.runId ~= last.runId or state.sessionNonce ~= last.sessionNonce then
		view = nil
		return nil
	end
	return last
end
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("CoreRemotes")
	local event = remotes:WaitForChild("GameplayView") :: RemoteEvent
	event.OnClientEvent:Connect(function(nextView: View)
		if projection.accepts(clientState.read(), currentView(), nextView) then
			view = nextView
		end
	end)
end)

local function theme(target: string?): string?
	local last = currentView()
	local wardrobe = if last then last.wardrobe else nil
	if not target or not wardrobe then
		return nil
	end
	local key = wardrobe.equipped[target]
	return if key and wardrobe.owned[key] == true and string.match(key, "^THEME%-0[123]$") then key else nil
end

local function heldItem(): string?
	local last, state = currentView(), clientState.read()
	if not last or not state or state.fullSnapshot.runStatus ~= "ACTIVE" then
		return nil
	end
	local hand = last.quickslots[state.fullSnapshot.selectedSlot]
		or last.quickslots[tostring(state.fullSnapshot.selectedSlot) :: any]
	if hand == nil or hand == "" then
		return nil
	end
	for _, item in last.items do
		if item.id == hand then
			local name = itemNames[item.name]
			if not name then
				return nil
			end
			local id = name.id
			if
				string.match(id, "^TOOL%-")
				or string.match(id, "^MELEE%-")
				or string.match(id, "^RANGED%-")
				or id == "BOSS-03"
				or id == "BOSS-04"
			then
				return id
			end
		end
	end
	return nil
end

type Visual = {
	key: string,
	model: Model,
	source: BasePart,
	kind: string,
	scale: number,
	previous: Vector3,
	heading: Vector3,
	bones: { Bone },
	groups: { Model },
	bind: { CFrame },
	mesh: boolean,
	pose: string,
	start: number,
	hp: number?,
	hit: number,
	moved: number,
	effect: string?,
	effectAt: number,
	sequence: unknown,
	activity: string?,
	transform: CFrame?,
	hidden: { [BasePart]: number },
}
local active: { [BasePart]: Visual } = {}
local pending: { [BasePart]: string } = {}
local GeneratorIndicator = require("../presentation/GeneratorIndicator")
local loading = false
local playerAction: string? = nil
local actionAt = -math.huge
local actionUntil = -math.huge
local confirmedDead = false

task.spawn(function()
	local cue = playerGui:WaitForChild("SurvivalHUD"):WaitForChild("Content05CommandCue") :: BindableEvent
	cue.Event:Connect(function(name: string, payload, ok: boolean)
		if name == "Action.End" and ok and playerAction == "WORK" then
			playerAction = nil
		elseif name == "Action.KeepAlive" and playerAction == "WORK" then
			if ok then
				actionUntil = os.clock() + 0.8
			else
				playerAction = nil
			end
		elseif name == "Action.Begin" and ok then
			if payload.intent == "ATTACK" then
				playerAction = "ATTACK"
			elseif payload.intent == "HARVEST" or payload.intent == "REPAIR" then
				playerAction = "WORK"
			else
				return
			end
			actionAt = os.clock()
			actionUntil = actionAt + (if playerAction == "WORK" then 0.8 else tracks.ATTACK[#tracks.ATTACK][1])
		end
	end)
end)

local function restore(v: Visual)
	for part, value in v.hidden do
		if part.Parent then
			part.LocalTransparencyModifier = value
		end
	end
	table.clear(v.hidden)
end
local function remove(source: BasePart)
	local v = active[source]
	if not v then
		return
	end
	restore(v)
	v.model:Destroy()
	active[source] = nil
end
local function hide(v: Visual, part: BasePart)
	if v.hidden[part] == nil then
		v.hidden[part] = part.LocalTransparencyModifier
	end
	part.LocalTransparencyModifier = 1
end
local function hideOriginal(v: Visual)
	if v.kind == "hand" then
		return
	end
	if v.kind ~= "skin" then
		hide(v, v.source)
		return
	end
	local character = player.Character
	if not character or v.source.Parent ~= character then
		return
	end
	for _, p in character:GetDescendants() do
		if p:IsA("BasePart") and not p:FindFirstAncestorOfClass("Tool") then
			hide(v, p)
		end
	end
end

local function identity(marker: BasePart): (string?, string)
	local id = marker.Name
	if string.match(id, "^BOT%-%d%d$") then
		local skin = theme(marker:GetAttribute("EntityId"))
		if skin then
			id ..= "_" .. skin
		end
		return id, "robot"
	end
	if string.match(id, "^ENEMY%-") then
		return id, "enemy"
	end
	if string.match(id, "^FAC%-") then
		return id, "facility"
	end
	if id == "Drop" then
		local content = marker:GetAttribute("ContentId")
		return if type(content) == "string" then content else nil, "drop"
	end
	return nil, ""
end
local function scaleFor(source: BasePart, key: string, kind: string): number
	if kind == "robot" then
		return 0.65
	end
	if kind == "enemy" then
		return if string.find(key, "BOSS") then 0.66 else 0.72
	end
	if kind == "facility" then
		local template = catalog:FindFirstChild(key) :: Model
		local size = template:GetExtentsSize()
		return math.min(1, source.Size.X / size.X, source.Size.Z / size.Z)
	end
	return if kind == "hand" then 0.73 else 1
end
-- The amber sight glass reflects existing scene light. It cannot illuminate a dark area.
local function mountPilot(model: Model, id: string)
    local center, size = model:GetBoundingBox()
    local glass = Instance.new("Part")
    glass.Name = "GeneratorPilot"
    glass.Shape = Enum.PartType.Ball
    glass.Anchored = true
    glass.CanCollide, glass.CanTouch, glass.CanQuery, glass.CastShadow = false, false, false, false
    glass.Material = Enum.Material.SmoothPlastic
    glass.Size = Vector3.new(.36, .19, .36)
    glass.CFrame = center * CFrame.new(size.X * .16, size.Y * .5, size.Z * .12)
    local release = GeneratorIndicator.bind(id, function(on: boolean)
        glass.Color = if on then Color3.fromRGB(255, 172, 55) else Color3.fromRGB(48, 53, 50)
    end)
    glass.Parent = model
    glass.Destroying:Once(release)
end

local heroModels=script.Parent:WaitForChild("MeshLibrary"):WaitForChild("HeroSurface04"):WaitForChild("Models")
local function heroLevel(source:BasePart,key:string,current:string?):string?
    if not heroModels:FindFirstChild(key) then return nil end
    local cam=workspace.CurrentCamera
    if not cam or input.TouchEnabled or playerGui:GetAttribute("Content05Quality")=="Low" then return "LOD1" end
    local distance=(cam.CFrame.Position-source.Position).Magnitude
    return if distance < (if current=="LOD0" then 42 else 34) then "LOD0" else "LOD1"
end
local retryAt:{[BasePart]:number}=setmetatable({}, {__mode="k"}) :: any
local function make(source: BasePart, key: string, kind: string, level:string?)
	if loading or not catalog:FindFirstChild(key) then
		return
	end
	loading = true
	pending[source] = key
	local scale = scaleFor(source, key, kind)
	task.spawn(function()
		local ok, model = pcall(function()
			return acquire:Invoke(key, scale, level)
		end)
		loading = false
		local wanted = pending[source] == key
		pending[source] = nil
		if not ok or not model then
			return
		end
		if kind == "skin" then
			wanted = wanted and theme("PLAYER") == key
		elseif kind == "hand" then
			wanted = wanted and heldItem() == key
		elseif kind == "robot" then
			wanted = wanted and identity(source) == key
		end
		if not wanted or not source.Parent or not script.Parent then
			model:Destroy()
			return
		end
		if active[source] then
            if model:GetAttribute("RenderPath")=="NATIVE_PROXY" then model:Destroy();return end
            remove(source)
        end
        local v: Visual = {
			key = key,
			model = model,
			source = source,
			kind = kind,
			scale = scale,
			previous = source.Position,
			heading = -Vector3.zAxis,
			bones = {},
			groups = {},
			bind = {},
			mesh = model:GetAttribute("RenderPath") == "GLB_MESHPART",
			pose = "",
			start = 0,
			hp = source:GetAttribute("HP"),
			hit = -math.huge,
			moved = -math.huge,
			effect = nil,
			effectAt = -math.huge,
			sequence = source:GetAttribute("ActionSequence"),
			activity = nil,
			transform = nil,
			hidden = {},
		}
		for i, joint in joints do
			local position = model:GetAttribute(joint .. "Bind")
			if not position then
				continue
			end
			v.bind[i] = CFrame.new(position)
			if v.mesh then
				v.bones[i] = model:FindFirstChild(joint, true) :: Bone
			else
				v.groups[i] = model:FindFirstChild(joint) :: Model
			end
		end
		model:SetAttribute("EntityId", source:GetAttribute("EntityId"))
		-- Place while detached; never display an actor at the template origin.
		model:PivotTo(source.CFrame)
		model.Parent = folder
		if key == "FAC-17" then
			local id = source:GetAttribute("FacilityId")
			if type(id) == "string" then mountPilot(model, id) end
		end
		active[source] = v
		hideOriginal(v)
	end)
end

local function samplePose(name: string, t: number, scale: number): { CFrame }
	local rows = tracks[name]
	if not rows then
		return { CFrame.identity, CFrame.identity, CFrame.identity, CFrame.identity, CFrame.identity, CFrame.identity }
	end
	local duration = rows[#rows][1]
	if name == "MOVE" or name == "WORK" then
		t %= duration
	else
		t = math.min(t, duration)
	end
	local a, b = rows[1], rows[#rows]
	for i = 2, #rows do
		if rows[i][1] >= t then
			a, b = rows[i - 1], rows[i]
			break
		end
	end
	local u = math.clamp((t - a[1]) / (b[1] - a[1]), 0, 1)
	local function at(i: number): number
		return a[i] + (b[i] - a[i]) * u
	end
	local rad = math.rad
	return {
		CFrame.new(0, at(11) * scale, 0) * CFrame.Angles(rad(at(2)), 0, rad(at(3))),
		CFrame.Angles(0, rad(at(4)), 0),
		CFrame.Angles(rad(at(5)), 0, 0),
		CFrame.Angles(rad(at(6)), 0, 0),
		CFrame.Angles(rad(at(7)), 0, rad(at(9))),
		CFrame.Angles(rad(at(8)), 0, rad(at(10))),
	}
end

local function update(v: Visual, now: number)
	local marker, kind = v.source, v.kind
	local pos = marker.Position
	local delta = (pos - v.previous) * Vector3.new(1, 0, 1)
	if delta.Magnitude > 0.045 then
		v.heading, v.moved = delta.Unit, now
	end
	v.previous = pos
	local state = if kind == "skin" or kind == "hand" then clientState.read() else nil
	local hp = if state then state.fullSnapshot.hp else marker:GetAttribute("HP")
	if type(hp) == "number" then
		if v.hp and v.hp > hp then
			v.hit = now
		end
		v.hp = hp
	end
	local sequence = marker:GetAttribute("ActionSequence")
	local activity = marker:GetAttribute("Activity")
	local combatBot = marker.Name == "BOT-03" or marker.Name == "BOT-04" or marker.Name == "BOT-06"
	if combatBot and activity == "WORKING" and v.activity ~= activity then
		v.effect, v.effectAt = "ATTACK", now
	end
	v.activity = activity
	if sequence ~= nil and sequence ~= v.sequence then
		v.sequence = sequence
		local action = marker:GetAttribute("VisualAction")
		if tracks[action] then
			v.effect, v.effectAt = action, now
		end
	end
	local pose = "IDLE"
	if (v.hp and v.hp <= 0) or (kind == "skin" and confirmedDead) then
		pose = "DESTROY"
	elseif now - v.hit < 0.32 then
		pose = "HIT"
	elseif v.effect and now - v.effectAt < tracks[v.effect][#tracks[v.effect]][1] then
		pose = v.effect
	elseif (kind == "skin" or kind == "hand") and playerAction and now < actionUntil then
		pose = playerAction
	elseif activity == "WORKING" and not combatBot then
		pose = "WORK"
	elseif now - v.moved < 0.35 and kind ~= "facility" then
		pose = "MOVE"
	end
	local changed = pose ~= v.pose
	if changed then
		v.pose, v.start = pose, now
		v.model:SetAttribute("Pose", pose)
	end
	local t = now - v.start
	if (kind == "skin" or kind == "hand") and pose == playerAction then
		t = now - actionAt
	elseif pose == v.effect then
		t = now - v.effectAt
	end
	local frame: CFrame
	if kind == "hand" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then
			return
		end
		local gesture = if pose == "ATTACK" or pose == "WORK" then samplePose(pose, t, 1)[6] else CFrame.identity
		local ranged = tonumber(string.match(v.key, "^RANGED%-(%d+)$"))
		local grip = if ranged and ranged >= 3
			then CFrame.Angles(0, -math.pi * 0.5, 0)
			elseif ranged then CFrame.identity
			elseif v.key=="TOOL-07" then CFrame.Angles(1.30,0,-0.16)
			else CFrame.Angles(0.38, 0, -0.16)
		frame = CFrame.new(pos)
			* root.CFrame.Rotation
			* CFrame.Angles(0, math.pi, 0)
			* gesture
			* grip
			* CFrame.new(0, -0.4, 0)
	elseif kind == "skin" then
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local hip = if humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 then humanoid.HipHeight else 2
		frame = marker.CFrame * CFrame.new(0, -hip - marker.Size.Y * 0.5, 0) * CFrame.Angles(0, math.pi, 0)
	elseif kind == "facility" or kind == "drop" then
		frame = marker.CFrame * CFrame.new(0, -marker.Size.Y * 0.5, 0)
		if pose == "DESTROY" or pose == "HIT" then
			frame *= samplePose(pose, t, v.scale)[1]
		end
	else
		local foot = pos - Vector3.yAxis * (if kind == "robot" then 2.8 else 2.9)
		frame = CFrame.lookAt(foot, foot - v.heading)
	end
	local moved = v.transform ~= frame
	if moved then
		v.model:PivotTo(frame)
		v.transform = frame
	end
	if not v.bind[1] or (pose == "IDLE" and not changed and (v.mesh or not moved)) then
		return
	end
	local poses = samplePose(pose, t, v.scale)
	local rootBind = v.bind[1]
	local base = frame * rootBind * poses[1]
	for i = 1, #joints do
		if v.mesh then
			local bone = v.bones[i]
			if bone then
				bone.Transform = poses[i]
			end
		else
			local group = v.groups[i]
			if group then
				group:PivotTo(if i == 1 then base else base * rootBind:ToObjectSpace(v.bind[i]) * poses[i])
			end
		end
	end
end

local artDistances = { Low = 72, Medium = 90, High = 108 }
local function artDistance(): number
	local selected = playerGui:GetAttribute("Content05Quality")
	local distance = if type(selected) == "string" then artDistances[selected] else nil
	if distance then
		return distance
	end
	local level = rendering.SavedQualityLevel.Value
	if level == 0 then
		return if input.TouchEnabled and not input.KeyboardEnabled then 72 else 90
	end
	return if level <= 3 then 72 elseif level >= 8 then 108 else 90
end

local function reconcile()
	local avatar = player.Character
	local root = if avatar then avatar:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	local desired: { [BasePart]: { string } } = {}
	if root then
		local radius = artDistance()
		for _, object in entities:GetChildren() do
			if not object:IsA("BasePart") or (object.Position - root.Position).Magnitude > radius then
				continue
			end
			local key, kind = identity(object)
			if key and catalog:FindFirstChild(key) then
				desired[object] = { key, kind }
			end
		end
		local key = theme("PLAYER")
		if key then
			desired[root] = { key, "skin" }
		end
		local held = heldItem()
		local hand = avatar and (avatar:FindFirstChild("RightHand") or avatar:FindFirstChild("Right Arm"))
		if held and hand and hand:IsA("BasePart") then
			desired[hand] = { held, "hand" }
		end
	end
	for source, key in pending do
		if not desired[source] or desired[source][1] ~= key then
			pending[source] = nil
		end
	end
	for source, v in active do
		if not desired[source] or desired[source][1] ~= v.key then
			remove(source)
		end
	end
	for source, wanted in desired do
		if active[source] then
			local old=active[source]
            local previous=old.model:GetAttribute("ProductMeshLOD")
            local level=heroLevel(source,wanted[1],previous)
            if level and previous~=level and not loading and os.clock()>=(retryAt[source] or 0) then
                retryAt[source]=os.clock()+3
                make(source,wanted[1],wanted[2],level)
            end
            if active[source].kind == "skin" then
				hideOriginal(active[source])
			end
		elseif not loading then
			make(source, wanted[1], wanted[2], heroLevel(source,wanted[1],nil))
		end
	end
end
local elapsed, refresh = 0, 0
local connection = RunService.PreSimulation:Connect(function(dt)
	elapsed += dt
	refresh += dt
	if elapsed < 1 / 24 then
		return
	end
	elapsed = 0
	if refresh >= 0.15 then
		refresh = 0
		confirmedDead = world:GetAttribute("Phase") == "DEAD_PENDING"
		reconcile()
	end
	local now = os.clock()
	for source, visual in active do
		if source.Parent then
			update(visual, now)
		else
			remove(source)
		end
	end
end)
script.Destroying:Connect(function()
	connection:Disconnect()
	table.clear(pending)
	for source in active do
		remove(source)
	end
	folder:Destroy()
end)
