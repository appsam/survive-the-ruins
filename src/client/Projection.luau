--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local GameplayView = require("@game/ReplicatedStorage/Shared/protocols/GameplayView")
export type Item = GameplayView.Item
export type Build = GameplayView.Build
export type View = GameplayView.View

local ItemNames = require("./interface/ItemNames")

local function itemContentId(item: Item): string?
	if item.contentId then return item.contentId end
	local legacy = ItemNames[item.name]
	return if legacy then legacy.id else nil
end

local function accepts(current: Protocol.FullSync?, last: View?, nextView: View): boolean
	return current ~= nil
		and nextView.version == Protocol.VERSION
		and current.runId == nextView.runId
		and current.sessionNonce == nextView.sessionNonce
		and Value.integer(nextView.viewRevision, 1, 9007199254740991)
		and (last == nil or nextView.viewRevision > last.viewRevision)
end

return table.freeze({ accepts = accepts, itemContentId = itemContentId })
