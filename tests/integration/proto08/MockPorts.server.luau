--!strict

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

assert(RunService:IsStudio() and not RunService:IsRunMode() and game.GameId == 0 and game.PlaceId == 0)
ServerStorage.ServerAssets.prototype["DEV-PROTO-07"]:Clone().Parent = workspace
local remote = ReplicatedStorage.Proto08Fixture.Exchange

local items = {
	{ id = "fixture-axe", name = "손도끼", quantity = 1 },
	{ id = "fixture-armor", name = "작업 조끼", quantity = 1, equipSlot = "ARMOR" },
	{ id = "fixture-wood", name = "목재", quantity = 6 },
}
local equipped = {}
local slots = { [1] = "fixture-axe", [2] = "fixture-wood" }
local station = {
	id = "fixture-station",
	name = "제작대",
	recipeId = "fixture-recipe",
	recipeName = "보관 상자",
	light = false,
}
local robot = { id = "fixture-robot", name = "작업 로봇", hp = 80, energy = 52, status = "정지", mode = "IDLE" }
local build = { recipeId = "fixture-build", name = "보관 상자", width = 8, depth = 4, gridStuds = 4 }
local weapon = { id = "fixture-weapon", loaded = 0, capacity = 6 }
local loot = nil
local death = nil
local viewRevision = 0
local lastSequence = 0
local actionToken: string? = nil
local actionExpiry = 0
local sessionNonce, runId = "", ""

local function publish(player: Player)
	viewRevision += 1
	remote:FireClient(player, "view", {
		version = 1,
		sessionNonce = sessionNonce,
		runId = runId,
		viewRevision = viewRevision,
		items = items,
		equipped = equipped,
		quickslots = slots,
		bagCapacity = 12,
		loot = loot,
		weapon = weapon,
		station = station,
		build = build,
		robot = robot,
		death = death,
	})
end

local function findItem(id: string): number?
	for index, item in items do
		if item.id == id then
			return index
		end
	end
	return nil
end

remote.OnServerEvent:Connect(function(player, kind, argument, activeRun)
	if kind == "view" and type(argument) == "string" and type(activeRun) == "string" then
		sessionNonce, runId = argument, activeRun
		lastSequence, actionToken, loot, death = 0, nil, nil, nil
		publish(player)
		return
	end
	if kind == "probe-death" and sessionNonce ~= "" then
		death = { id = "fixture-death" }
		publish(player)
		print("[P08 MOCK] death choices shown")
		return
	end
	if kind ~= "command" or type(argument) ~= "table" then
		return
	end
	local request = argument
	if
		request.v ~= 1
		or request.sessionNonce ~= sessionNonce
		or request.runId ~= runId
		or type(request.seq) ~= "number"
		or request.seq <= lastSequence
	then
		return
	end
	lastSequence = request.seq
	local name, payload = request.command, request.payload
	local code, response = "OK", nil
	if name == "Action.Begin" then
		local recognized = payload.intent == "ATTACK" or payload.intent == "HARVEST" or payload.intent == "EXPLORE"
		if recognized and (payload.intent ~= "ATTACK" or payload.targetId == nil) then
			actionToken, actionExpiry = HttpService:GenerateGUID(false), os.clock() + 1.5
			response = { actionToken = actionToken }
		else
			code = "INVALID_TARGET"
		end
	elseif name == "Action.KeepAlive" then
		if actionToken and payload.actionToken == actionToken and os.clock() < actionExpiry then
			actionExpiry = os.clock() + 1.5
		else
			code = "INVALID_STATE"
		end
	elseif name == "Action.End" then
		if actionToken and payload.actionToken == actionToken then
			actionToken = nil
		else
			code = "INVALID_STATE"
		end
	elseif name == "Combat.Reload" and payload.weaponItemId == weapon.id then
		weapon.loaded = weapon.capacity
	elseif name == "Loot.Open" then
		loot = {
			id = "fixture-loot",
			name = tostring(payload.lootSiteId),
			items = {
				{ id = "fixture-scrap", name = "고철", quantity = 3 },
			},
		}
	elseif (name == "Loot.Take" or name == "Loot.TakeAll") and loot and payload.sourceContainerId == loot.id then
		if #loot.items == 0 then
			code = "INVALID_TARGET"
		else
			table.insert(items, table.remove(loot.items, 1))
		end
	elseif name == "Inventory.Equip" then
		local index = findItem(payload.itemId)
		if index and items[index].equipSlot == payload.equipSlot and #equipped == 0 then
			table.insert(equipped, table.remove(items, index))
		else
			code = "INVALID_TARGET"
		end
	elseif name == "Inventory.Unequip" and #equipped ~= 0 then
		table.insert(items, table.remove(equipped, 1))
	elseif name == "Inventory.SetQuickslot" and findItem(payload.itemId) then
		slots[payload.index] = payload.itemId
	elseif name == "Craft.Start" and payload.stationId == station.id then
		station.jobId = "fixture-job"
	elseif name == "Craft.Claim" and station.jobId and payload.jobId == station.jobId then
		station.jobId = nil
	elseif name == "Facility.SetLight" and payload.facilityId == station.id then
		station.light = payload.enabled
	elseif name == "Build.PlaceDirect" then
		code = "INSUFFICIENT_ITEMS"
	elseif name == "Robot.Configure" and payload.robotId == robot.id then
		robot.mode = payload.mode
	elseif name == "Robot.Start" or name == "Robot.Stop" then
		robot.status = if name == "Robot.Start" then "작업 중" else "정지"
	elseif death and payload.deathId == death.id then
		if name == "Payment.RequestRevive" then
			death.rightId = "fixture-right"
		elseif name == "Payment.UseRevive" and payload.reviveRightId == death.rightId then
			death = nil
		elseif name == "Run.NewGame" and payload.confirmed == true then
			death = nil
		else
			code = "INVALID_STATE"
		end
	else
		code = "INVALID_TARGET"
	end
	remote:FireClient(player, "result", {
		v = 1,
		sessionNonce = sessionNonce,
		runId = runId,
		seq = request.seq,
		ok = code == "OK",
		code = code,
		result = response,
	})
	if not string.match(name, "^Action%.") and code == "OK" then
		publish(player)
	end
	print("[P08 MOCK]", name, payload.intent or "", code)
end)

Players.PlayerRemoving:Connect(function()
	actionToken = nil
end)
