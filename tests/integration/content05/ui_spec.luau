--!strict
local Collection = require("./StarterPlayer/StarterPlayerScripts/Client/interface/Collection")
local Journal = require("./StarterPlayer/StarterPlayerScripts/Client/interface/Journal")
local English = require("./StarterPlayer/StarterPlayerScripts/Client/interface/English")
local Names = require("./StarterPlayer/StarterPlayerScripts/Client/interface/ItemNames")
local Display = require("./ReplicatedStorage/Shared/definitions/ContentDisplay")

local options: Collection.Options = {
	enabled = true, producers = Collection.previewProducers,
	storages = { { id = "container-1", name = "North" }, { id = "container-2", name = "South" } },
}
local selection: Collection.Selection = { producer = "FAC-13", output = "MAT-04", storage = "container-2" }
Collection.normalize(options, selection)
local request = assert(Collection.payload(options, selection, "worker"))
assert(request.robotId == "worker" and request.mode == "COLLECT" and request.targetId == "FAC-13")
assert(request.resourceId == "MAT-04" and request.storageId == "container-2")
assert(Collection.payload(nil, selection, "worker") == nil)
assert(Collection.payload(options, selection, nil) == nil)
local preview = table.clone(options)
preview.enabled = false
assert(Collection.payload(preview, selection, "worker") == nil)
selection.producer = "FAC-11"
assert(Collection.payload(options, selection, "worker") == nil)
Collection.normalize(options, selection)
assert(selection.output == "MAT-01")
local removed = table.clone(options)
removed.storages = {{id="different", name="New"}}
assert(Collection.payload(removed, selection, "worker") == nil)
Collection.normalize(removed, selection)
assert(selection.storage == "different")
local empty = {enabled = true, producers = {}, storages = {}}
Collection.normalize(empty, selection)
assert(not selection.producer and not selection.output and not selection.storage)
assert(Collection.payload(empty, selection, "worker") == nil)

local total = 0
for id, item in Display.byId do
	local translated = assert(Names[item.nameKo], id)
	assert(translated.id == id and #translated.en > 0 and string.match(translated.en, "^[%w%s%p]+$"), id)
	total += 1
end
assert(total > 0)
total = 0
for _, translated in Names do
	assert(#translated.en > 0 and string.match(translated.en, "^[%w%s%p]+$"), translated.id)
	total += 1
end
assert(total == 137)
assert(English["수거 설정"] and English["수거 포트 연결 대기 · 미리보기"] and English["지도 연결 대기"])
local ids: {[string]: boolean} = {}
for _, milestone in Journal do
	assert(not ids[milestone.id] and milestone.threshold > 0, milestone.id)
	ids[milestone.id] = true
end
assert(#Journal == 30 and ids["ACH-SURVIVE-1000"] and ids["ACH-SPECIAL-BOT-06"])
print("[D05 UI] collection ports, stale choices, preview gating, bilingual catalog (137) and milestones (30) passed")
