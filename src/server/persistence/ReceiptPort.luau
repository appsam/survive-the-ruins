--!strict

local SaveService = require("../services/SaveService")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local ReceiptPort = {}
export type Receipt = { PlayerId: number, PurchaseId: string, ProductId: number }
export type Product = { read key: string, read tier: number }
export type Decision = "PurchaseGranted" | "NotProcessedYet"

-- A later Marketplace binding supplies its trusted product map and maps the decision to the Roblox enum.
function ReceiptPort.process(writer: SaveService.Writer, receipt: Receipt, resolveProduct: (number) -> Product?): Decision
	if not Value.isId(receipt.PurchaseId) or #receipt.PurchaseId > 120
		or not Value.integer(receipt.PlayerId, 1, 9007199254740991)
		or not Value.integer(receipt.ProductId, 1, 9007199254740991) then
		return "NotProcessedYet"
	end
	local ok, product = pcall(resolveProduct, receipt.ProductId)
	if not ok or product == nil then
		return "NotProcessedYet"
	end
	local saved = writer.submit({
		kind = "RECEIPT", id = "receipt:" .. receipt.PurchaseId, userId = receipt.PlayerId,
		purchaseId = receipt.PurchaseId, productKey = product.key, tier = product.tier,
	})
	return if saved then "PurchaseGranted" else "NotProcessedYet"
end

return table.freeze(ReceiptPort)
