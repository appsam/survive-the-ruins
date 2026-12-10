--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Input = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local ClientState = require("./ClientState")
local ClientCommands = require("./ClientCommands")
local Projection = require("./Projection")
local PresentationMath = require("./presentation/PresentationMath")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

if not RunService:IsStudio() or game.GameId ~= 0 or game.PlaceId ~= 0 then
	return
end
local English = require("./interface/English")
local ItemNames = require("./interface/ItemNames")
local Journal = require("./interface/Journal")
local Collection = require("./interface/Collection")
local namesById: {[string]: string} = {}
for korean, entry in ItemNames do namesById[entry.id] = korean end
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local function defaultPreference(key: string, value: string | number)
	if playerGui:GetAttribute("Content05" .. key) == nil then playerGui:SetAttribute("Content05" .. key, value) end
end
defaultPreference("Language", if string.sub(player.LocaleId:lower(), 1, 2) == "ko" then "ko" else "en")
defaultPreference("Quality", "Auto")
for _, key in { "MasterVolume", "EffectsVolume", "AmbientVolume" } do defaultPreference(key, 1) end
local statusNames: {[string]: string} = {
	IDLE="대기 중", MOVING="이동 중", WORKING="작업 중", DELIVERING="운반 중", WAIT_RESOURCE="자원 대기",
	WAIT_STORAGE="보관함 대기", NO_PATH="경로 없음", MANUAL_STOP="수동 정지", RETURN_CHARGE="귀환 중",
	QUEUE_CHARGE="충전 대기", CHARGING="충전 중", LOW_ENERGY="전력 부족", DEPLETED="방전",
	FOLLOW="동행", DEFEND="방어", EXPLORE="개척", HARVEST="채집", COLLECT="수거", HARVEST_CARRY="채집",
}
local function tr(source: string): string
	source = statusNames[source] or source
	if playerGui:GetAttribute("Content05Language") == "ko" then return source end
	local item = ItemNames[source]
	return English[source] or (if item then item.en else source)
end
local function contentName(id: string): string
	return tr(namesById[id] or id)
end
type RecipeInfo = { id: string, outputId: string, stationTypeId: string?, durationSeconds: number?,
	ingredients: {{contentId: string, required: number, bag: number, storage: number?}}?, canStart: boolean?, reason: string? }
type AccountView = {
	recipeBook: {RecipeInfo}?,
	jobProgress: {stationId: string, jobId: string, remainingSeconds: number, status: string}?,
	weaponDetail: { reserve: number?, reloading: boolean? }?,
	durabilityCaps: {[string]: number}?,
	collectOptions: Collection.Options?,
	journal: { records: {[string]: number}, milestones: {[string]: boolean} }?,
	wardrobe: { owned: {[string]: boolean}, equipped: {[string]: string}, canSelect: boolean }?,
	offers: { [string]: { price: number?, owned: boolean? } }?,
}
type View = Projection.View & AccountView
local remotes = ReplicatedStorage:WaitForChild("CoreRemotes")
local sync = remotes:WaitForChild("StateSync") :: RemoteEvent
local command = remotes:WaitForChild("Command") :: RemoteEvent
local result = remotes:WaitForChild("CommandResult") :: RemoteEvent
local fixtures = ReplicatedStorage:FindFirstChild("Proto08Fixture")
local preview = if fixtures then fixtures:WaitForChild("Exchange") :: RemoteEvent else nil
local gameplayView = if not preview then remotes:WaitForChild("GameplayView") :: RemoteEvent else nil
local world = Workspace:WaitForChild("WorldView")
local projection: View? = nil

local palette = {
	ink = Color3.fromRGB(24, 34, 33),
	panel = Color3.fromRGB(34, 48, 44),
	control = Color3.fromRGB(57, 74, 67),
	paper = Color3.fromRGB(241, 240, 222),
	muted = Color3.fromRGB(180, 198, 181),
	green = Color3.fromRGB(137, 206, 151),
	amber = Color3.fromRGB(248, 197, 110),
	red = Color3.fromRGB(238, 148, 123),
}
local function round(object: GuiObject, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = object
end
local function box(parent: Instance, name: string, size: UDim2, position: UDim2): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size, frame.Position = size, position
	frame.BackgroundColor3 = palette.ink
	frame.BorderSizePixel = 0
	frame.Parent = parent
	round(frame, 8)
	return frame
end
local function label(parent: Instance, name: string, text: string, size: UDim2, position: UDim2): TextLabel
	local node = Instance.new("TextLabel")
	node.Name, node.Text = name, text
	node.Size, node.Position = size, position
	node.TextSize, node.Font = 15, Enum.Font.GothamMedium
	node.TextColor3 = palette.paper
	node.BackgroundTransparency = 1
	node.Parent = parent
	return node
end
local function button(parent: Instance, name: string, text: string, size: UDim2, position: UDim2): TextButton
	local node = Instance.new("TextButton")
	node.Name, node.Text = name, text
	node.Size, node.Position = size, position
	node.BackgroundColor3, node.TextColor3 = palette.control, palette.paper
	node.TextSize, node.Font = 15, Enum.Font.GothamBold
	node.BorderSizePixel = 0
	node.TextWrapped = true
	node.Parent = parent
	round(node, 7)
	return node
end

local gui = Instance.new("ScreenGui")
gui.Name = "SurvivalHUD"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.Parent = playerGui
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
local cue = Instance.new("BindableEvent")
cue.Name, cue.Parent = "Content05CommandCue", gui
for _, kind in { Enum.CoreGuiType.Health, Enum.CoreGuiType.Backpack, Enum.CoreGuiType.PlayerList } do
	pcall(function()
		StarterGui:SetCoreGuiEnabled(kind, false)
	end)
end
task.spawn(function()
	for _ = 1, 6 do
		local ok = pcall(function()
			StarterGui:SetCore("ResetButtonCallback", false)
		end)
		if ok then
			return
		end
		task.wait(0.5)
	end
end)

local status = box(gui, "Vitals", UDim2.fromOffset(176, 67), UDim2.fromOffset(12, 8))
local hp = label(status, "HP", tr("체력  —"), UDim2.new(1, -20, 0, 29), UDim2.fromOffset(10, 3))
local hunger = label(status, "Hunger", tr("포만감  —"), UDim2.new(1, -20, 0, 29), UDim2.fromOffset(10, 32))
hp.TextColor3, hunger.TextColor3 = palette.green, palette.amber
hp.TextXAlignment, hunger.TextXAlignment = Enum.TextXAlignment.Left, Enum.TextXAlignment.Left
local reload = button(gui, "Reload", "", UDim2.fromOffset(103, 44), UDim2.new(1, -12, 0, 82))
reload.AnchorPoint, reload.Visible = Vector2.new(1, 0), false
local clock = box(gui, "Clock", UDim2.fromOffset(129, 67), UDim2.new(1, -12, 0, 8))
clock.AnchorPoint = Vector2.new(1, 0)
local day = label(clock, "Day", tr("연결 대기"), UDim2.fromScale(1, 0.53), UDim2.fromOffset(0, 3))
day.Font = Enum.Font.GothamBold
local phase = label(clock, "Phase", "—", UDim2.fromScale(1, 0.40), UDim2.fromScale(0, 0.53))
phase.TextColor3, phase.TextSize = palette.muted, 12

local bar = box(gui, "Quickslots", UDim2.fromOffset(252, 56), UDim2.new(0.5, 0, 1, -12))
bar.AnchorPoint = Vector2.new(0.5, 1)
local slots: { TextButton } = {}
local action = button(gui, "Action", tr("공격"), UDim2.fromOffset(103, 54), UDim2.new(1, -14, 1, -110))
action.AnchorPoint = Vector2.new(1, 1)
action.BackgroundColor3 = palette.amber
action.TextColor3 = palette.ink
local interact = button(gui, "Interact", "", UDim2.fromOffset(103, 48), UDim2.new(1, -14, 1, -170))
interact.AnchorPoint, interact.Visible = Vector2.new(1, 1), false
local notice = label(gui, "Notice", "", UDim2.new(0.8, 0, 0, 34), UDim2.new(0.5, 0, 1, -71))
notice.AnchorPoint = Vector2.new(0.5, 1)
notice.TextWrapped, notice.BackgroundColor3 = true, palette.ink
notice.TextColor3 = palette.paper
local toolbar = box(gui, "Tools", UDim2.fromOffset(242, 50), UDim2.fromOffset(12, 82))
local openBag = button(toolbar, "Bag", tr("가방"), UDim2.fromOffset(65, 44), UDim2.fromOffset(3, 3))
local openFacilities =
	button(toolbar, "Facilities", tr("제작·로봇"), UDim2.fromOffset(93, 44), UDim2.fromOffset(72, 3))

local openMenu = button(toolbar, "Menu", tr("메뉴"), UDim2.fromOffset(70, 44), UDim2.fromOffset(169, 3))
openMenu.BackgroundColor3 = palette.green
openMenu.TextColor3 = palette.ink
local function arrangeHud()
	local wide = gui.AbsoluteSize.X >= 652
	clock.AnchorPoint = Vector2.new(if wide then .5 else 1, 0)
	clock.Position = if wide then UDim2.new(.5,0,0,8) else UDim2.new(1,-12,0,8)
	toolbar.AnchorPoint = Vector2.new(1,0)
	toolbar.Position = UDim2.new(1, -12, 0, if wide then 8 else 80)
	reload.Position = UDim2.new(1, -12, 0, if wide then 67 else 136)
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(arrangeHud)
arrangeHud()
if preview then
	local badge =
		label(gui, "FixtureIndicator", tr("세부 기능 · 모의"), UDim2.fromOffset(126, 26), UDim2.fromOffset(12, 133))
	badge.BackgroundColor3, badge.BackgroundTransparency = palette.ink, 0.12
	badge.TextColor3, badge.TextSize = palette.amber, 12
	round(badge, 6)
end

local panel = box(gui, "Panel", UDim2.new(1, -24, 1, -20), UDim2.fromScale(0.5, 0.50))
panel.AnchorPoint, panel.Visible, panel.Active = Vector2.new(0.5, 0.5), false, true
panel.BackgroundColor3 = palette.panel
local outline = Instance.new("UIStroke")
outline.Color, outline.Transparency, outline.Thickness, outline.Parent = palette.green, .55, 1, panel
local bounds = Instance.new("UISizeConstraint")
bounds.MaxSize = Vector2.new(584, 612)
bounds.Parent = panel
local title = label(panel, "Title", "", UDim2.new(1, -166, 0, 50), UDim2.fromOffset(14, 0))
title.TextXAlignment, title.TextSize = Enum.TextXAlignment.Left, 19
local close = button(panel, "Close", tr("닫기"), UDim2.fromOffset(62, 44), UDim2.new(1, -68, 0, 4))
local back = button(panel, "Back", tr("뒤로"), UDim2.fromOffset(62, 44), UDim2.new(1, -135, 0, 4))
panel.ZIndex = 5
notice.ZIndex = 6
local list = Instance.new("ScrollingFrame")
list.Name = "Rows"
list.BackgroundTransparency = 1
list.Position = UDim2.fromOffset(12, 56)
list.Size = UDim2.new(1, -24, 1, -66)
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.CanvasSize = UDim2.fromOffset(0, 0)
list.ScrollBarThickness = 4
list.ScrollBarImageColor3 = palette.green
list.Parent = panel
local menuGrid = Instance.new("UIGridLayout")
menuGrid.CellPadding = UDim2.fromOffset(6, 6)
menuGrid.SortOrder = Enum.SortOrder.LayoutOrder
local stack = Instance.new("UIListLayout")
stack.Padding = UDim.new(0, 6)
stack.SortOrder = Enum.SortOrder.LayoutOrder
stack.Parent = list

local feedbackText: { [string]: string } = {
	NOT_OWNER = "권한이 없습니다", COOLDOWN = "재사용 대기 중", POWER_UNAVAILABLE = "전력 공급이 필요합니다",
	DURABILITY_ZERO = "내구도가 부족합니다", STATION_BUSY = "작업대 사용 중", AMMO_EMPTY = "탄약이 없습니다",
	REGION_LOCKED = "구역이 잠겨 있습니다", PAYMENT_PENDING = "부활 요청 처리 중", ENTITLEMENT_REQUIRED = "사용 권리가 필요합니다",
	LIMIT_REACHED = "요청 한도 도달", CONFLICT = "다시 동기화해 주세요", STORAGE_UNAVAILABLE = "저장 연결 대기",
	OK = "처리 완료",
	PARTIAL = "일부만 옮겼습니다",
	NOT_READY = "서버 동기화 대기 중",
	OUT_OF_RANGE = "대상에 더 가까이 이동하세요",
	BLOCKED = "경로가 막혀 있습니다",
	INVENTORY_FULL = "가방에 빈 슬롯이 없습니다",
	INSUFFICIENT_ITEMS = "재료가 부족합니다",
	STALE_SESSION = "세션 다시 연결 중",
	STALE_RUN = "현재 생존 기록을 확인 중",
	STALE_REQUEST = "상태를 다시 확인 중",
	INVALID_TARGET = "대상을 찾을 수 없습니다",
	EMPTY_QUICKSLOT = "선택한 퀵슬롯이 비었습니다. 가방에서 장비를 지정하세요.",
	WRONG_EQUIPMENT = "이 행동에 맞는 무기나 도구를 선택하세요.",
	RATE_LIMITED = "잠시 후 다시 시도하세요",
	TIMEOUT = "응답 지연 · 다시 시도하세요",
	INVALID_STATE = "현재 사용할 수 없습니다",
	BAD_REQUEST = "사용할 수 없는 요청입니다",
	DEAD_PENDING = "사망 선택 화면을 확인하세요",
	PRICE_UNAVAILABLE = "가격 정보를 불러올 수 없습니다",
}
local noticeIndex = 0
local function message(text: string)
	noticeIndex += 1
	local index = noticeIndex
	notice.Text, notice.BackgroundTransparency = text, 0.12
	task.delay(3, function()
		if index == noticeIndex then
			notice.Text, notice.BackgroundTransparency = "", 1
		end
	end)
end
local snapshotNeeded = true
local requests = ClientCommands.new(ClientState.read, function(request)
	if preview and request.command ~= "Inventory.SelectQuickslot" then
		preview:FireServer("command", request)
	else
		command:FireServer(request)
	end
end, function(code)
	if code == "STALE_SESSION" or code == "STALE_RUN" or code == "STALE_REQUEST" then
		snapshotNeeded = true
	end
	message(if feedbackText[code] then tr(feedbackText[code]) else tr("요청 실패 · ") .. code)
end, os.clock, function(commandName, payload, reply)
	cue:Fire(commandName, payload, reply.ok, reply.code, projection ~= nil and projection.weapon ~= nil)
end)
local hold = ClientCommands.hold(requests, os.clock)
local function reloadWeapon()
	local weapon = if projection then projection.weapon else nil
	local current = ClientState.read()
	if
		weapon
		and current
		and current.fullSnapshot.runStatus == "ACTIVE"
		and world:GetAttribute("Phase") == "ACTIVE"
	then
		requests.send("Combat.Reload", { weaponItemId = weapon.id })
	end
end
reload.Activated:Connect(reloadWeapon)
local heldInput: InputObject? = nil

type Sheet = "Bag" | "Loot" | "Facilities" | "Death" | "Menu" | "Map" | "Records" | "Milestones" | "Shop" | "Settings" | "Collect" | "Recipes"
local page: Sheet? = nil
local confirmReset = false
local useItem: string? = nil
local placement: Projection.Build? = nil
local ghost: Part? = nil
local rejectedPlacement: string? = nil
local placementPoint: Vector3? = nil
local placementPending, placementBlocked = false, false
local placementGeneration = 0
local buildModel: Model? = nil
local ghostParts: {BasePart} = {}
local rotation = 0
local gridX, gridZ = 0, 0
local function rootPart(): BasePart?
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	return if humanoid then humanoid.RootPart else nil
end

local function stopHold()
	heldInput = nil
	hold.release()
end
local function clearPreview()
	placementGeneration += 1
	placement, rejectedPlacement, placementPoint = nil, nil, nil
	placementPending, placementBlocked = false, false
	if buildModel then buildModel:Destroy() buildModel = nil end
	table.clear(ghostParts)
	if ghost then
		ghost:Destroy()
		ghost = nil
	end
end
local function selectSlot(index: number)
	if page then return end
	if placement then clearPreview() end
	local current = ClientState.read()
	if current and current.fullSnapshot.runStatus == "ACTIVE" then
		requests.send("Inventory.SelectQuickslot", { index = index }, nil, true)
	end
end
for index = 1, 5 do
	local cell = button(
		bar,
		"Slot" .. index,
		tostring(index),
		UDim2.fromOffset(44, 46),
		UDim2.fromOffset(5 + (index - 1) * 49, 5)
	)
	cell.TextWrapped, cell.TextSize = true, 11
	cell.Activated:Connect(function()
		selectSlot(index)
	end)
	slots[index] = cell
end

local phaseLabels: { [string]: string } = {
	AWAITING_AUTHORITY = "동기화 중",
	LOADING = "불러오는 중",
	LOAD_FAILED = "불러오기 실패",
	PAUSED_STORAGE = "저장 연결 대기",
	SAVING_TRANSITION = "저장 중",
	SESSION_LOST = "세션 연결 끊김",
	DEAD_PENDING = "사망",
	CLOSING = "종료 중",
}
local function meter(y: number, color: Color3)
	local rail = box(status, "Track", UDim2.new(1, -20, 0, 3), UDim2.fromOffset(10, y))
	rail.BackgroundColor3 = palette.control
	local fill = box(rail, "Fill", UDim2.fromScale(0, 1), UDim2.fromOffset(0, 0))
	fill.BackgroundColor3 = color
	return fill
end
local hpFill, hungerFill = meter(30, palette.green), meter(60, palette.amber)
local function selectedMap(): Model?
	local selected = Workspace:GetAttribute("ActiveMapName")
	for _, name in { if type(selected) == "string" then selected else "", "RuinsDistrict", "DEV-PROTO-07" } do
		local candidate = if name ~= "" then Workspace:FindFirstChild(name) else nil
		if candidate and candidate:IsA("Model") and candidate:FindFirstChild("Buildings") then return candidate end
	end
	return nil
end

local function artIn(parent: GuiObject, id: string, size: UDim2, position: UDim2, modelOnly: boolean?): boolean
	local art = script.Parent:FindFirstChild("art")
	if not art then return false end
	local icons = art:FindFirstChild("Icons")
	local icon = if not modelOnly and icons and icons:GetAttribute("Ready") then icons:FindFirstChild(id) else nil
	if icon and icon:IsA("ImageLabel") then
		local tile = icon:Clone()
		tile.Name, tile.Size, tile.Position = "Art", size, position
		tile.BackgroundTransparency, tile.Visible, tile.Parent = 1, true, parent
		return true
	end
	local catalog = art:FindFirstChild("Catalog")
	local original = if catalog then catalog:FindFirstChild(id) else nil
	if not original or not original:IsA("Model") then return false end
	local viewport = Instance.new("ViewportFrame")
	viewport.Name, viewport.Size, viewport.Position = "Art", size, position
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(178, 182, 170)
	viewport.LightColor = Color3.fromRGB(255, 241, 209)
	viewport.LightDirection = Vector3.new(-1, -1.4, -.8)
	local copy = original:Clone()
	copy.Parent = viewport
	local camera = Instance.new("Camera")
	camera.FieldOfView = 36
	camera.Parent = viewport
	local function aim(model: Model)
		local transform, extent = model:GetBoundingBox()
		local distance = math.max(.1, extent.Magnitude * .53 / math.tan(math.rad(18)))
		camera.CFrame = CFrame.lookAt(transform.Position + Vector3.new(.45, .45, .78).Unit * distance, transform.Position)
	end
	aim(copy)
	viewport.CurrentCamera, viewport.Parent = camera, parent
	if modelOnly then
		local acquire = art:FindFirstChild("AcquireVisual")
		if acquire and acquire:IsA("BindableFunction") then
			task.spawn(function()
				local ok, visual = pcall(function() return acquire:Invoke(id, 1) end)
				if not ok or typeof(visual) ~= "Instance" or not visual:IsA("Model") then return end
				if not viewport.Parent then visual:Destroy() return end
				visual.Parent = viewport
				aim(visual)
				copy:Destroy()
				viewport:SetAttribute("RenderPath", visual:GetAttribute("RenderPath"))
			end)
		end
	end
	return true
end
local artSlots: {[number]: string} = {}
local function showHud()
	local current = ClientState.read()
	local full = if current then current.fullSnapshot else nil
	hp.Text = if full then tr("체력  ") .. math.ceil(full.hp) .. " / 100" else tr("체력  —")
	hunger.Text = if full then tr("포만감  ") .. math.ceil(full.hunger) .. " / 100" else tr("포만감  —")
	hpFill.Size = UDim2.fromScale(if full then math.clamp(full.hp / 100, 0, 1) else 0, 1)
	hungerFill.Size = UDim2.fromScale(if full then math.clamp(full.hunger / 100, 0, 1) else 0, 1)
	if full and full.hunger <= 30 then
		hunger.Text = tr(if full.hunger <= 0 then "굶주림" elseif full.hunger <= 10 then "위험" else "주의") .. "   " .. math.ceil(full.hunger) .. " / 100"
	end
	hungerFill.BackgroundColor3 = if full and full.hunger <= 10 then palette.red else palette.amber
	local currentDay, period = world:GetAttribute("Day"), world:GetAttribute("Period")
	local activeSeconds, statusPhase = world:GetAttribute("ActiveSeconds"), world:GetAttribute("Phase")
	day.Text = if currentDay and period
		then string.format("%s %s  /  %s", tr("날짜"), tostring(currentDay), tr(if period == "NIGHT" then "밤" else "낮"))
		else tr("연결 대기")
	local minutes = if type(activeSeconds) == "number" then math.floor(PresentationMath.clockHours(activeSeconds) * 60) % 1440 else nil
	phase.Text = if statusPhase == "ACTIVE" and minutes
		then string.format("%02d:%02d", math.floor(minutes / 60), minutes % 60)
		else tr(phaseLabels[tostring(statusPhase)] or "대기 중")
	local weapon = if projection then projection.weapon else nil
	reload.Visible = weapon ~= nil
	if weapon then
		local detail = if projection then projection.weaponDetail else nil
		reload.Text = if detail and detail.reloading then tr("재장전 중")
			elseif detail and detail.reserve ~= nil then tr("탄약") .. "  " .. weapon.loaded .. " / " .. detail.reserve
			else string.format(tr("재장전 %d/%d"), weapon.loaded, weapon.capacity)
	end
	local hudItems: { [string]: Projection.Item } = {}
	if projection then
		for _, item in projection.items do
			hudItems[item.id] = item
		end
		for _, item in projection.equipped do
			hudItems[item.id] = item
		end
	end
	for index, cell in slots do
		local selected = full ~= nil and full.selectedSlot == index
		cell.BackgroundColor3 = if selected then palette.green else palette.control
		cell.TextColor3 = if selected then palette.ink else palette.paper
		local ref = if projection then projection.quickslots[index] else nil
		local item = if ref then hudItems[ref] else nil
		local name = if item then item.name else nil
		local id = if name and ItemNames[name] then ItemNames[name].id else nil
		if artSlots[index] ~= id then
			local old = cell:FindFirstChild("Art")
			if old then old:Destroy() end
			artSlots[index] = if id and artIn(cell, id, UDim2.fromOffset(34, 31), UDim2.fromOffset(5, 12)) then id else nil
		end
		cell.TextYAlignment = if artSlots[index] then Enum.TextYAlignment.Top else Enum.TextYAlignment.Center
		local count = cell:FindFirstChild("Count")
		if not count then
			count = label(cell, "Count", "", UDim2.new(1,-3,0,16), UDim2.new(0,0,1,-17))
			local badge = count :: TextLabel
			badge.TextXAlignment, badge.TextSize, badge.Font = Enum.TextXAlignment.Right, 12, Enum.Font.GothamBold
			badge.TextStrokeTransparency, badge.TextStrokeColor3 = .3, palette.ink
		end
		local badge = count :: TextLabel
		badge.Text = if item and item.quantity > 1 then "×" .. item.quantity else ""
		badge.ZIndex = 2
		local cap = if item and projection and projection.durabilityCaps then projection.durabilityCaps[item.id] else nil
		local durability = cell:FindFirstChild("Durability")
		if cap and cap > 0 and item and item.durability then
			local gauge = if durability and durability:IsA("Frame") then durability else box(cell, "Durability", UDim2.fromOffset(0,2), UDim2.new(0,2,1,-3))
			gauge.ZIndex, gauge.BackgroundColor3 = 2, palette.amber
			gauge.Size = UDim2.fromOffset(math.clamp(item.durability/cap,0,1)*40,2)
		elseif durability then durability:Destroy() end
		cell.Text = tostring(index) .. (if artSlots[index] then "" else "\n" .. (if name then tr(name) else "—"))
	end
end

local function row(text: string, key: string?, callback: (() -> ())?)
	local order = #list:GetChildren()
	if key and callback then
		local control = button(list, key, text, UDim2.new(1, -8, 0, 44), UDim2.fromOffset(0, 0))
		control.LayoutOrder = order
		control.TextWrapped = true
		control.Activated:Connect(callback)
	else
		local line = label(list, "Detail", text, UDim2.new(1, -8, 0, 36), UDim2.fromOffset(0, 0))
		line.LayoutOrder, line.TextWrapped = order, true
		line.TextColor3 = palette.muted
	end
end
local setPage: (Sheet?) -> ()
local function heading(text: string)
	local header = box(list, "Section", UDim2.new(1, -8, 0, 31), UDim2.fromOffset(0, 0))
	header.LayoutOrder, header.BackgroundTransparency = #list:GetChildren() - 1, 1
	local accent = box(header, "Accent", UDim2.fromOffset(3, 16), UDim2.fromOffset(1, 8))
	accent.BackgroundColor3 = palette.amber
	local caption = label(header, "Caption", tr(text), UDim2.new(1, -17, 1, 0), UDim2.fromOffset(13, 0))
	caption.TextColor3, caption.TextXAlignment, caption.Font = palette.amber, Enum.TextXAlignment.Left, Enum.Font.GothamBold
end

local function itemCard(item: Projection.Item)
	local frame = box(list, "Item", UDim2.new(1, -8, 0, 54), UDim2.fromOffset(0, 0))
	frame.LayoutOrder = #list:GetChildren() - 1
	local def = ItemNames[item.name]
	if def then artIn(frame, def.id, UDim2.fromOffset(46, 46), UDim2.fromOffset(4, 4)) end
	local text = tr(item.name) .. (if item.durability then tr(" · 내구도 ") .. item.durability else "")
	local name = label(frame, "Name", text, UDim2.new(1, -128, 1, 0), UDim2.fromOffset(57, 0))
	name.TextXAlignment, name.TextWrapped = Enum.TextXAlignment.Left, true
	local quantity = label(frame, "Quantity", "×" .. item.quantity, UDim2.fromOffset(59, 54), UDim2.new(1, -65, 0, 0))
	quantity.TextColor3, quantity.Font = palette.green, Enum.Font.GothamBold
end

local function changeRow(key: string, caption: string, value: string, callback: () -> ())
	local panelRow = button(list, key, "", UDim2.new(1, -8, 0, 48), UDim2.fromOffset(0, 0))
	panelRow.LayoutOrder = #list:GetChildren() - 1
	local left = label(panelRow, "Caption", caption, UDim2.new(.48, -16, 1, 0), UDim2.fromOffset(12, 0))
	left.TextWrapped, left.TextXAlignment = true, Enum.TextXAlignment.Left
	local right = label(panelRow, "Value", value .. "  ›", UDim2.new(.52, -12, 1, 0), UDim2.fromScale(.48, 0))
	right.TextWrapped, right.TextXAlignment, right.TextColor3 = true, Enum.TextXAlignment.Right, palette.green
	panelRow.Activated:Connect(callback)
end

local mapZoom = 1
local updateMapPosition: (() -> ())? = nil
local function mapPage(redraw: () -> ())
	local map = selectedMap()
	if not map then row(tr("지도 연결 대기"), nil, nil) return end
	local terrain = map:FindFirstChild("Terrain")
	local ground = (if terrain then terrain:FindFirstChild("Ground") else nil) or map:FindFirstChild("Ground")
	if not ground or not ground:IsA("BasePart") then row(tr("지도 연결 대기"), nil, nil) return end
	local formal = map:FindFirstChild("Gates") ~= nil
	local origin = ground.Position
	local span = math.max(ground.Size.X, ground.Size.Z)
	local width = math.max(150, list.AbsoluteSize.X - 8)
	local base = math.max(148, math.min(width - 12, list.AbsoluteSize.Y - 12))
	local sideLegend = width - base >= 150 and base >= 185
	local holder = box(list, "MapCanvas", UDim2.new(1, -8, 0, base + 8), UDim2.fromOffset(0, 0))
	holder.LayoutOrder = #list:GetChildren() - 1
	local chart = Instance.new("Frame")
	chart.Name, chart.Size = "Map", UDim2.fromOffset(base, base)
	chart.AnchorPoint = Vector2.new(if sideLegend then 0 else .5, .5)
	chart.Position = if sideLegend then UDim2.fromOffset(4, base/2+4) else UDim2.fromScale(.5, .5)
	local border = Instance.new("UIStroke")
	border.Thickness, border.Color, border.Parent = 1, Color3.fromRGB(129,149,135), chart
	chart.ClipsDescendants, chart.BorderSizePixel = true, 0
	chart.BackgroundColor3, chart.Parent = Color3.fromRGB(59, 79, 69), holder
	local root = rootPart()
	local center = if mapZoom > 1 and root then root.Position else origin
	local size = span / mapZoom
	local function coord(x: number, z: number): UDim2
		return UDim2.fromScale((x - center.X) / size + .5, (z - center.Z) / size + .5)
	end
	local function patch(name: string, x: number, z: number, w: number, d: number, color: Color3, depth: number)
		local stamp = Instance.new("Frame")
		stamp.Name, stamp.AnchorPoint = name, Vector2.new(.5, .5)
		stamp.Position, stamp.Size = coord(x, z), UDim2.fromScale(w / size, d / size)
		stamp.BackgroundColor3, stamp.BorderSizePixel, stamp.ZIndex, stamp.Parent = color, 0, depth, chart
	end
	local function unlocked(region: string?): boolean
		return region == nil or region == "S" or ((region == "A" or region == "B")
			and (world:GetAttribute("Region" .. region) == "OPEN" or map:GetAttribute("Region" .. region .. "Open") == true))
	end
	local function footprint(part: BasePart): (number, number)
		local x, z = part.CFrame.RightVector, part.CFrame.LookVector
		return math.abs(x.X) * part.Size.X + math.abs(z.X) * part.Size.Z,
			math.abs(x.Z) * part.Size.X + math.abs(z.Z) * part.Size.Z
	end
	local streets = map:FindFirstChild("Terrain") or map:FindFirstChild("Streets")
	if streets then
		for _, part in streets:GetChildren() do
			if part:IsA("BasePart") and (not formal or part.Name == "Road") then
				local w, d = footprint(part)
				patch("Road", part.Position.X, part.Position.Z, w, d, Color3.fromRGB(99, 110, 98), 1)
			end
		end
	end
	if formal then
		-- Show the full territorial outline, with no streets or sites revealed inside a locked district.
		local dim = {Color3.fromRGB(54,67,68), Color3.fromRGB(65,72,68), Color3.fromRGB(47,62,61), Color3.fromRGB(54,66,66)}
		for i, region in {"A","B","C","D"} do
			local sx, sz = if i % 2 == 1 then -1 else 1, if i < 3 then -1 else 1
			if not unlocked(region) then
				patch("Uncharted" .. region, origin.X+sx*span*.25, origin.Z+sz*span*.35, span*.5,span*.30,dim[i],2)
				patch("Uncharted" .. region, origin.X+sx*span*.35, origin.Z+sz*span*.10, span*.30,span*.20,dim[i],2)
			end
			-- The central square and four expansion zones share these boundary segments.
			local seam = Color3.fromRGB(106,123,112)
			patch("Boundary", origin.X, origin.Z+sz*span*.35, span*.004,span*.30,seam,3)
			patch("Boundary", origin.X+sx*span*.35, origin.Z, span*.30,span*.004,seam,3)
			patch("CentralBoundary", origin.X, origin.Z+sz*span*.2, span*.4,span*.004,seam,3)
			patch("CentralBoundary", origin.X+sx*span*.2, origin.Z, span*.004,span*.4,seam,3)
		end
	end
	local colors = { HOUSE = Color3.fromRGB(205, 207, 176), GROCERY = Color3.fromRGB(144, 207, 147),
		REPAIR_SHOP = Color3.fromRGB(233, 165, 113), WAREHOUSE = Color3.fromRGB(160, 167, 192),
		MEDICAL = Color3.fromRGB(245, 137, 136), POLICE = Color3.fromRGB(116, 187, 219) }
	local buildings = map:FindFirstChild("Buildings")
	if buildings then
		for _, model in buildings:GetChildren() do
			local floor = model:FindFirstChild("Floor", true)
			if floor and floor:IsA("BasePart") and unlocked(model:GetAttribute("RegionId")) then
				local w, d = footprint(floor)
				patch(model.Name, floor.Position.X, floor.Position.Z, w, d, colors[model:GetAttribute("BuildingType")] or palette.paper, 3)
			end
		end
	end
	local function tag(name: string, at: Vector3, text: string, color: Color3)
		local mark = label(chart, name, text, UDim2.fromOffset(38, 18), coord(at.X, at.Z))
		mark.AnchorPoint, mark.ZIndex = Vector2.new(.5,.5), 4
		mark.TextSize, mark.TextColor3, mark.Font = 13, color, Enum.Font.GothamBold
		mark.BackgroundTransparency, mark.BackgroundColor3 = .15, palette.ink
		round(mark, 3)
	end
	local gates = map:FindFirstChild("Gates")
	if gates then
		tag("CentralDistrict", origin + Vector3.new(0,0,-span*.135), "S", palette.paper)
		for i, region in {"A","B","C","D"} do
			local sx, sz = if i%2 == 1 then -1 else 1, if i<3 then -1 else 1
			local anchor = origin + Vector3.new(sx*span*.3,0,sz*span*.3)
			tag("District" .. region, anchor, region, if unlocked(region) then palette.green else palette.amber)
			local gate = gates:FindFirstChild(region)
			if gate and gate:IsA("BasePart") then
				local pin = box(chart, "Gate" .. region, UDim2.fromOffset(7,5), coord(gate.Position.X,gate.Position.Z))
				pin.AnchorPoint, pin.ZIndex = Vector2.new(.5,.5), 4
				pin.BackgroundColor3 = if unlocked(region) then palette.green else palette.amber
			end
		end
	end
	local arenas = map:FindFirstChild("Arenas")
	if arenas then
		for _, arena in arenas:GetChildren() do
			if arena:IsA("BasePart") and (arena.Name == "A" or arena.Name == "B") and unlocked(arena.Name) then
				tag("Arena" .. arena.Name, arena.Position, "BOSS", palette.red)
			end
		end
	else
		local trial = map:FindFirstChild("BossArena")
		local floor = if trial then trial:FindFirstChild("ArenaFloor") else nil
		if floor and floor:IsA("BasePart") and unlocked("A") then tag("ArenaA", floor.Position, "BOSS", palette.red) end
		local gate = if trial then trial:FindFirstChild("ExpansionBarrier") else nil
		if gate and gate:IsA("Model") then tag("GateA", gate:GetPivot().Position, "A", palette.amber) end
	end
	local marker = box(chart, "Player", UDim2.fromOffset(10, 10), UDim2.fromScale(.5, .5))
	marker.AnchorPoint, marker.ZIndex, marker.BackgroundColor3 = Vector2.new(.5,.5), 5, palette.green
	local line = Instance.new("UIStroke")
	line.Color, line.Thickness, line.Parent = palette.paper, 1.5, marker
	updateMapPosition = function()
		local avatar = rootPart()
		marker.Visible = avatar ~= nil
		if avatar then marker.Position = coord(avatar.Position.X, avatar.Position.Z) end
	end
	if updateMapPosition then updateMapPosition() end
	local function zoom()
		mapZoom = if mapZoom == 1 then 2 else 1
		redraw()
	end
	local legendText = {HOUSE="주택", GROCERY="식료품점", REPAIR_SHOP="정비소", WAREHOUSE="창고", MEDICAL="의료소", POLICE="경찰서"}
	local function keyLine(parent: Frame, n: number, name: string, tint: Color3)
		local swatch = box(parent, "Swatch", UDim2.fromOffset(8,8), UDim2.fromOffset(7, n*20+7))
		swatch.BackgroundColor3 = tint
		local text = label(parent, "Key", tr(name), UDim2.new(1,-25,0,20), UDim2.fromOffset(21,n*20))
		text.TextSize, text.TextXAlignment = 13, Enum.TextXAlignment.Left
	end
	local detail
	if sideLegend then
		detail = box(holder,"Legend",UDim2.new(1,-base-20,1,-10),UDim2.fromOffset(base+14,5))
	else
		detail = box(list,"Legend",UDim2.new(1,-8,0,188),UDim2.fromOffset(0,0))
		detail.LayoutOrder = #list:GetChildren()-1
	end
	detail.BackgroundTransparency = 1
	keyLine(detail,0,"현재 위치",palette.green)
	keyLine(detail,1,"구역 입구",palette.amber)
	keyLine(detail,2,"보스 전장",palette.red)
	local visibleKinds = {"HOUSE","GROCERY","REPAIR_SHOP","WAREHOUSE","MEDICAL","POLICE"}
	for i, kind in visibleKinds do keyLine(detail, i+2, legendText[kind], colors[kind]) end
	if sideLegend and base >= 232 then
		local toggle = button(detail,"MapZoom",tr(if mapZoom == 1 then "확대" else "축소") .. "    " .. mapZoom .. "×",UDim2.new(1,-8,0,44),UDim2.new(0,0,1,-44))
		toggle.Activated:Connect(zoom)
	else
		changeRow("MapZoom",tr(if mapZoom == 1 then "확대" else "축소"), mapZoom .. "×", zoom)
	end
	local summary = {}
	for _, key in if formal then {"A","B","C","D"} else {"A"} do
		table.insert(summary, key .. " " .. tr(if unlocked(key) then "개방" else "잠김"))
	end
	row(table.concat(summary, "    ·    "), nil, nil)
	if formal then row("C / D    ·    " .. tr("추후 개방 예정"), nil, nil) end
end
local metricLabel = { lifetimeActiveSeconds="누적 생존 시간", lifetimeCrafts="누적 제작", lifetimeDeaths="누적 사망", successfulRevives="성공 부활",
	bestCompletedDays = "최고 완료일", bestNoDeathDays = "최장 무사망 생존일", lifetimeEnemyKills = "누적 적 처치",
	lifetimeHarvestUnits = "누적 채집", lifetimeFacilitiesPlaced = "시설 건설", lifetimeRobotsClaimed = "로봇 제작",
	regionFirstOpened = "구역 개방", lifetimeBossKills = "보스 처치", specialCraftFirstClaim = "최초 제작" }
local function journalPage(data: View?, achievements: boolean)
	local journal = if data then data.journal else nil
	if achievements then
		if not journal then row(tr("계정 업적 연결 대기"), nil, nil) end
		local lastMetric = ""
		for _, milestone in Journal do
			if lastMetric ~= milestone.metric then heading(metricLabel[milestone.metric]) end
			lastMetric = milestone.metric
			local name = if milestone.targetId then contentName(milestone.targetId) .. "  ·  " else ""
			local state = if not journal or journal.milestones[milestone.id] == nil then "—" elseif journal.milestones[milestone.id] then tr("달성") else "○"
			row(name .. tr(metricLabel[milestone.metric]) .. "  " .. milestone.threshold .. "     " .. state, nil, nil)
		end
	else
		local current = ClientState.read()
		if current then
			heading("이번 생존")
			local dayNumber = world:GetAttribute("Day") or current.fullSnapshot.day
			row(tr("날짜") .. "    " .. tostring(dayNumber), nil, nil)
		end
		heading("계정 기록")
		if not journal then row(tr("기록 연결 대기"), nil, nil) end
		row(tr("업적") .. "   ›", "Milestones", function() setPage("Milestones") end)
		for _, field in {"bestCompletedDays","bestNoDeathDays","lifetimeEnemyKills","lifetimeHarvestUnits","lifetimeFacilitiesPlaced","lifetimeRobotsClaimed","lifetimeActiveSeconds","lifetimeCrafts","lifetimeDeaths","successfulRevives"} do
			local count = if journal then journal.records[field] else nil
			local value = if count == nil then "—" elseif field == "lifetimeActiveSeconds" then string.format("%d:%02d:%02d", math.floor(count/3600), math.floor(count/60)%60, count%60) else tostring(count)
			row(tr(metricLabel[field]) .. "     " .. value, nil, nil)
		end
	end
end

local themeIndex, subject = 1, 0
local themeNames = {"탐사지기", "용접공", "야간 측량사"}
local function shopPage(data: View?, redraw: () -> ())
	local theme = string.format("THEME-%02d", themeIndex)
	local bot = string.format("BOT-%02d", subject)
	local skin = if subject == 0 then theme else bot .. "_" .. theme
	local wardrobe = if data then data.wardrobe else nil
	local target = if subject == 0 then "PLAYER" elseif data and data.robot and data.robot.definitionId == bot then data.robot.id else nil
	local offers = if data then data.offers else nil
	local function offerText(key: string): string
		local offer = if offers then offers[key] else nil
		return if offer and offer.owned then tr("보유") elseif offer and offer.price ~= nil then string.format("R$ %d", offer.price) else "—"
	end
	heading("스킨 미리보기")
	local card = box(list, "SkinPreview", UDim2.new(1, -8, 0, 155), UDim2.fromOffset(0, 0))
	card.LayoutOrder = #list:GetChildren() - 1
	local subjectName = if subject == 0 then tr("플레이어") else contentName(bot)
	local skinArt = artIn(card, skin, UDim2.fromScale(.52,1), UDim2.fromScale(.45,0), true)
	local caption = label(card, "SkinName", tr(themeNames[themeIndex]), UDim2.fromScale(.48,.36), UDim2.fromScale(.04,.17))
	caption.TextSize, caption.TextWrapped, caption.Font = 21, true, Enum.Font.GothamBold
	caption.TextXAlignment, caption.TextColor3 = Enum.TextXAlignment.Left, palette.paper
	local detail = label(card, "Subject", subjectName .. "   /   " .. offerText(string.format("PASS_SKIN_%02d", themeIndex)), UDim2.fromScale(.44,.35), UDim2.fromScale(.04,.51))
	detail.TextWrapped, detail.TextXAlignment, detail.TextColor3 = true, Enum.TextXAlignment.Left, palette.green
	if not skinArt then label(card, "ModelStatus", tr("표시할 모델이 없습니다"), UDim2.fromScale(.48,1), UDim2.fromScale(.50,0)).TextWrapped = true end
	changeRow("Theme", tr("스킨 미리보기"), tr(themeNames[themeIndex]), function() themeIndex = themeIndex % 3 + 1 redraw() end)
	changeRow("SkinSubject", tr("선택"), subjectName, function() subject = (subject + 1) % 7 redraw() end)
	if not wardrobe then row(tr("권리 연결 대기"), nil, nil)
	elseif wardrobe.owned[theme] == nil then row(tr("권리 연결 대기"), nil, nil)
	elseif wardrobe.owned[theme] == false then row(tr("미보유"), nil, nil)
	elseif not target then row(tr("로봇을 가까이에서 선택하세요"), nil, nil)
	elseif wardrobe.equipped[target] == theme then row(tr("착용 중"), nil, nil)
	elseif wardrobe.canSelect then
		row(tr("선택한 외형 착용"), "EquipSkin", function()
			local live = projection
			local rights = if live then live.wardrobe else nil
			if not rights or not rights.canSelect or not rights.owned[theme] then return end
			if subject > 0 and (not live or not live.robot or live.robot.id ~= target or live.robot.definitionId ~= bot) then return end
			requests.send("Skin.Select", { targetKind = if subject == 0 then "PLAYER" else "ROBOT", targetId = if subject > 0 then target else nil, themeId = theme })
		end)
	else row(tr("보유"), nil, nil) end
	heading("편의 상품")
	row(tr("가방 슬롯 +6") .. "     " .. offerText("PASS_INV_06"), nil, nil)
	row(tr("보관함 슬롯 +12") .. "     " .. offerText("PASS_STORAGE_12"), nil, nil)
	if not offers then row(tr("상점·가격 연결 대기"), nil, nil) end
	row(tr("부활권은 사망 화면에서 확인합니다"), nil, nil)
end

local function settingsPage(redraw: () -> ())
	changeRow("Language", tr("언어"), if playerGui:GetAttribute("Content05Language") == "ko" then "한국어" else "English", function()
		playerGui:SetAttribute("Content05Language", if playerGui:GetAttribute("Content05Language") == "ko" then "en" else "ko")
	end)
	local levels = {"Auto","Low","Medium","High"}
	local labels = { Auto = "자동", Low = "낮음", Medium = "보통", High = "높음" }
	local quality = playerGui:GetAttribute("Content05Quality")
	changeRow("Quality", tr("그래픽 품질"), tr(labels[quality] or "자동"), function()
		playerGui:SetAttribute("Content05Quality", levels[(table.find(levels, quality) or 0) % #levels + 1])
		redraw()
	end)
	for _, preference in { {"MasterVolume","전체 음량"}, {"EffectsVolume","효과음"}, {"AmbientVolume","환경음"} } do
		local attribute = "Content05" .. preference[1]
		local value = math.round((playerGui:GetAttribute(attribute) or 1) * 100)
		local card = box(list, preference[1], UDim2.new(1, -8, 0, 50), UDim2.fromOffset(0, 0))
		card.LayoutOrder = #list:GetChildren() - 1
		local text = label(card, "Caption", tr(preference[2]) .. "   " .. value .. "%", UDim2.new(1, -120, 1, 0), UDim2.fromOffset(12, 0))
		text.TextXAlignment = Enum.TextXAlignment.Left
		for i, delta in {-10, 10} do
			local adjust = button(card, if delta < 0 then "Lower" else "Raise", if delta < 0 then "−" else "+", UDim2.fromOffset(44,44), UDim2.new(1, -99 + (i-1)*50, 0,3))
			adjust.Activated:Connect(function()
				playerGui:SetAttribute(attribute, math.clamp(value + delta, 0, 100) / 100)
				redraw()
			end)
		end
	end
end

local collectSelection: Collection.Selection = {}
local collectRobot: string? = nil
local function collectionPage(data: View?, redraw: () -> ())
	local robot = if data then data.robot else nil
	local robotId = if robot and (robot.definitionId == "BOT-01" or robot.definitionId == "BOT-02" or robot.definitionId == "BOT-05") then robot.id else nil
	if collectRobot ~= robotId then
		table.clear(collectSelection)
		collectRobot = robotId
		if robot and robotId then
			collectSelection.producer = robot.targetId
			collectSelection.output = robot.resourceId
			collectSelection.storage = robot.storageId
		end
	end
	local authority = if data then data.collectOptions else nil
	if not preview and (not robotId or not authority) then
		row(tr("설정할 작업 로봇이 없습니다"), nil, nil)
		return
	end
	local nearStorage = if data then data.storage else nil
	local options = authority or { enabled = false, producers = Collection.previewProducers,
		storages = if nearStorage then {{id = nearStorage.id, name = nearStorage.facilityId}} else {{id = "LOCAL-PREVIEW", name = "미리보기 보관함"}} }
	if not options.enabled then row(tr("수거 포트 연결 대기 · 미리보기"), nil, nil) end
	Collection.normalize(options, collectSelection)
	local producer = Collection.producer(options, collectSelection.producer)
	local function nextChoice<T>(entries: {T}, match: (T) -> boolean): T?
		if #entries == 0 then return nil end
		for i,entry in entries do if match(entry) then return entries[i % #entries + 1] end end
		return entries[1]
	end
	changeRow("Producer", tr("생산 시설 종류"), if producer then contentName(producer.definitionId) else "—", function()
		local nextEntry = nextChoice(options.producers, function(p) return p.definitionId == collectSelection.producer end)
		collectSelection.producer = if nextEntry then nextEntry.definitionId else nil
		Collection.normalize(options, collectSelection)
		redraw()
	end)
	changeRow("Output", tr("생산 품목"), if collectSelection.output then contentName(collectSelection.output) else "—", function()
		if producer then collectSelection.output = nextChoice(producer.outputs, function(id) return id == collectSelection.output end) end
		redraw()
	end)
	local storageName = "—"
	for _, s in options.storages do if s.id == collectSelection.storage then storageName = tr(s.name) end end
	changeRow("Storage", tr("지정 보관함"), storageName, function()
		local nextEntry = nextChoice(options.storages, function(s) return s.id == collectSelection.storage end)
		collectSelection.storage = if nextEntry then nextEntry.id else nil
		redraw()
	end)
	if authority and authority.enabled and robotId and collectSelection.storage then
		local destination = collectSelection.storage
		for _, resource in {"MAT-01", "MAT-02", "MAT-03", "MAT-04"} do
			row(tr("채집·입고 · ") .. contentName(resource), "Harvest", function()
				requests.send("Robot.Configure", {robotId=robotId, mode="HARVEST", resourceId=resource, storageId=destination})
			end)
		end
	end
	if Collection.payload(authority, collectSelection, robotId) then
		row(tr("수거 작업 적용"), "ApplyCollect", function()
			local live = projection
			if not live or not live.robot or live.robot.id ~= robotId then return end
			local payload = Collection.payload(live.collectOptions, collectSelection, robotId)
			if payload then requests.send("Robot.Configure", table.clone(payload) :: ClientCommands.Payload) end
		end)
	elseif options.enabled then row(tr(if robotId then "보관함 연결 대기" else "설정할 작업 로봇이 없습니다"), nil, nil) end
end
local function menuButton(key: Sheet, caption: string, motif: string?)
	local tile = button(list, key, "", UDim2.fromOffset(0,0), UDim2.fromOffset(0,0))
	tile.LayoutOrder = #list:GetChildren() - 1
	local decorated = motif ~= nil and artIn(tile, motif, UDim2.fromOffset(43, 43), UDim2.fromOffset(4, 7))
	if not decorated then
		local icon = Instance.new("Frame")
		icon.Name, icon.BackgroundTransparency = "Symbol", 1
		icon.Size, icon.Position, icon.Parent = UDim2.fromOffset(34,34), UDim2.fromOffset(9,11), tile
		local function shape(x: number, y: number, w: number, h: number, color: Color3, angle: number?)
			local stroke = Instance.new("Frame")
			stroke.Size, stroke.Position = UDim2.fromOffset(w,h), UDim2.fromOffset(x,y)
			stroke.BorderSizePixel, stroke.BackgroundColor3 = 0, color
			stroke.Rotation, stroke.Parent = angle or 0, icon
		end
		if key == "Map" then
			-- Three folded map panels joined by alternating ridges.
			for i, offset in {4,1,4} do
				local x = (i-1)*9+3
				shape(x,offset+4,9,19,if i==2 then palette.amber else palette.muted)
				shape(x,offset+11,9,2,palette.control,if i==2 then -18 else 18)
			end
		elseif key == "Settings" then
			for i,x in {9,22,14} do
				local y = 4 + (i-1)*10
				shape(3,y+2,28,2,palette.muted)
				shape(x,y,6,6,palette.amber)
			end
		elseif key == "Records" then
			for i,h in {10,17,23} do shape(3+(i-1)*10,27-h,6,h,if i==3 then palette.amber else palette.muted) end
			shape(2,29,29,2,palette.muted)
		else
			shape(6,6,22,22,palette.muted,45)
			shape(11,11,12,12,palette.control,45)
		end
	end
	local name = label(tile, "Caption", tr(caption), UDim2.new(1, -69, 1, -6), UDim2.fromOffset(50, 3))
	name.TextWrapped, name.TextXAlignment = true, Enum.TextXAlignment.Left
	name.Font = Enum.Font.GothamBold
	local arrow = label(tile, "Open", "›", UDim2.fromOffset(16, 56), UDim2.new(1, -18, 0, 0))
	arrow.TextSize, arrow.TextColor3 = 20, palette.muted
	tile.Activated:Connect(function() setPage(key) end)
end
local selectedRecipe: string? = nil
local recipeCategory = 1
local categories = {"전체", "무기·탄약", "도구", "장비", "소모품", "건설", "로봇", "기계·부품"}
local function recipePage(data: View, redraw: () -> ())
	local entries: {RecipeInfo} = {}
	local known: {[string]: boolean} = {}
	local actions: {[string]: () -> ()} = {}
	for _, entry in data.recipeBook or {} do
		table.insert(entries, entry)
		known[entry.id] = true
	end
	local function add(id: string, name: string, execute: () -> ())
		if not known[id] then
			local definition = ItemNames[name]
			table.insert(entries, {id = id, outputId = if definition then definition.id else name})
			known[id] = true
		end
		actions[id] = execute
	end
	for _, recipe in data.freeCraft or {} do
		add(recipe.id, recipe.name, function() requests.send("Craft.Instant", {recipeId = recipe.id}) end)
	end
	local station = data.station
	if station and not station.jobId then
		for _, recipe in station.recipes or {{id=station.recipeId, name=station.recipeName}} do
			add(recipe.id, recipe.name, function() requests.send("Craft.Start", {stationId=station.id, recipeId=recipe.id}) end)
		end
	end
	for _, build in data.builds or (if data.build then {data.build} else {}) do
		if build.recipeId == "" then continue end
		add(build.recipeId, build.name, function()
			clearPreview()
			placement, rotation = build, 0
			setPage(nil)
		end)
	end
	local categoryByPrefix: {[string]: number} = { MELEE=2, RANGED=2, AMMO=2, TOOL=3, ARMOR=4, SHOE=4, BAG=4, MED=5, FOOD=5, FAC=6, BOT=7 }
	local visible: {RecipeInfo} = {}
	for _, entry in entries do
		local prefix = entry.outputId:match("^([A-Z]+)") or ""
		if recipeCategory == 1 or (categoryByPrefix[prefix] or 8) == recipeCategory then table.insert(visible, entry) end
	end
	changeRow("RecipeCategory", tr("분류"), tr(categories[recipeCategory]), function()
		recipeCategory = recipeCategory % #categories + 1
		selectedRecipe = nil
		redraw()
	end)
	local selected = visible[1]
	for _, entry in visible do if entry.id == selectedRecipe then selected = entry break end end
	if not selected then row(tr("이 분류에 제공된 레시피가 없습니다"), nil, nil) return end
	local current = selected
	local card = box(list, "RecipeDetail", UDim2.new(1,-8,0,71), UDim2.fromOffset(0,0))
	card.LayoutOrder = #list:GetChildren() - 1
	artIn(card, current.outputId, UDim2.fromOffset(58,58), UDim2.fromOffset(6,6))
	local titleText = label(card, "Name", contentName(current.outputId), UDim2.new(1,-84,1,0), UDim2.fromOffset(76,0))
	titleText.TextXAlignment, titleText.TextWrapped, titleText.Font = Enum.TextXAlignment.Left, true, Enum.Font.GothamBold
	if current.stationTypeId then row(tr("제작대") .. "   " .. contentName(current.stationTypeId), nil, nil) end
	if current.durationSeconds then row(tr("제작 시간") .. "   " .. current.durationSeconds .. tr("초"), nil, nil) end
	if current.ingredients then
		heading("필요 재료")
		for _, cost in current.ingredients do
			local quantities = tr("가방") .. " " .. cost.bag
			if cost.storage ~= nil then quantities ..= " + " .. tr("보관함") .. " " .. cost.storage end
			row(contentName(cost.contentId) .. "    " .. quantities .. " / " .. cost.required, nil, nil)
		end
	else row(tr("재료·시간 상세 연결 대기"), nil, nil) end
	local execute = actions[current.id]
	if current.canStart == false then row(tr(feedbackText[current.reason or ""] or "현재 사용할 수 없습니다"), nil, nil)
	elseif execute then row(tr("선택한 작업 실행"), "RunRecipe", execute)
	else row(tr("적격 제작대에 접근하세요"), nil, nil) end
	for _, entry in visible do
		row((if entry.id == current.id then "● " else "") .. contentName(entry.outputId), "SelectRecipe", function()
			selectedRecipe = entry.id
			list.CanvasPosition = Vector2.zero
			redraw()
		end)
	end
end
local workshopFilter = "All"
local function renderPanel()
	updateMapPosition = nil
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	if page == "Menu" then
		stack.Parent = nil
		menuGrid.CellSize = if gui.AbsoluteSize.X >= 400 then UDim2.new(.5,-7,0,58) else UDim2.new(1,-8,0,52)
		menuGrid.Parent = list
	else
		menuGrid.Parent = nil
		stack.Parent = list
	end
	panel.Visible = page ~= nil
	close.Visible = page ~= "Death"
	back.Visible = page ~= "Death" and page ~= "Menu"
	toolbar.Visible = page == nil
	if not page then
		return
	end
	local data = projection
	local sheetName = ({
		Bag = tr("인벤토리"),
		Loot = tr("파밍 · 줍기"),
		Facilities = tr("제작 · 시설 · 로봇"),
		Death = tr("사망"), Menu = tr("메뉴"), Map = tr("전체 지도"), Records = tr("생존 기록"),
		Milestones = tr("업적"), Shop = tr("상점·스킨"), Settings = tr("설정"), Collect = tr("수거 설정"), Recipes = tr("제작 목록"),
	})[page]
	title.Text = sheetName .. (if preview then tr("  /  모의") else "")
	if page == "Death" then
		local current = ClientState.read()
		local death = if current then current.fullSnapshot.death else nil
		local mock = if preview and data then data.death else nil
		if (death == nil and mock == nil) or (death and world:GetAttribute("Phase") ~= "DEAD_PENDING") then
			row(tr("사망 상태 저장 확인 중"), nil, nil)
			return
		end
		local deathId = if death then death.id else assert(mock).id
		if confirmReset then
			row(tr("현재 월드와 진행 기록이 초기화됩니다"), nil, nil)
			row(tr("확인 · 무료 초기화 실행"), "NewRun", function()
				requests.send("Run.NewGame", { deathId = deathId, confirmed = true })
			end)
			row(tr("취소"), "CancelNewRun", function()
				confirmReset = false
				renderPanel()
			end)
			return
		end
		local rightId = if death then (if death.rights[1] then death.rights[1].id else nil) else assert(mock).rightId
		if death then
			row(string.format(tr("부활 가격 등급  %d"), death.tier), nil, nil)
		end
		if mock or (death and death.mockPurchase) then
			row(tr("LOCAL 모의 결제 · 실제 결제 없음"), nil, nil)
		end
		if rightId then
			row(tr("부활권 사용"), "Revive", function()
				requests.send("Payment.UseRevive", { deathId = deathId, reviveRightId = rightId })
			end)
		elseif mock or (death and death.mockPurchase) then
			row(tr("모의 부활권 요청"), "Revive", function()
				requests.send("Payment.RequestRevive", { deathId = deathId })
			end)
		else
			row(tr("사용 가능한 부활권이 없습니다"), nil, nil)
		end
		row(tr("무료 초기화"), "NewRun", function()
			confirmReset = true
			list.CanvasPosition = Vector2.zero
			renderPanel()
		end)
		return
	end
	if page == "Menu" then
		menuButton("Map", "전체 지도", nil)
		menuButton("Bag", "인벤토리", "BAG-01")
		menuButton("Facilities", "제작 · 시설 · 로봇", "FAC-01")
		menuButton("Collect", "수거 설정", "BOT-01")
		menuButton("Records", "기록·업적", nil)
		menuButton("Shop", "상점·스킨", "THEME-01")
		menuButton("Settings", "설정", nil)
		return
	elseif page == "Settings" then settingsPage(renderPanel) return
	elseif page == "Map" then mapPage(renderPanel) return
	elseif page == "Records" or page == "Milestones" then journalPage(data, page == "Milestones") return
	elseif page == "Shop" then shopPage(data, renderPanel) return
	elseif page == "Collect" then collectionPage(data, renderPanel) return end
	if not data then
		row(tr("세부 상태 연결 대기 중"), nil, nil)
		return
	end

	if page == "Recipes" then recipePage(data, renderPanel) return end
	if page == "Bag" then
		row(string.format(tr("가방 %d / %d"), #data.items, data.bagCapacity), nil, nil)
		heading("장비")
		if #data.equipped == 0 then row(tr("장착 슬롯이 비어 있습니다"), nil, nil) end
		for _, item in data.equipped do
			itemCard(item)
			row(tr("해제 · ") .. tr(item.name), "Unequip", function()
				requests.send("Inventory.Unequip", { equipSlot = item.equipSlot })
			end)
		end
		heading("소지품")
		if #data.items == 0 then row(tr("가방이 비어 있습니다"), nil, nil) end
		for _, item in data.items do
			itemCard(item)
			if item.usable then
				row(tr("사용 준비 · ") .. tr(item.name), "Use", function()
					useItem = item.id
					setPage(nil)
				end)
			end
			if item.robot then
				row(tr("배치 · ") .. tr(item.name), "PlaceRobot", function()
					local root = rootPart()
					if root then
						local at = root.Position + root.CFrame.LookVector * 6
						requests.send("Robot.Place", { robotItemId = item.id, position = { at.X, at.Y, at.Z } })
					end
				end)
			end
			if not preview then
				row(tr("버리기 · ") .. tr(item.name), "DropItem", function()
					requests.send("Inventory.Drop", { itemId = item.id, quantity = 1 })
				end)
				local storage = data.storage
				if storage then
					row(tr("보관 · ") .. tr(item.name), "Store", function()
						requests.send("Inventory.Move", { fromContainerId = "bag", toContainerId = storage.id,
							itemId = item.id, quantity = item.quantity })
					end)
				end
			end
			if item.equipSlot then
				row(tr("장착 · ") .. tr(item.name), "Equip", function()
					requests.send("Inventory.Equip", { itemId = item.id, equipSlot = item.equipSlot })
				end)
			end
			local state = ClientState.read()
			local slot = if state then state.fullSnapshot.selectedSlot else 1
			local assigned = data.quickslots[slot] == item.id
			local caption = string.format(tr("퀵슬롯 %d · %s"), slot, tr(item.name))
			row((if assigned then "✓ " else tr("지정 · ")) .. caption, "Assign", function()
				local current = ClientState.read()
				if current then
					requests.send(
						"Inventory.SetQuickslot",
						{ index = slot, itemId = item.id }
					)
				end
			end)
		end
	elseif page == "Loot" then
		local loot = data.loot
		if not loot then
			row(tr("열린 파밍 대상이 없습니다"), nil, nil)
			return
		end
		row(tr(loot.name), nil, nil)
		if #loot.items == 0 then
			row(tr("남은 물품이 없습니다"), nil, nil)
		end
		for _, item in loot.items do
			row(tr(item.name) .. "  ×" .. item.quantity .. tr("  ·  줍기"), "Take", function()
				requests.send("Loot.Take", { sourceContainerId = loot.id, itemId = item.id, quantity = item.quantity })
			end)
		end
		row(tr("모두 줍기"), "TakeAll", function()
			requests.send("Loot.TakeAll", { sourceContainerId = loot.id })
		end)
	elseif page == "Facilities" then
		local station, robot = data.station, data.robot
		local filters = {"All", "Craft", "Build", "Power", "Robot"}
		local labels = { All="전체", Craft="제작·수리", Build="건설", Power="시설·전력", Robot="로봇" }
		local tabs = box(list, "WorkshopSections", UDim2.new(1,-8,0,47), UDim2.fromOffset(0,0))
		tabs.LayoutOrder, tabs.BackgroundTransparency = #list:GetChildren() - 1, 1
		for i, key in filters do
			local control = button(tabs, key, tr(labels[key]), UDim2.new(.2,-3,1,0), UDim2.fromScale((i-1)*.2,0))
			control.TextSize = 13
			if workshopFilter == key then control.BackgroundColor3, control.TextColor3 = palette.green, palette.ink end
			control.Activated:Connect(function() workshopFilter = key list.CanvasPosition = Vector2.zero renderPanel() end)
		end
		local all = workshopFilter == "All"
		local craft, buildTab, power, robotTab = all or workshopFilter == "Craft", all or workshopFilter == "Build", all or workshopFilter == "Power", all or workshopFilter == "Robot"
		if craft then
			heading("제작·수리")
			row(tr("제작 목록") .. "   ›", "Recipes", function() setPage("Recipes") end)
		end
		for _, recipe in if craft then data.freeCraft or {} else {} do
			row(tr("즉시 제작 · ") .. tr(recipe.name), "FreeCraft", function()
				requests.send("Craft.Instant", { recipeId = recipe.id })
			end)
		end
		if buildTab then heading("건설") end
		for _, build in if buildTab then data.builds or (if data.build then { data.build } else {}) else {} do
			row(tr("배치 미리보기 · ") .. tr(build.name), "Preview", function()
				clearPreview()
				placement, rotation = build, 0
				setPage(nil)
				message(tr("바닥에서 위치 선택 · 회전 후 배치"))
			end)
		end
		if craft and not station then row(tr("근처 제작대 없음"), nil, nil) end
		if craft and station then
			row(tr(station.name), nil, nil)
			if preview then
				row(tr("조명 전환"), "Light", function()
					requests.send("Facility.SetLight", { facilityId = station.id, enabled = not station.light })
				end)
			end
			local jobId = station.jobId
			if jobId then
				local progress = data.jobProgress
				if progress and progress.stationId == station.id and progress.jobId == jobId then
					local state = if progress.status == "WAIT_POWER" then "전력 부족" elseif progress.status == "READY" then "제작 완료" else "제작 중"
					row(tr(state) .. "    " .. math.ceil(progress.remainingSeconds) .. tr("초"), nil, nil)
				end
				if station.ready ~= false then
					row(tr("제작품 받기"), "Claim", function()
						requests.send("Craft.Claim", { stationId = station.id, jobId = jobId })
					end)
				else
					row(tr("제작·수리 취소"), "CancelCraft", function()
						requests.send("Craft.Cancel", { stationId = station.id, jobId = jobId })
					end)
				end
			else
				for _, recipe in station.recipes or { { id = station.recipeId, name = station.recipeName } } do
					row(tr("제작 · ") .. tr(recipe.name), "Craft", function()
						requests.send("Craft.Start", { stationId = station.id, recipeId = recipe.id })
					end)
				end
				for _, item in station.repairItems or {} do
					row(tr("수리 · ") .. tr(item.name), "Repair", function()
						requests.send("Craft.StartRepair", { stationId = station.id, itemId = item.id })
					end)
				end
			end
		end
		local storage = data.storage
		if power then heading("시설·전력") end
		if power and storage then
			for _, item in storage.items do
				row(tr("보관함에서 꺼내기 · ") .. tr(item.name) .. " ×" .. item.quantity, "Withdraw", function()
					requests.send("Inventory.Move", { fromContainerId = storage.id, toContainerId = "bag",
						itemId = item.id, quantity = item.quantity })
				end)
			end
		end
		local facility = data.facility
		if power and not facility then row(tr("근처 시설 없음"), nil, nil) end
		if power and facility then
			row(string.format(tr("시설 HP %g%s%s"), facility.hp, if facility.battery then " · E " .. facility.battery else "",
				if facility.powered == nil then "" elseif facility.powered then tr(" · 전력 공급") else tr(" · 전력 부족")), nil, nil)
			if facility.lightOn ~= nil then
				row(if facility.lightOn then tr("조명 끄기") else tr("조명 켜기"), "Light", function()
					requests.send("Facility.SetLight", { facilityId = facility.id, enabled = not facility.lightOn })
				end)
			end
			for _, id in facility.production or {} do
				row(tr("생산 품목 · ") .. contentName(id), "Production", function()
					requests.send("Facility.SetProduction", { facilityId = facility.id, resourceContentId = id })
				end)
			end
			if facility.fuel ~= nil then
				row(tr("연료") .. "   " .. facility.fuel, nil, nil)
				row(tr("연료 1개 넣기"), "DepositFuel", function()
					requests.send("Facility.TransferFuel", { facilityId = facility.id, direction = "DEPOSIT", quantity = 1 })
				end)
			end
		end
		if robotTab then
			heading("로봇")
			row(tr("수거 설정") .. "   ›", "Collect", function() setPage("Collect") end)
			if not robot then row(tr("근처 로봇 없음"), nil, nil) end
		end
		if robotTab and robot then
			row(string.format("%s · %s / %s   HP %g  E %g", tr(robot.name), tr(robot.status), tr(robot.mode), robot.hp, robot.energy), nil, nil)
			if robot.resourceId then row(tr("작업 품목") .. " · " .. contentName(robot.resourceId), nil, nil) end
			if robot.targetId then row(tr("작업 대상") .. " · " .. contentName(robot.targetId), nil, nil) end
			if robot.storageId and data.collectOptions then
				for _, destination in data.collectOptions.storages do
					if destination.id == robot.storageId then row(tr("지정 보관함") .. " · " .. tr(destination.name), nil, nil) end
				end
			end
			if robot.cargo then
				local manifest = {}
				for _, carriedItem in robot.cargo do
					table.insert(manifest, tr(carriedItem.name) .. " ×" .. carriedItem.quantity)
				end
				row(tr("운반물") .. " · " .. (if #manifest > 0 then table.concat(manifest, ", ") else "—"), nil, nil)
			end
			if (robot.definitionId == "BOT-01" or robot.definitionId == "BOT-02" or robot.definitionId == "BOT-05") and storage then
				for index, name in { tr("목재"), tr("돌"), tr("고철"), tr("철광석") } do
					row(tr("채집·입고 · ") .. name, "RobotConfigure", function()
						requests.send("Robot.Configure", { robotId = robot.id, mode = "HARVEST",
							resourceId = "MAT-0" .. index, storageId = storage.id })
					end)
				end
			end
			if robot.definitionId == "BOT-02" or robot.definitionId == "BOT-05" then
				for _, region in {"A","B"} do
					row(region .. tr(" 구역 개척"),"RobotConfigure",function()
						requests.send("Robot.Configure",{robotId=robot.id,mode="EXPLORE",targetId=region})
					end)
				end
			elseif robot.definitionId == "BOT-03" or robot.definitionId == "BOT-04" or robot.definitionId == "BOT-06" then
				local mode = if robot.mode == "FOLLOW" then "DEFEND" else "FOLLOW"
				row(if mode == "FOLLOW" then tr("동행") else tr("방어"), "RobotConfigure", function()
					requests.send("Robot.Configure", { robotId = robot.id, mode = mode })
				end)
			elseif preview then
				row(tr("작업 설정 전환"), "RobotConfigure", function()
					requests.send("Robot.Configure", { robotId = robot.id, mode = "HARVEST_CARRY" })
				end)
			end
			local running = robot.enabled == true
			row(if running then tr("로봇 정지") else tr("로봇 시작"), "RobotToggle", function()
				requests.send(if running then "Robot.Stop" else "Robot.Start", { robotId = robot.id })
			end)
			if not preview then
				row(tr("로봇 회수"), "RobotRecall", function() requests.send("Robot.BeginRecall",{robotId=robot.id}) end)
				row(tr("충전 요청"), "RobotCharge", function()
					requests.send("Robot.RequestCharge", { robotId = robot.id })
				end)
				row(tr("운반물 받기"), "RobotCargo", function()
					requests.send("Robot.TakeCargo", { robotId = robot.id })
				end)
			end
		end

	end
end

setPage = function(nextPage)
	stopHold()
	page, confirmReset = nextPage, false
	list.CanvasPosition = Vector2.zero
	renderPanel()
end
openMenu.Activated:Connect(function()
	if page ~= "Death" then setPage("Menu") end
end)
back.Activated:Connect(function()
	if page == "Milestones" then setPage("Records")
	elseif page == "Collect" or page == "Recipes" then setPage("Facilities")
	elseif page ~= "Death" then setPage("Menu") end
end)
openBag.Activated:Connect(function()
	if page ~= "Death" then
		setPage(if page == "Bag" then nil else "Bag")
	end
end)
openFacilities.Activated:Connect(function()
	if page ~= "Death" then
		setPage(if page == "Facilities" then nil else "Facilities")
	end
end)
close.Activated:Connect(function()
	if page ~= "Death" then
		setPage(nil)
	end
end)

local rotate = button(gui, "Rotate", tr("회전"), UDim2.fromOffset(86, 46), UDim2.new(1, -14, 1, -171))
local cancel = button(gui, "CancelBuild", tr("취소"), UDim2.fromOffset(86, 46), UDim2.new(1, -14, 1, -222))
rotate.AnchorPoint, cancel.AnchorPoint = Vector2.new(1, 1), Vector2.new(1, 1)
rotate.Visible, cancel.Visible = false, false
local function rotatePreview()
	rotation = (rotation + 90) % 360
end
rotate.Activated:Connect(rotatePreview)
cancel.Activated:Connect(clearPreview)
playerGui:GetAttributeChangedSignal("Content05Language"):Connect(function()
	openBag.Text, openFacilities.Text, openMenu.Text = tr("가방"), tr("제작·로봇"), tr("메뉴")
	back.Text, close.Text, action.Text = tr("뒤로"), tr("닫기"), tr("공격")
	rotate.Text, cancel.Text = tr("회전"), tr("취소")
	local badge = gui:FindFirstChild("FixtureIndicator")
	if badge and badge:IsA("TextLabel") then badge.Text = tr("세부 기능 · 모의") end
	showHud()
	renderPanel()
end)

type Interaction = { kind: "LOOT" | "HARVEST" | "EXPLORE" | "DROP" | "REPAIR", id: string }
type Anchor = Model | BasePart
local indexedMap: Model? = nil
local indexedEntities: Instance? = nil
local movingAnchors: {[BasePart]: RBXScriptConnection} = {}
local mapListeners: {RBXScriptConnection} = {}
local bins: {[string]: {[Anchor]: boolean}} = {}
local binOf: {[Anchor]: string} = {}
local function binKey(x: number, z: number): string
	return tostring(x) .. ":" .. tostring(z)
end
local function indexMap(map: Model?, entities: Instance?)
	for _, connection in mapListeners do connection:Disconnect() end
	table.clear(mapListeners)
	for _, connection in movingAnchors do connection:Disconnect() end
	table.clear(movingAnchors)
	table.clear(bins)
	table.clear(binOf)
	indexedMap, indexedEntities = map, entities
	if not map then return end
	local function forget(part: Anchor)
		local key = binOf[part]
		if key then
			bins[key][part] = nil
			if not next(bins[key]) then bins[key] = nil end
			binOf[part] = nil
		end
	end
	local function record(part: Anchor)
		local at = part:GetPivot().Position
		local cell = binKey(math.floor(at.X / 32), math.floor(at.Z / 32))
		if binOf[part] == cell then return end
		forget(part)
		local bucket = bins[cell] or {}
		bins[cell], bucket[part], binOf[part] = bucket, true, cell
	end
	local function add(part: Instance)
		if not (part:IsA("BasePart") or part:IsA("Model")) then return end
		if part:GetAttribute("LootSiteId") or part:GetAttribute("NodeId") or part:GetAttribute("BarrierId")
			or (part.Parent and part.Parent.Name == "Gates" and (part.Name == "A" or part.Name == "B")) then record(part) end
	end
	for _, part in map:GetDescendants() do add(part) end
	table.insert(mapListeners, map.DescendantAdded:Connect(add))
	table.insert(mapListeners, map.DescendantRemoving:Connect(function(part)
		if part:IsA("BasePart") or part:IsA("Model") then forget(part) end
	end))
	if entities then
		-- WorldView parents each proxy using its stable kind before installing the facility/drop ID.
		local function addEntity(part: Instance)
			if not part:IsA("BasePart") or not (part.Name == "Drop" or part.Name:match("^BOT%-%d+$") or part.Name:match("^FAC%-%d+$") or part:GetAttribute("DropId") or part:GetAttribute("FacilityId")) then return end
			record(part)
			movingAnchors[part] = part:GetPropertyChangedSignal("Position"):Connect(function() record(part) end)
		end
		for _, part in entities:GetChildren() do addEntity(part) end
		table.insert(mapListeners, entities.ChildAdded:Connect(addEntity))
		table.insert(mapListeners, entities.ChildRemoved:Connect(function(part)
			if not part:IsA("BasePart") then return end
			forget(part)
			if movingAnchors[part] then movingAnchors[part]:Disconnect() movingAnchors[part] = nil end
		end))
	end
end

local function nearby(root: BasePart): Interaction?
	local map = selectedMap()
	local entities = world:FindFirstChild("Entities")
	if map ~= indexedMap or entities ~= indexedEntities then indexMap(map, entities) end
	if not map then return nil end
	local best: Interaction? = nil
	local distance = 8
	local origin = root.Position
	local function consider(part: Anchor)
		local loot = part:GetAttribute("LootSiteId")
		local node = part:GetAttribute("NodeId")
		local barrier = part:GetAttribute("BarrierId") or (if part.Parent and part.Parent.Name == "Gates" then part.Name else nil)
		local region = part:GetAttribute("RegionId") or "A"
		if barrier and (world:GetAttribute("Region" .. region) == "OPEN" or map:GetAttribute("Region" .. region .. "Open") == true) then return end
		local drop, facility = part:GetAttribute("DropId"), part:GetAttribute("FacilityId")
		local robotId = if part.Name:match("^BOT%-") then part:GetAttribute("EntityId") else nil
		local id = loot or node or barrier or drop or facility or robotId
		if type(id) ~= "string" then return end
		local offset = part:GetPivot().Position - origin
		local planar = Vector2.new(offset.X, offset.Z).Magnitude
		if planar >= math.min(distance, if facility or barrier then 4.5 else 8) or (not barrier and math.abs(offset.Y) >= 5) then return end
		distance = planar
		local nodeLoot = node and projection and projection.loot and projection.loot.siteId == node
		best = { kind = if loot then "LOOT" elseif nodeLoot or drop then "DROP" elseif node then "HARVEST"
			elseif facility or robotId then "REPAIR" else "EXPLORE", id = id }
	end
	local cx, cz = math.floor(origin.X / 32), math.floor(origin.Z / 32)
	for x = cx-1, cx+1 do
		for z = cz-1, cz+1 do
			local near = bins[binKey(x,z)]
			if near then for part in near do consider(part) end end
		end
	end
	return best
end

local function canAct(): boolean
	local current = ClientState.read()
	return current ~= nil
		and current.fullSnapshot.runStatus == "ACTIVE"
		and world:GetAttribute("Phase") == "ACTIVE"
		and page == nil
end
local function pickGround(position: Vector2)
	if not placement or page or placementPending then return end
	local camera, root = Workspace.CurrentCamera, rootPart()
	if not camera or not root then return end
	local ray = camera:ViewportPointToRay(position.X, position.Y)
	if ray.Direction.Y >= -.001 then return end
	local t = (root.Position.Y - 3 - ray.Origin.Y) / ray.Direction.Y
	if t > 0 then placementPoint = ray.Origin + ray.Direction * t end
end

Input.TouchTapInWorld:Connect(function(position, processed)
	if not processed then pickGround(position) end
end)
Input.InputChanged:Connect(function(input, processed)
	if not processed and input.UserInputType == Enum.UserInputType.MouseMovement and placement then
		local xy = Input:GetMouseLocation()
		if #playerGui:GetGuiObjectsAtPosition(xy.X, xy.Y) == 0 then pickGround(xy) end
	end
end)

local function buildVisual(build: Projection.Build)
	local catalogRoot = script.Parent:FindFirstChild("art")
	local catalog = if catalogRoot then catalogRoot:FindFirstChild("Catalog") else nil
	local definition = ItemNames[build.name]
	local original = if catalog and definition then catalog:FindFirstChild(definition.id) else nil
	if not original or not original:IsA("Model") then return end
	local model = original:Clone()
	model.Name = "ClientBuildModel"
	local _, size = model:GetBoundingBox()
	model:ScaleTo(math.min(build.width / math.max(.01,size.X), build.depth / math.max(.01,size.Z)))
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery = true, false, false, false
			part.CastShadow, part.Transparency, part.Material = false, .65, Enum.Material.SmoothPlastic
			table.insert(ghostParts, part)
		end
	end
	local cf, extent = model:GetBoundingBox()
	model.WorldPivot = CFrame.new(cf.Position - Vector3.yAxis * extent.Y * .5)
	model.Parent, buildModel = Workspace, model
end
local function candidateBlocked(at: Vector3, size: Vector3, root: BasePart): boolean
	if Vector2.new(at.X-root.Position.X, at.Z-root.Position.Z).Magnitude > 16 then return true end
	local map = selectedMap()
	if not map then return true end
	local include: {Instance} = {map}
	local entities = world:FindFirstChild("Entities")
	if entities then table.insert(include, entities) end
	local params = OverlapParams.new()
	params.FilterType, params.FilterDescendantsInstances = Enum.RaycastFilterType.Include, include
	params.RespectCanCollide, params.MaxParts = true, 1
	return #Workspace:GetPartBoundsInBox(CFrame.new(at + Vector3.new(0,2.1,0)), size, params) > 0
end
local nextInteraction: Interaction? = nil
local function press(input: InputObject, contextual: boolean)
	if heldInput or not canAct() then
		return
	end
	heldInput = input
	if placement then
		if ghost and not placementBlocked and not placementPending then
			placementPending = true
			local generation = placementGeneration
			local itemId = placement.itemId
			local payload: ClientCommands.Payload = { gridX = gridX, gridZ = gridZ, rotation = rotation }
			if itemId then payload.itemId = itemId else payload.recipeId = placement.recipeId end
			local attempt = string.format("%d,%d,%d",gridX,gridZ,rotation)
			requests.send(if itemId then "Build.PlaceItem" else "Build.PlaceDirect", payload, function(reply)
				if generation ~= placementGeneration then return end
				placementPending = false
				if reply and reply.ok then
					clearPreview()
				elseif reply then
					rejectedPlacement = attempt
				end
			end, nil, nil, true)
		end
		return
	end
	if useItem and (contextual or preview) then
		hold.begin("USE", nil, useItem)
		useItem = nil
		return
	end
	local context = if contextual or preview then nextInteraction else nil
	if context and context.kind == "DROP" then
		setPage("Loot")
		return
	end
	if context and context.kind == "LOOT" then
		requests.send("Loot.Open", { lootSiteId = context.id }, function(reply)
			if reply and reply.ok and page == nil then
				setPage("Loot")
			end
		end)
		return
	end
	if context then
		hold.begin(if context.kind == "HARVEST" then "HARVEST" elseif context.kind == "REPAIR" then "REPAIR" else "EXPLORE", context.id)
	else
		hold.begin("ATTACK")
	end
end
action.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		press(input, preview ~= nil)
	end
end)
interact.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		press(input, true)
	end
end)
local keys = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5,
}
Input.InputBegan:Connect(function(input, consumed)
	if consumed or Input:GetFocusedTextBox() then
		return
	end
	local key = input.KeyCode
	local slot = keys[key]
	if slot and not page then
		selectSlot(slot)
	elseif key == Enum.KeyCode.M and page ~= "Death" then
		setPage(if page == "Menu" then nil else "Menu")
	elseif (key == Enum.KeyCode.I or key == Enum.KeyCode.Tab) and page ~= "Death" then
		setPage(if page == "Bag" then nil else "Bag")
	elseif key == Enum.KeyCode.F and page ~= "Death" then
		setPage(if page == "Facilities" then nil else "Facilities")
	elseif placement and input.UserInputType == Enum.UserInputType.MouseButton2 then
		clearPreview()
	elseif key == Enum.KeyCode.Escape and page ~= "Death" then
		setPage(nil)
		clearPreview()
	elseif key == Enum.KeyCode.R and not page then
		if placement then
			rotatePreview()
		else
			reloadWeapon()
		end
	elseif key == Enum.KeyCode.E then
		press(input, true)
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		press(input, false)
	end
end)
Input.InputEnded:Connect(function(input)
	if input == heldInput then
		stopHold()
	end
end)
Input.WindowFocusReleased:Connect(stopHold)
player.CharacterRemoving:Connect(function()
	stopHold()
	clearPreview()
end)

local function updatePanelAuthority()
	local current = ClientState.read()
	local dead = (current and current.fullSnapshot.runStatus == "DEAD_PENDING")
		or (projection and projection.death ~= nil)
	if dead then
		clearPreview()
		if page ~= "Death" then
			setPage("Death")
		end
	elseif page == "Death" then
		setPage(nil)
	end
end
sync.OnClientEvent:Connect(function(packet: Protocol.SyncMessage)
	local previous = ClientState.read()
	local changed, gap = ClientState.receiveWithGap(packet)
	if gap then
		snapshotNeeded = true
	end
	if changed then
		local current = assert(ClientState.read())
		if packet.kind ~= "DELTA" then
			snapshotNeeded = false
		end
		if not previous or current.sessionNonce ~= previous.sessionNonce or current.runId ~= previous.runId then
			projection = nil
			collectRobot = nil
			table.clear(collectSelection)
			useItem = nil
			heldInput = nil
			requests.reset()
			hold.reset()
			clearPreview()
			setPage(nil)
			if preview then
				preview:FireServer("view", current.sessionNonce, current.runId)
			end
		end
		updatePanelAuthority()
		showHud()
		if page == "Death" then renderPanel() end
	end
end)
result.OnClientEvent:Connect(requests.receive)
if gameplayView then
	gameplayView.OnClientEvent:Connect(function(payload: View)
		if not Projection.accepts(ClientState.read(), projection, payload) then return end
		local prior = projection
		projection = payload
		if placement and rejectedPlacement and prior and not Value.equal((prior.items :: unknown) :: Value.Data, (payload.items :: unknown) :: Value.Data) then rejectedPlacement = nil end
		showHud()
		-- Keep controls under the pointer when an unchanged read model is refreshed.
		local function dataWithoutCursor(data: Projection.View): Value.Data
			local comparable = table.clone(data)
			comparable.viewRevision = 0
			if page ~= "Records" and page ~= "Milestones" then
				(comparable :: View).journal = nil
			end
			if page ~= "Facilities" then (comparable :: View).jobProgress = nil end
			return (comparable :: unknown) :: Value.Data
		end
		if page and page ~= "Map" and page ~= "Menu" and page ~= "Settings" and (not prior or not Value.equal(dataWithoutCursor(prior), dataWithoutCursor(payload))) then
			renderPanel()
		end
	end)
end
if preview then
	preview.OnClientEvent:Connect(function(kind, payload)
		if kind == "result" then
			requests.receive(payload)
		elseif kind == "view" and Projection.accepts(ClientState.read(), projection, payload) then
			projection = payload
			updatePanelAuthority()
			showHud()
			renderPanel()
		end
	end)
end
for _, attribute in { "RegionA", "RegionB", "RegionC", "RegionD" } do
	world:GetAttributeChangedSignal(attribute):Connect(function() if page == "Map" then renderPanel() end end)
end
Workspace:GetAttributeChangedSignal("ActiveMapName"):Connect(function()
	if page == "Map" then renderPanel() end
end)
for _, attribute in { "Day", "Period", "Phase", "ActiveSeconds" } do
	world:GetAttributeChangedSignal(attribute):Connect(function()
		showHud()
		if (attribute == "Phase" and page == "Death") or (attribute == "Day" and page == "Records") then renderPanel() end
	end)
end
showHud()

local nextScan = 0
RunService.Heartbeat:Connect(function()
	requests.tick()
	if canAct() then
		hold.tick()
	elseif heldInput then
		stopHold()
	end
	local now = os.clock()
	if now < nextScan then
		return
	end
	nextScan = now + 0.1
	if updateMapPosition then updateMapPosition() end
	local root = rootPart()
	nextInteraction = if root and canAct() then nearby(root) else nil
	local build = placement
	rotate.Visible, cancel.Visible = build ~= nil, build ~= nil
	local contextual = if build
		then tr("배치")
		elseif useItem then tr("길게 눌러 사용")
		elseif not nextInteraction then tr("공격")
		elseif nextInteraction.kind == "LOOT" then tr("파밍 열기")
		elseif nextInteraction.kind == "DROP" then tr("줍기")
		elseif nextInteraction.kind == "HARVEST" then tr("채집")
		elseif nextInteraction.kind == "REPAIR" then tr("시설 수리")
		else tr("개척")
	if preview then
		action.Visible = page == nil
		action.Text = contextual
	else
		action.Visible = page == nil and build == nil
		interact.Visible = page == nil and (build ~= nil or useItem ~= nil or nextInteraction ~= nil)
		interact.Position = UDim2.new(1, -14, 1, if build then -110 else -170)
		interact.Text = contextual
	end
	if build and root then
		if not ghost then
			ghost = Instance.new("Part")
			ghost.Name, ghost.Anchored = "ClientBuildPreview", true
			ghost.CanCollide, ghost.CanTouch, ghost.CanQuery = false, false, false
			ghost.Transparency, ghost.Color, ghost.Material = 0.55, palette.green, Enum.Material.Neon
			ghost.Size = Vector3.new(build.width, .12, build.depth)
			ghost.Parent = Workspace
			buildVisual(build)
		end
		local point = placementPoint or root.Position + root.CFrame.LookVector * 8
		local quarter = rotation == 90 or rotation == 270
		local width, depth = if quarter then build.depth else build.width, if quarter then build.width else build.depth
		gridX = math.round((point.X - width / 2) / build.gridStuds)
		gridZ = math.round((point.Z - depth / 2) / build.gridStuds)
		local at = Vector3.new(gridX * build.gridStuds + width / 2, 0, gridZ * build.gridStuds + depth / 2)
		local attempt = string.format("%d,%d,%d",gridX,gridZ,rotation)
		if rejectedPlacement ~= attempt then rejectedPlacement = nil end
		placementBlocked = rejectedPlacement ~= nil or candidateBlocked(at, Vector3.new(width-.02,4,depth-.02), root)
		local tint = if placementBlocked then palette.red else palette.green
		ghost.Color = tint
		ghost.CFrame = CFrame.new(at + Vector3.new(0,.15,0)) * CFrame.Angles(0, math.rad(rotation), 0)
		if buildModel then
			buildModel:PivotTo(ghost.CFrame)
			for _, part in ghostParts do if part.Color ~= tint then part.Color = tint end end
		end
	end
end)

-- Subscribe before asking. Pulse only while the initial handshake or a delta gap needs recovery.
while script:IsDescendantOf(game) do
	if snapshotNeeded then
		sync:FireServer()
	end
	task.wait(1)
end
