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

if not RunService:IsStudio() or game.GameId ~= 0 or game.PlaceId ~= 0 then
	return
end
local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("CoreRemotes")
local sync = remotes:WaitForChild("StateSync") :: RemoteEvent
local command = remotes:WaitForChild("Command") :: RemoteEvent
local result = remotes:WaitForChild("CommandResult") :: RemoteEvent
local fixtures = ReplicatedStorage:FindFirstChild("Proto08Fixture")
local preview = if fixtures then fixtures:WaitForChild("Exchange") :: RemoteEvent else nil
local world = Workspace:WaitForChild("WorldView")
local projection: Projection.View? = nil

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
	node.Parent = parent
	round(node, 7)
	return node
end

local gui = Instance.new("ScreenGui")
gui.Name = "SurvivalHUD"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.Parent = player:WaitForChild("PlayerGui")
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
local hp = label(status, "HP", "체력  —", UDim2.new(1, -20, 0, 29), UDim2.fromOffset(10, 3))
local hunger = label(status, "Hunger", "포만감  —", UDim2.new(1, -20, 0, 29), UDim2.fromOffset(10, 32))
hp.TextColor3, hunger.TextColor3 = palette.green, palette.amber
hp.TextXAlignment, hunger.TextXAlignment = Enum.TextXAlignment.Left, Enum.TextXAlignment.Left
local reload = button(gui, "Reload", "", UDim2.fromOffset(103, 44), UDim2.new(1, -12, 0, 82))
reload.AnchorPoint, reload.Visible = Vector2.new(1, 0), false
local clock = box(gui, "Clock", UDim2.fromOffset(129, 67), UDim2.new(1, -12, 0, 8))
clock.AnchorPoint = Vector2.new(1, 0)
local day = label(clock, "Day", "연결 대기", UDim2.fromScale(1, 0.53), UDim2.fromOffset(0, 3))
local phase = label(clock, "Phase", "—", UDim2.fromScale(1, 0.40), UDim2.fromScale(0, 0.53))
phase.TextColor3, phase.TextSize = palette.muted, 12

local bar = box(gui, "Quickslots", UDim2.fromOffset(252, 56), UDim2.new(0.5, 0, 1, -12))
bar.AnchorPoint = Vector2.new(0.5, 1)
local slots: { TextButton } = {}
local action = button(gui, "Action", "공격", UDim2.fromOffset(103, 54), UDim2.new(1, -14, 1, -110))
action.AnchorPoint = Vector2.new(1, 1)
action.BackgroundColor3 = palette.amber
action.TextColor3 = palette.ink
local notice = label(gui, "Notice", "", UDim2.new(0.8, 0, 0, 34), UDim2.new(0.5, 0, 1, -71))
notice.AnchorPoint = Vector2.new(0.5, 1)
notice.TextWrapped, notice.BackgroundColor3 = true, palette.ink
notice.TextColor3 = palette.paper
local toolbar = box(gui, "Tools", UDim2.fromOffset(170, 46), UDim2.fromOffset(12, 82))
local openBag = button(toolbar, "Bag", "가방", UDim2.fromOffset(77, 40), UDim2.fromOffset(3, 3))
local openFacilities =
	button(toolbar, "Facilities", "제작·로봇", UDim2.fromOffset(83, 40), UDim2.fromOffset(84, 3))

if preview then
	local badge =
		label(gui, "FixtureIndicator", "세부 기능 · 모의", UDim2.fromOffset(126, 26), UDim2.fromOffset(12, 133))
	badge.BackgroundColor3, badge.BackgroundTransparency = palette.ink, 0.12
	badge.TextColor3, badge.TextSize = palette.amber, 12
	round(badge, 6)
end

local panel = box(gui, "Panel", UDim2.new(1, -24, 1, -164), UDim2.fromScale(0.5, 0.50))
panel.AnchorPoint, panel.Visible, panel.Active = Vector2.new(0.5, 0.5), false, true
panel.BackgroundColor3 = palette.panel
local bounds = Instance.new("UISizeConstraint")
bounds.MaxSize = Vector2.new(472, 452)
bounds.Parent = panel
local title = label(panel, "Title", "", UDim2.new(1, -78, 0, 44), UDim2.fromOffset(14, 0))
title.TextXAlignment, title.TextSize = Enum.TextXAlignment.Left, 19
local close = button(panel, "Close", "닫기", UDim2.fromOffset(55, 40), UDim2.new(1, -60, 0, 3))
local list = Instance.new("ScrollingFrame")
list.Name = "Rows"
list.BackgroundTransparency = 1
list.Position = UDim2.fromOffset(12, 49)
list.Size = UDim2.new(1, -24, 1, -57)
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.CanvasSize = UDim2.fromOffset(0, 0)
list.ScrollBarThickness = 4
list.Parent = panel
local stack = Instance.new("UIListLayout")
stack.Padding = UDim.new(0, 6)
stack.SortOrder = Enum.SortOrder.LayoutOrder
stack.Parent = list

local feedbackText: { [string]: string } = {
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
	message(feedbackText[code] or ("요청 실패 · " .. code))
end, os.clock)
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

type Sheet = "Bag" | "Loot" | "Facilities" | "Death"
local page: Sheet? = nil
local confirmReset = false
local placement: Projection.Build? = nil
local ghost: Part? = nil
local rotation = 0
local gridX, gridZ = 0, 0

local function stopHold()
	heldInput = nil
	hold.release()
end
local function clearPreview()
	placement = nil
	if ghost then
		ghost:Destroy()
		ghost = nil
	end
end
local function selectSlot(index: number)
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
local function showHud()
	local current = ClientState.read()
	local full = if current then current.fullSnapshot else nil
	hp.Text = if full then "체력  " .. tostring(full.hp) else "체력  —"
	hunger.Text = if full then "포만감  " .. tostring(full.hunger) else "포만감  —"
	local currentDay, period = world:GetAttribute("Day"), world:GetAttribute("Period")
	local activeSeconds, statusPhase = world:GetAttribute("ActiveSeconds"), world:GetAttribute("Phase")
	day.Text = if currentDay and period
		then string.format("%s %s", tostring(period), tostring(currentDay))
		else "연결 대기"
	phase.Text = if statusPhase == "ACTIVE" and type(activeSeconds) == "number"
		then string.format("%02d:%02d", math.floor(activeSeconds / 60), activeSeconds % 60)
		else phaseLabels[tostring(statusPhase)] or "대기 중"
	local weapon = if projection then projection.weapon else nil
	reload.Visible = weapon ~= nil
	if weapon then
		reload.Text = string.format("재장전 %d/%d", weapon.loaded, weapon.capacity)
	end
	local itemNames: { [string]: string } = {}
	if projection then
		for _, item in projection.items do
			itemNames[item.id] = item.name
		end
		for _, item in projection.equipped do
			itemNames[item.id] = item.name
		end
	end
	for index, cell in slots do
		local selected = full ~= nil and full.selectedSlot == index
		cell.BackgroundColor3 = if selected then palette.green else palette.control
		cell.TextColor3 = if selected then palette.ink else palette.paper
		local ref = if projection then projection.quickslots[index] else nil
		cell.Text = tostring(index) .. "\n" .. (if ref then itemNames[ref] or "—" else "—")
	end
end

local function row(text: string, key: string?, callback: (() -> ())?)
	local order = #list:GetChildren()
	if key and callback then
		local control = button(list, key, text, UDim2.new(1, -8, 0, 42), UDim2.fromOffset(0, 0))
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
local function renderPanel()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	panel.Visible = page ~= nil
	close.Visible = page ~= "Death"
	if not page then
		return
	end
	local data = projection
	local sheetName = ({
		Bag = "인벤토리",
		Loot = "파밍 · 줍기",
		Facilities = "제작 · 시설 · 로봇",
		Death = "사망",
	})[page]
	title.Text = sheetName .. (if preview then "  /  모의" else "")
	if page == "Death" then
		local current = ClientState.read()
		local death = if current then current.fullSnapshot.death else nil
		local mock = if preview and data then data.death else nil
		if (death == nil and mock == nil) or (death and world:GetAttribute("Phase") ~= "DEAD_PENDING") then
			row("사망 상태 저장 확인 중", nil, nil)
			return
		end
		local deathId = if death then death.id else assert(mock).id
		if confirmReset then
			row("현재 월드와 진행 기록이 초기화됩니다", nil, nil)
			row("확인 · 무료 초기화 실행", "NewRun", function()
				requests.send("Run.NewGame", { deathId = deathId, confirmed = true })
			end)
			row("취소", "CancelNewRun", function()
				confirmReset = false
				renderPanel()
			end)
			return
		end
		local rightId = if death then (if death.rights[1] then death.rights[1].id else nil) else assert(mock).rightId
		if death then
			row(string.format("부활 가격 등급  %d", death.tier), nil, nil)
		end
		if mock or (death and death.mockPurchase) then
			row("LOCAL 모의 결제 · 실제 결제 없음", nil, nil)
		end
		if rightId then
			row("부활권 사용", "Revive", function()
				requests.send("Payment.UseRevive", { deathId = deathId, reviveRightId = rightId })
			end)
		elseif mock or (death and death.mockPurchase) then
			row("모의 부활권 요청", "Revive", function()
				requests.send("Payment.RequestRevive", { deathId = deathId })
			end)
		else
			row("사용 가능한 부활권이 없습니다", nil, nil)
		end
		row("무료 초기화", "NewRun", function()
			confirmReset = true
			list.CanvasPosition = Vector2.zero
			renderPanel()
		end)
		return
	end
	if not data then
		row("세부 상태 연결 대기 중", nil, nil)
		return
	end

	if page == "Bag" then
		row(string.format("가방 %d / %d", #data.items, data.bagCapacity), nil, nil)
		for _, item in data.equipped do
			row("해제 · " .. item.name, "Unequip", function()
				requests.send("Inventory.Unequip", { equipSlot = item.equipSlot })
			end)
		end
		for _, item in data.items do
			row(item.name .. "  ×" .. item.quantity, nil, nil)
			if item.equipSlot then
				row("장착 · " .. item.name, "Equip", function()
					requests.send("Inventory.Equip", { itemId = item.id, equipSlot = item.equipSlot })
				end)
			end
			row("선택 퀵슬롯에 지정", "Assign", function()
				local current = ClientState.read()
				if current then
					requests.send(
						"Inventory.SetQuickslot",
						{ index = current.fullSnapshot.selectedSlot, itemId = item.id }
					)
				end
			end)
		end
	elseif page == "Loot" then
		local loot = data.loot
		if not loot then
			row("열린 파밍 대상이 없습니다", nil, nil)
			return
		end
		row(loot.name, nil, nil)
		if #loot.items == 0 then
			row("남은 물품이 없습니다", nil, nil)
		end
		for _, item in loot.items do
			row(item.name .. "  ×" .. item.quantity .. "  ·  줍기", "Take", function()
				requests.send("Loot.Take", { sourceContainerId = loot.id, itemId = item.id, quantity = item.quantity })
			end)
		end
		row("모두 줍기", "TakeAll", function()
			requests.send("Loot.TakeAll", { sourceContainerId = loot.id })
		end)
	elseif page == "Facilities" then
		local station, build, robot = data.station, data.build, data.robot
		if station then
			row(station.name .. (if station.light then " · 조명 켜짐" else " · 조명 꺼짐"), nil, nil)
			row("조명 전환", "Light", function()
				requests.send("Facility.SetLight", { facilityId = station.id, enabled = not station.light })
			end)
			row(if station.jobId then "제작품 받기" else "제작 · " .. station.recipeName, "Craft", function()
				if station.jobId then
					requests.send("Craft.Claim", { stationId = station.id, jobId = station.jobId })
				else
					requests.send("Craft.Start", { stationId = station.id, recipeId = station.recipeId })
				end
			end)
		end
		if build then
			row("배치 미리보기 · " .. build.name, "Preview", function()
				clearPreview()
				placement, rotation = build, 0
				setPage(nil)
				message("아바타 앞 격자 · 회전 후 배치")
			end)
		end
		if robot then
			row(
				string.format(
					"%s · %s / %s   HP %g  E %g",
					robot.name,
					robot.status,
					robot.mode,
					robot.hp,
					robot.energy
				),
				nil,
				nil
			)
			row("작업 설정 전환", "RobotConfigure", function()
				requests.send(
					"Robot.Configure",
					{ robotId = robot.id, mode = if robot.mode == "IDLE" then "HARVEST_CARRY" else "IDLE" }
				)
			end)
			row(if robot.status == "정지" then "로봇 시작" else "로봇 정지", "RobotToggle", function()
				requests.send(if robot.status == "정지" then "Robot.Start" else "Robot.Stop", { robotId = robot.id })
			end)
		end

	end
end

setPage = function(nextPage)
	stopHold()
	page, confirmReset = nextPage, false
	list.CanvasPosition = Vector2.zero
	renderPanel()
end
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

local rotate = button(gui, "Rotate", "회전", UDim2.fromOffset(86, 46), UDim2.new(1, -14, 1, -171))
local cancel = button(gui, "CancelBuild", "취소", UDim2.fromOffset(86, 46), UDim2.new(1, -14, 1, -222))
rotate.AnchorPoint, cancel.AnchorPoint = Vector2.new(1, 1), Vector2.new(1, 1)
rotate.Visible, cancel.Visible = false, false
local function rotatePreview()
	rotation = (rotation + 90) % 360
end
rotate.Activated:Connect(rotatePreview)
cancel.Activated:Connect(clearPreview)

local function rootPart(): BasePart?
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	return if humanoid then humanoid.RootPart else nil
end
type Interaction = { kind: "LOOT" | "HARVEST" | "EXPLORE", id: string }
local function nearby(root: BasePart): Interaction?
	local map = Workspace:FindFirstChild("DEV-PROTO-07")
	if not map then
		return nil
	end
	local best: Interaction? = nil
	local distance = 8
	for _, part in map:GetDescendants() do
		local loot = part:GetAttribute("LootSiteId")
		local node = part:GetAttribute("NodeId")
		local barrier = part:GetAttribute("BarrierId")
		local id = loot or node or barrier
		if type(id) == "string" and (part:IsA("Model") or part:IsA("BasePart")) then
			local offset = part:GetPivot().Position - root.Position
			local planar = Vector3.new(offset.X, 0, offset.Z).Magnitude
			if planar < distance and (barrier or math.abs(offset.Y) < 5) then
				distance = planar
				best = { kind = if loot then "LOOT" elseif node then "HARVEST" else "EXPLORE", id = id }
			end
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
local nextInteraction: Interaction? = nil
local function press(input: InputObject)
	if heldInput or not canAct() then
		return
	end
	heldInput = input
	if placement then
		if ghost then
			requests.send("Build.PlaceDirect", {
				recipeId = placement.recipeId,
				gridX = gridX,
				gridZ = gridZ,
				rotation = rotation,
			}, function(reply)
				if reply and reply.ok then
					clearPreview()
				end
			end)
		end
		return
	end
	local context = nextInteraction
	if context and context.kind == "LOOT" then
		requests.send("Loot.Open", { lootSiteId = context.id }, function(reply)
			if reply and reply.ok and page == nil then
				setPage("Loot")
			end
		end)
		return
	end
	if context then
		hold.begin(if context.kind == "HARVEST" then "HARVEST" else "EXPLORE", context.id)
	else
		hold.begin("ATTACK")
	end
end
action.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		press(input)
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
	if slot then
		selectSlot(slot)
	elseif key == Enum.KeyCode.I and page ~= "Death" then
		setPage(if page == "Bag" then nil else "Bag")
	elseif key == Enum.KeyCode.F and page ~= "Death" then
		setPage(if page == "Facilities" then nil else "Facilities")
	elseif key == Enum.KeyCode.Escape and page ~= "Death" then
		setPage(nil)
		clearPreview()
	elseif key == Enum.KeyCode.R then
		if placement then
			rotatePreview()
		else
			reloadWeapon()
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		press(input)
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
for _, attribute in { "Day", "Period", "Phase", "ActiveSeconds" } do
	world:GetAttributeChangedSignal(attribute):Connect(function()
		showHud()
		if attribute == "Phase" and page == "Death" then renderPanel() end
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
	local root = rootPart()
	nextInteraction = if root and canAct() then nearby(root) else nil
	local build = placement
	rotate.Visible, cancel.Visible = build ~= nil, build ~= nil
	action.Visible = page == nil
	action.Text = if build
		then "배치"
		elseif not nextInteraction then "공격"
		elseif nextInteraction.kind == "LOOT" then "파밍 열기"
		elseif nextInteraction.kind == "HARVEST" then "채집"
		else "개척"
	if build and root then
		if not ghost then
			ghost = Instance.new("Part")
			ghost.Name, ghost.Anchored = "ClientBuildPreview", true
			ghost.CanCollide, ghost.CanTouch, ghost.CanQuery = false, false, false
			ghost.Transparency, ghost.Color, ghost.Material = 0.55, palette.green, Enum.Material.Neon
			ghost.Size = Vector3.new(build.width, 1, build.depth)
			ghost.Parent = Workspace
		end
		local point = root.Position + root.CFrame.LookVector * 8
		gridX, gridZ = math.round(point.X / build.gridStuds), math.round(point.Z / build.gridStuds)
		ghost.CFrame = CFrame.new(gridX * build.gridStuds, 0.5, gridZ * build.gridStuds)
			* CFrame.Angles(0, math.rad(rotation), 0)
	end
end)

-- Subscribe before asking. Pulse only while the initial handshake or a delta gap needs recovery.
while script:IsDescendantOf(game) do
	if snapshotNeeded then
		sync:FireServer()
	end
	task.wait(1)
end
