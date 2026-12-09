--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local ReceiptPort = require("../persistence/ReceiptPort")
local Schema = require("../persistence/SaveSchema")
local SaveService = require("./SaveService")

export type Purchase = (number, string, number) -> ReceiptPort.Receipt?

local Monetization = {}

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
