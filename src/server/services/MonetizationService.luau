--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local ReceiptPort = require("../persistence/ReceiptPort")
local Schema = require("../persistence/SaveSchema")
local SaveService = require("./SaveService")

export type Purchase = (number, string, number) -> ReceiptPort.Receipt?

local Monetization = {}

local Data = require("../config/RuntimeData")
local Inventory = require("./InventoryService")
local Coordinator = require("../state/Coordinator")
local ChangeSet = require("../state/ChangeSet")

function Monetization.cosmetics(read: Coordinator.ReadPort)
	local owned: {[string]:boolean} = {}
	local equipped: {[string]:string} = {}
	local offers: {[string]:{owned:boolean?}} = {}
	for _,pass in Data.products.passes do
		local has = read.read("accountEntitlements",pass.key)
		offers[pass.key] = {owned=if type(has)=="boolean" then has else nil}
		local theme=((pass.benefit :: unknown) :: {themeId:string?}).themeId
		if type(theme)=="string" and has==true then owned[theme]=true end
	end
	local selected = read.read("accountPlayer","skins")
	if type(selected)=="table" then
		for key,value in selected do
			if type(key)=="string" and type(value)=="string" and owned[value] then equipped[key]=value end
		end
	end
	return {owned=owned,equipped=equipped,canSelect=next(owned)~=nil}, offers
end

-- Only trusted provider observations enter here. Missing observations preserve the last verified right.
function Monetization.planPasses(read: Coordinator.ReadPort, observations: {[string]: boolean}, newId: ()->string): (ChangeSet.Batch?,Protocol.Code?)
	local writes: {ChangeSet.Write} = {}
	local function status(key: string): Inventory.Entitlement
		local owned=observations[key]
		if owned==nil then
			local old=read.read("accountEntitlements",key)
			return if old==true then "OWNED" elseif old==false then "NOT_OWNED" else "UNAVAILABLE"
		end
		return if owned then "OWNED" else "NOT_OWNED"
	end
	for _,pass in Data.products.passes do
		local current=read.read("accountEntitlements",pass.key)
		local nextValue=observations[pass.key]
		if nextValue~=nil and current~=nextValue then
			local write: ChangeSet.Write = {scope="accountEntitlements",key=pass.key,expected=current,nextValue=nextValue}; table.insert(writes,write)
		end
	end
	local batch, failure=Inventory.plan(read,{{kind=("ENTITLEMENTS" :: "ENTITLEMENTS"),inventory=status("PASS_INV_06"),storage=status("PASS_STORAGE_12")}},newId)
	if failure then return nil, failure end
	if #writes == 0 then return batch, nil end
	local combined: ChangeSet.Batch = batch or {expectedRevision = read.revision(), plans = {}}
	local plan: ChangeSet.Plan = {owner="Monetization",writes=writes}; table.insert(combined.plans,plan)
	return combined,nil
end

function Monetization.selectSkin(read: Coordinator.ReadPort, target: string, theme: string): (ChangeSet.Batch?,Protocol.Code?)
	local wardrobe=Monetization.cosmetics(read)
	if not wardrobe.owned[theme] then return nil,"NOT_OWNER" end
	local previous=read.read("accountPlayer","skins")
	local selected = if type(previous)=="table" then table.clone(previous) else {}
	selected[target]=theme
	local plan: ChangeSet.Plan={owner="Player",writes={{scope="accountPlayer",key="skins",expected=previous,nextValue=selected}}}
	return {expectedRevision=read.revision(),plans={plan}},nil
end

function Monetization.new(writer: SaveService.Writer, newId: () -> string, resolveProduct: (number) -> ReceiptPort.Product?, mockPurchase: Purchase?)
	local aliases: { [string]: string } = {}
	local function death(record: Schema.Record): (string?, number?)
		if record.run.status ~= "DEAD_PENDING" then return nil, nil end
		local state = record.run.slices.runProgress.death
		if type(state) ~= "table" or type(state.deathId) ~= "string" or type(state.requiredReviveTier) ~= "number" then
			return nil, nil
		end
		return state.deathId, state.requiredReviveTier
	end

	local function view(record: Schema.Record): Protocol.DeathView?
		local deathId, tier = death(record)
		if deathId == nil or tier == nil then return nil end
		local rights: { Protocol.ReviveRight } = {}
		for rightId, right in record.payment.rights do
			if right.status == "UNUSED" and right.tier >= tier then
				local publicId = aliases[rightId]
				if publicId == nil then
					publicId = newId()
					aliases[rightId] = publicId
				end
				table.insert(rights, table.freeze({ id = publicId, tier = right.tier }))
			end
		end
		table.sort(rights, function(a: Protocol.ReviveRight, b: Protocol.ReviveRight)
			return a.tier < b.tier or (a.tier == b.tier and a.id < b.id)
		end)
		return table.freeze({
			id = deathId, tier = tier, rights = table.freeze(rights),
			revision = record.meta.storageRevision, mockPurchase = mockPurchase ~= nil,
		})
	end

	local function receive(receipt: ReceiptPort.Receipt): ReceiptPort.Decision
		return ReceiptPort.process(writer, receipt, resolveProduct)
	end

	local function request(record: Schema.Record, deathId: string): Protocol.Code
		local offer = view(record)
		if offer == nil or offer.id ~= deathId then return "INVALID_STATE" end
		if #offer.rights > 0 then return "OK" end
		if mockPurchase == nil then return "PRICE_UNAVAILABLE" end
		local receipt = mockPurchase(record.account.userId, deathId, offer.tier)
		if receipt == nil then return "PRICE_UNAVAILABLE" end
		return if receive(receipt) == "PurchaseGranted" then "OK" else "PAYMENT_PENDING"
	end

	local function eligibleRight(record: Schema.Record, deathId: string, alias: string): string?
		local offer = view(record)
		if offer == nil or offer.id ~= deathId then return nil end
		for rightId, known in aliases do
			local right = record.payment.rights[rightId]
			if known == alias and right and right.status == "UNUSED" and right.tier >= offer.tier then
				return rightId
			end
		end
		return nil
	end

	return table.freeze({ view = view, request = request, receive = receive, eligibleRight = eligibleRight })
end

return table.freeze(Monetization)
