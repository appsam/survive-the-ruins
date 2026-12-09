--!strict

local Data = require("../config/RuntimeData")
local ReceiptPort = require("../persistence/ReceiptPort")

local products: { [number]: ReceiptPort.Product } = {}
for _, product in Data.products.developerProducts do
	local row: ReceiptPort.Product = { key = product.key, tier = product.baseTier }
	table.freeze(row)
	products[product.baseTier] = row
end

-- These product numbers only exist in the isolated Studio test adapter.
return table.freeze({
	resolve = function(productId: number): ReceiptPort.Product?
		return products[productId]
	end,
	purchase = function(userId: number, deathId: string, tier: number): ReceiptPort.Receipt?
		if products[tier] == nil then return nil end
		return { PlayerId = userId, PurchaseId = "studio:" .. deathId, ProductId = tier }
	end,
})
