--!strict
local L = require("../../../src/client/interface/localization/Localization")
local checks = {
	{"ko-KR","ko"}, {"en_US","en"}, {"ja-JP","ja"}, {"zh-CN","zh-Hans"}, {"zh-SG","zh-Hans"},
	{"zh_HK","zh-Hant"}, {"zh-TW","zh-Hant"}, {"zh-MO","zh-Hant"}, {"zh-Hans-TW","zh-Hans"},
	{"es-MX","es"}, {"pt-PT","pt-BR"}, {"id-ID","id"}, {"th-TH","th"}, {"vi-VN","vi"},
	{"fr-CA","fr"}, {"de-DE","de"}, {"it-IT","en"},
}
for _, pair in checks do assert(L.resolve("auto",pair[1]) == pair[2], pair[1]) end
assert(L.text("en","ui.robot.named")=="—")
assert(L.resolve("ja","ko-KR") == "ja")
assert(L.resolve("auto","ko-KR") == "ko")
assert(L.resolve("xx","ko-KR") == "en")
assert(L.format({}, "de", "ui.quickslot.caption", {slot=3,item="Kyo"}) == "Slot 3 · Kyo")
assert(L.format({["ui.quickslot.caption"]=""}, "vi", "ui.quickslot.caption", {slot=3,item="Kyo"}) == "Slot 3 · Kyo")
assert(L.number(12345.125, "fr") == "12 345,125")
assert(L.number(12345.125, "en") == "12,345.125")
assert(L.number(12345.125, "de") == "12.345,125")
local customName = "목재 · ⬢ Nấm %s {energy}"
for _, code in L.order do
	if code == "auto" then continue end
	local text = L.text(code, "ui.robot.named", {name=customName,energy=1200})
	assert(string.find(text, customName, 1, true) ~= nil)
	assert(string.find(text, L.number(1200,code), 1, true) ~= nil)
	assert(L.content(code,"BOT-01")==L.text(code,"robot.BOT-01.name"))
	assert(L.content(code,"TEST-00")=="TEST-00")
	assert(L.text(code,"ui.crafting.claimResult",{accepted=2,remaining=4}):match("2"))
end
assert(L.text("en","error.INVALID_TARGET") == "Target unavailable")
assert(L.text("ko","error.INVALID_TARGET") == "대상을 찾을 수 없습니다")
assert(L.text("ja","ui.inventory.title") ~= L.text("en","ui.inventory.title"))
print("UI runtime: 12 locales, detection, fallback, raw names and numeric parameters passed")
