--!strict
-- Loads only the base language and the languages opened during this client session.
type Catalog = {[string]: string}
export type Arguments = {[string]: string | number}
local base: Catalog = require("./packs/en")
local loaders: {[string]: () -> Catalog} = {
	ko = function() return require("./packs/ko") end,
	ja = function() return require("./packs/ja") end,
	["zh-Hans"] = function() return require("./packs/zh_Hans") end,
	["zh-Hant"] = function() return require("./packs/zh_Hant") end,
	es = function() return require("./packs/es") end,
	["pt-BR"] = function() return require("./packs/pt_BR") end,
	id = function() return require("./packs/id") end,
	th = function() return require("./packs/th") end,
	vi = function() return require("./packs/vi") end,
	fr = function() return require("./packs/fr") end,
	de = function() return require("./packs/de") end,
}
local languages: {[string]: string} = {
	ko="한국어", en="English", ja="日本語", ["zh-Hans"]="简体中文", ["zh-Hant"]="繁體中文",
	es="Español", ["pt-BR"]="Português (Brasil)", id="Bahasa Indonesia", th="ไทย",
	vi="Tiếng Việt", fr="Français", de="Deutsch",
}
local order = table.freeze({"auto","ko","en","ja","zh-Hans","zh-Hant","es","pt-BR","id","th","vi","fr","de"})
local Localization = {names=table.freeze(languages), order=order}
local function regionLocale(raw: string): string
	local tag = string.lower(raw):gsub("_", "-")
	local primary = tag:match("^([a-z]+)") or ""
	if primary == "pt" then return "pt-BR" end
	if primary == "zh" then
		local parts = string.split(tag, "-")
		if table.find(parts,"hant") then return "zh-Hant" end
		if table.find(parts,"hans") then return "zh-Hans" end
		if table.find(parts,"tw") or table.find(parts,"hk") or table.find(parts,"mo") then return "zh-Hant" end
		return "zh-Hans"
	end
	return if languages[primary] then primary else "en"
end
function Localization.resolve(choice: string?, robloxLocale: string): string
	return regionLocale(if choice == nil or choice == "auto" then robloxLocale else choice)
end
local decimalComma: {[string]: boolean} = {de=true,fr=true,es=true,["pt-BR"]=true,id=true,vi=true}
function Localization.number(n: number, locale: string): string
	if n ~= n or math.abs(n) == math.huge then return "—" end
	local absolute = math.abs(n)
	local raw = if absolute % 1 == 0 then string.format("%.0f", absolute) else string.format("%.3f", absolute):gsub("0+$", ""):gsub("%.$", "")
	local integer, fraction = raw:match("^(%d+)%.?(%d*)$")
	if not integer or not fraction then return raw end
	local group = if locale == "fr" then " " elseif decimalComma[locale] then "." else ","
	if #integer > (if locale == "es" then 4 else 3) then
		local groups = {}
		local first = (#integer-1)%3+1
		table.insert(groups, integer:sub(1, first))
		for i = first + 1, #integer, 3 do table.insert(groups, integer:sub(i, i+2)) end
		integer = table.concat(groups, group)
	end
	return (if n < 0 then "−" else "") .. integer .. (if fraction == "" then "" else (if decimalComma[locale] then "," else ".") .. fraction)
end
local cache: {[string]: Catalog} = {en=base}
local function catalog(locale: string): Catalog
	local existing = cache[locale]
	if existing then return existing end
	local loader = loaders[locale]
	if loader then
		local ok, result = pcall(loader)
		if ok then
			cache[locale] = result
			return result
		end
	end
	return base
end
-- Accepts already-loaded data to let callers and tests model an incomplete table.
function Localization.format(catalogue: Catalog, locale: string, key: string, args: Arguments?): string
	local template = catalogue[key]
	if template == nil or template == "" then template = base[key] end
	if not template then return "—" end
	if not string.find(template, "{", 1, true) then return template end
	if not args then return "—" end
	local text = template:gsub("{([%w_]+)}", function(name: string): string
		local value = args[name]
		if value == nil then return "—" end
		return if type(value) == "number" then Localization.number(value, locale) else value
	end)
	return text
end
function Localization.text(locale: string, key: string, args: Arguments?): string
	return Localization.format(catalog(locale), locale, key, args)
end
function Localization.has(key: string): boolean
	return base[key] ~= nil
end
function Localization.content(locale: string, id: string): string
	local prefix = id:match("^([A-Z]+)%-")
	local category = if prefix == "BOT" then "robot" elseif prefix == "FAC" then "facility" elseif prefix == "ENEMY" then "enemy" elseif prefix == "THEME" then "skin" else "item"
	local key = category .. "." .. id .. ".name"
	return if base[key] then Localization.text(locale,key) else id
end
return table.freeze(Localization)
