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
local PresentationMath = require("./presentation/PresentationMath")
local ViewChanges = require("./ViewChanges")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

if not RunService:IsStudio() or game.GameId ~= 0 or game.PlaceId ~= 0 then
	return
end
local Localization = require("./interface/localization/Localization")
local LegacyKeys = require("./interface/localization/LegacyKeys")
local LocalizationService = game:GetService("LocalizationService")
local ItemNames = require("./interface/ItemNames")
local Journal = require("./interface/Journal")
local Collection = require("./interface/Collection")
local WorkshopTelemetry = require("./interface/WorkshopTelemetry")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local function defaultPreference(key: string, value: string | number)
	if playerGui:GetAttribute("Content05" .. key) == nil then playerGui:SetAttribute("Content05" .. key, value) end
end
defaultPreference("Language", "auto")
defaultPreference("Quality", "Auto")
for _, key in { "MasterVolume", "EffectsVolume", "AmbientVolume" } do defaultPreference(key, 1) end
local function resolvedLocale(): string
	local preference = playerGui:GetAttribute("Content05Language")
	return Localization.resolve(if type(preference) == "string" then preference else nil, LocalizationService.RobloxLocaleId)
end
local locale = resolvedLocale()
local function tx(key: string, args: Localization.Arguments?): string
	return Localization.text(locale, key, args)
end
local function formatNumber(value: number): string
	return Localization.number(value, locale)
end
local function contentName(id: string): string
	return Localization.content(locale, id)
end
local function publicContentName(id: string, legacy: string?): string
	local rendered=contentName(id)
	if rendered~=id then return rendered end
	if legacy then
		local item=ItemNames[legacy]
		if item then return contentName(item.id) end
	end
	local candidate=legacy or id
	if candidate:match("^[A-Z][A-Z0-9_]*%-") or candidate:match("^%x%x%x%x%x%x%x%x%-") or candidate:match("^[%w_]+:") then
		return tx("ui.common.awaiting.server.details")
	end
	return candidate
end
local function tr(source: string): string
	if Localization.has(source) then return tx(source) end
	local key = LegacyKeys[source]
	if key then return tx(key) end
	if Localization.has("status." .. source) then return tx("status." .. source) end
	local item = ItemNames[source]
	return if item then contentName(item.id) else source
end
type RecipeInfo = { id: string, outputId: string, stationTypeId: string?, durationSeconds: number?,
	ingredients: {{contentId: string, required: number, bag: number, storage: number?}}?, canStart: boolean?, reason: string? }
type AccountView = {
	recipeBook: {RecipeInfo}?,
	weaponDetail: { reserve: number?, reloading: boolean? }?,
	durabilityCaps: {[string]: number}?,
	collectOptions: Collection.Options?,
	journal: { records: {[string]: number}, milestones: {[string]: boolean} }?,
	wardrobe: { owned: {[string]: boolean}, equipped: {[string]: string}, canSelect: boolean }?,
	offers: { [string]: { price: number?, owned: boolean? } }?,
}
type View = Projection.View & AccountView
local Dials = require("./interface/HudDials")
local GeneratorIndicator = require("./presentation/GeneratorIndicator")
local Instrument = (function()
	-- Native HUD instruments share a small set of materials with the equipment sheets.
	local Instrument = {}
	local ink = Color3.fromRGB(20, 31, 28)
	local bone = Color3.fromRGB(245, 237, 214)
	local brass = Color3.fromRGB(238, 177, 91)
	local steel = Color3.fromRGB(102, 125, 111)
	local cyan = Color3.fromRGB(143, 210, 193)

	local function plate(parent: Instance, name: string, size: UDim2, position: UDim2, color: Color3): Frame
		local part = Instance.new("Frame")
		part.Name, part.Size, part.Position = name, size, position
		part.BorderSizePixel, part.BackgroundColor3, part.Parent = 0, color, parent
		return part
	end

	function Instrument.edge(parent: GuiObject, color: Color3, transparency: number): UIStroke
		local edge = Instance.new("UIStroke")
		edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		edge.Color, edge.Thickness, edge.Transparency, edge.Parent = color, 1, transparency, parent
		return edge
	end

	local function lettering(parent: Instance, name: string, text: string, size: UDim2, pos: UDim2, fontSize: number): TextLabel
		local caption = Instance.new("TextLabel")
		caption.Name, caption.Text = name, text
		caption.Size, caption.Position = size, pos
		caption.Font, caption.TextSize, caption.TextColor3 = Enum.Font.GothamBold, fontSize, bone
		caption.TextXAlignment, caption.TextWrapped = Enum.TextXAlignment.Left, true
		caption.BackgroundTransparency, caption.Parent = 1, parent
		return caption
	end

	-- A button keeps its original Roblox hit surface. Only the visual cap moves under pressure.
	function Instrument.punch(parent: GuiObject, kind: string, center: UDim2, size: number, color: Color3): Frame
		local face = plate(parent,"Glyph",UDim2.fromOffset(size,size),center,ink)
		face.BackgroundTransparency, face.AnchorPoint = 1, Vector2.new(.5,.5)
		for _, path in Dials.punches[kind] do
			for i = 3,#path,2 do
				local x1,y1,x2,y2 = path[i-2],path[i-1],path[i],path[i+1]
				local dx,dy=x2-x1,y2-y1
				local segment = plate(face,"Line",UDim2.fromOffset(math.sqrt(dx*dx+dy*dy)*size/24+1,2),
					UDim2.fromScale((x1+x2)/48,(y1+y2)/48),color)
				segment.AnchorPoint,segment.Rotation=Vector2.new(.5,.5),math.deg(math.atan2(dy,dx))
			end
		end
		return face
	end

	function Instrument.chassis(parent: Frame)
		parent.BackgroundColor3 = Color3.fromRGB(31,44,41)
		local tint = Instance.new("UIGradient")
		tint.Color = ColorSequence.new(Color3.fromRGB(253,255,241),Color3.fromRGB(137,162,150))
		tint.Rotation, tint.Parent = 90, parent
		Instrument.edge(parent,steel,.18)
		for _, x in {0,1} do
			local inset = if x == 0 then 3 else -7
			plate(parent,"Fastener",UDim2.fromOffset(4,2),UDim2.new(x,inset,0,3),steel)
			plate(parent,"Fastener",UDim2.fromOffset(4,2),UDim2.new(x,inset,1,-5),steel)
		end
	end

	function Instrument.keycap(control: TextButton, kind: string, stack: boolean)
		local amberKey = kind=="attack" or kind=="craft" or kind=="claim" or kind=="assign"
		control.AutoButtonColor,control.TextTransparency=false,1
		control.BackgroundColor3 = if amberKey then Color3.fromRGB(226,164,76) else Color3.fromRGB(44,64,56)
		local color=if amberKey then ink else bone
		local cap=plate(control,"Cap",UDim2.fromScale(1,1),UDim2.fromOffset(0,0),ink)
		cap.BackgroundTransparency=1
		local glyph=Instrument.punch(cap,kind,if stack then UDim2.new(.5,0,0,13) else UDim2.new(0,16,.5,0),
			if stack then 16 else 21,if amberKey then ink else brass)
		local caption=lettering(cap,"Caption",control.Text,if stack then UDim2.new(1,-4,1,-21) else UDim2.new(1,-32,1,-4),
			if stack then UDim2.fromOffset(2,20) else UDim2.fromOffset(29,2),if stack then 13 else 14)
		caption.TextXAlignment,caption.TextColor3 = Enum.TextXAlignment.Center,color
		local lamp=plate(cap,"Travel",UDim2.new(0,14,0,2),UDim2.new(.5,-7,1,-3),if amberKey then ink else brass)
		lamp.Visible=false
		control:GetPropertyChangedSignal("Text"):Connect(function() caption.Text=control.Text end)
		control:GetPropertyChangedSignal("GuiState"):Connect(function()
			local down=control.GuiState==Enum.GuiState.Press
			cap.Position=UDim2.fromOffset(0,if down then 1 else 0)
			lamp.Visible=down or control.GuiState==Enum.GuiState.Hover
			glyph.Rotation=if down then -4 else 0
		end)
	end

	-- A concentric thumb control keeps the icon inside its actual input target.
	function Instrument.thumb(control: TextButton, primary: boolean)
		control.AutoButtonColor,control.TextTransparency=false,1
		control.BackgroundColor3=if primary then brass else ink
		local rim=control:FindFirstChildOfClass("UICorner")
		if rim then rim.CornerRadius=if primary then UDim.new(1,0) else UDim.new(0,12) end
		local face=plate(control,"ThumbPlate",UDim2.new(1,-8,1,-8),UDim2.fromOffset(4,4),if primary then Color3.fromRGB(69,51,31) else Color3.fromRGB(37,55,49))
		local cut=Instance.new("UICorner")
		cut.CornerRadius,cut.Parent=if primary then UDim.new(1,0) else UDim.new(0,9),face
		Instrument.edge(face,if primary then brass else cyan,.12)
		local caption=lettering(control,"Legend",control.Text,UDim2.new(1,10,0,27),UDim2.new(.5,0,1,2),13)
		caption.TextColor3=if primary then bone else cyan
		caption.BackgroundColor3,caption.BackgroundTransparency=ink,.24
		local tagEdge=Instance.new("UICorner")
		tagEdge.CornerRadius,tagEdge.Parent=UDim.new(0,5),caption
		caption.AnchorPoint,caption.TextXAlignment=Vector2.new(.5,0),Enum.TextXAlignment.Center
		caption.TextStrokeTransparency,caption.TextStrokeColor3=.12,ink
		local function press()
			local down=control.GuiState==Enum.GuiState.Press
			face.Position=if down then UDim2.fromOffset(5,6) else UDim2.fromOffset(4,4)
			face.BackgroundColor3=if down then Color3.fromRGB(92,76,43) elseif primary then Color3.fromRGB(69,51,31) else Color3.fromRGB(37,55,49)
		end
		control:GetPropertyChangedSignal("GuiState"):Connect(press)
		control:GetPropertyChangedSignal("Text"):Connect(function() caption.Text=control.Text end)
	end

	function Instrument.thumbGlyph(control: TextButton, kind: string)
		local face=control:FindFirstChild("ThumbPlate")
		if not face or not face:IsA("Frame") or face:GetAttribute("Kind")==kind then return end
		local previous=face:FindFirstChild("Glyph")
		if previous then previous:Destroy() end
		face:SetAttribute("Kind",kind)
		Instrument.punch(face,kind,UDim2.fromScale(.5,.5),if control.Name=="Action" then 32 else 25,if control.Name=="Action" then brass else cyan)
	end

	-- A steel pull tab carries a physical shortcut on desktop and a pictogram on touch.
	function Instrument.navKey(control: TextButton, kind: string, shortcut: string)
		control.AutoButtonColor, control.TextTransparency = false, 1
		control.BackgroundColor3, control.BackgroundTransparency = ink, .2
		local glyph = Instrument.punch(control,kind,UDim2.new(0,22,.5,0),22,bone)
		local text = lettering(control,"Legend",control.Text,UDim2.new(1,-45,1,-2),UDim2.fromOffset(41,1),14)
		text.TextXAlignment = Enum.TextXAlignment.Left
		local key = lettering(control,"Shortcut",shortcut,UDim2.fromOffset(12,13),UDim2.fromOffset(3,1),10)
		key.Font, key.TextColor3 = Enum.Font.RobotoMono, cyan
		local line = plate(control,"Latch",UDim2.fromOffset(15,2),UDim2.new(.5,-7,1,-3),brass)
		local function respond()
			local over = control.GuiState==Enum.GuiState.Hover or control.GuiState==Enum.GuiState.Press
			line.Visible = over
			if control:GetAttribute("IconOnly") then text.Visible=over end
			glyph.Rotation = if control.GuiState==Enum.GuiState.Press then -6 else 0
		end
		respond()
		control:GetPropertyChangedSignal("GuiState"):Connect(respond)
		control:GetPropertyChangedSignal("Text"):Connect(function() text.Text=control.Text end)
	end

	function Instrument.weaponBand(band: TextLabel)
		band.TextTransparency=1
		band.BackgroundColor3,band.BackgroundTransparency=ink,.12
		local track=plate(band,"MagazineTrack",UDim2.new(1,-10,0,3),UDim2.new(0,5,1,-4),steel)
		track.Visible=false
		plate(track,"Load",UDim2.fromScale(0,1),UDim2.fromOffset(0,0),brass)
		local primary=lettering(band,"Charge","",UDim2.new(1,-10,.52,0),UDim2.fromOffset(5,0),16)
		local detail=lettering(band,"Condition","",UDim2.new(1,-10,.48,-4),UDim2.new(0,5,.52,0),13)
		primary.TextColor3,detail.TextColor3=bone,cyan
		for _,line in {primary,detail} do
			line.TextScaled=true
			local size=Instance.new("UITextSizeConstraint")
			size.MinTextSize,size.MaxTextSize,size.Parent=12,if line==primary then 17 else 14,line
		end
		band:GetPropertyChangedSignal("Text"):Connect(function()
			local split=string.find(band.Text,"\n",1,true)
			primary.Size=UDim2.new(1,-10,if split then .52 else 1,0)
			primary.Text=if split then string.sub(band.Text,1,split-1) else band.Text
			detail.Text=if split then string.sub(band.Text,split+1) else ""
		end)
	end

	function Instrument.socket(cell: TextButton)
		-- The index stays legible when an icon or count occupies the lower right of the well.
		cell.AutoButtonColor=false
		local socket=cell:FindFirstChildOfClass("UICorner")
		if socket then socket.CornerRadius=UDim.new(0,7) end
		local rim=cell:FindFirstChildOfClass("UIStroke")
		if rim then rim.Color,rim.Transparency=steel,.55 end
		local rail=plate(cell,"Lip",UDim2.new(1,-4,0,2),UDim2.new(0,2,1,-4),steel)
		rail.BackgroundTransparency=.48
		local rivet=plate(cell,"Selector",UDim2.new(.4,0,0,4),UDim2.new(.3,0,0,-2),brass)
		local clasp=plate(rivet,"Clasp",UDim2.fromOffset(7,7),UDim2.new(.5,-3,0,-4),brass)
		clasp.Rotation=45
		local index=lettering(cell,"Index",cell.Text,UDim2.fromOffset(16,16),UDim2.fromOffset(3,3),12)
		index.TextXAlignment,index.ZIndex,index.TextStrokeTransparency=Enum.TextXAlignment.Center,4,.25
		local itemLabel=lettering(cell,"FallbackName","",UDim2.new(1,-6,1,-18),UDim2.fromOffset(3,15),12)
		itemLabel.TextXAlignment,itemLabel.ZIndex=Enum.TextXAlignment.Center,2
		cell.TextTransparency=1
		rivet.ZIndex,rivet.Visible=3,false
		local led=plate(cell,"Fault",UDim2.fromOffset(6,6),UDim2.new(1,-10,0,5),Color3.fromRGB(255,157,115))
		led.Rotation,led.ZIndex,led.Visible=45,3,false
		cell:GetPropertyChangedSignal("GuiState"):Connect(function()
			rivet.BackgroundColor3=if cell.GuiState==Enum.GuiState.Press then bone else brass
		end)
	end

	function Instrument.startup(playerGui: Instance, title: string, message: string)
		local screen = Instance.new("ScreenGui")
		screen.Name, screen.ResetOnSpawn, screen.DisplayOrder = "RunEntry", false, 8
		screen.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
		screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		local panel = plate(screen, "LoadingCard", UDim2.new(.78, 0, 0, 108), UDim2.fromScale(.5,.52), ink)
		panel.AnchorPoint = Vector2.new(.5,.5)
		local limit = Instance.new("UISizeConstraint")
		limit.MaxSize, limit.Parent = Vector2.new(486,108), panel
		Instrument.edge(panel, steel, .12)
		plate(panel, "Stripe", UDim2.fromOffset(5,108), UDim2.fromOffset(0,0), brass)
		local heading = lettering(panel,"Title",title,UDim2.new(1,-42,0,49),UDim2.fromOffset(22,12),27)
		local detail = lettering(panel,"State",message,UDim2.new(1,-42,0,38),UDim2.fromOffset(22,60),16)
		detail.TextColor3 = cyan
		screen.Parent = playerGui
		return function(ready: boolean, nextTitle: string, phase: string)
			screen.Enabled = not ready
			if not ready then heading.Text, detail.Text = nextTitle, phase end
		end
	end

	function Instrument.vitals(parent: Frame)
		parent.BackgroundColor3,parent.BackgroundTransparency=ink,.10
		local spine=plate(parent,"Spine",UDim2.new(0,27,1,0),UDim2.fromOffset(0,0),Color3.fromRGB(52,69,60))
		local ridge=plate(spine,"RolledEdge",UDim2.new(0,2,1,-4),UDim2.fromOffset(24,2),steel)
		ridge.BackgroundTransparency=.25
		Instrument.punch(spine,"health",UDim2.new(.5,-1,0,13),20,cyan)
		Instrument.punch(spine,"ration",UDim2.new(.5,-1,0,38),18,brass)
		local shading=Instance.new("UIGradient")
		shading.Color=ColorSequence.new(Color3.fromRGB(240,251,238),Color3.fromRGB(182,201,183))
		shading.Rotation,shading.Parent=90,parent
	end

	function Instrument.dial(parent: Frame): Frame
		local face = plate(parent,"Dial",UDim2.fromOffset(42,42),UDim2.fromOffset(4,4),ink)
		local rim = Instance.new("UICorner")
		rim.CornerRadius, rim.Parent = UDim.new(1,0), face
		Instrument.edge(face,steel,.15)
		-- Nine daylight divisions and three night divisions represent the world cycle.
		for tick = 0,11 do
			local angle = math.rad(30*tick-90)
			local mark = plate(face,"Tick",UDim2.fromOffset(2,4),
				UDim2.fromOffset(21 + 17*math.cos(angle),21 + 17*math.sin(angle)), if tick < 9 then brass else cyan)
			mark.AnchorPoint, mark.Rotation = Vector2.new(.5,.5), 30*tick
		end
		local hand = plate(face,"Pointer",UDim2.fromOffset(2,28),UDim2.fromScale(.5,.5),ink)
		hand.BackgroundTransparency, hand.AnchorPoint = 1, Vector2.new(.5,.5)
		plate(hand,"Needle",UDim2.fromOffset(2,14),UDim2.fromOffset(0,0),bone)
		return hand
	end

	function Instrument.band(parent: GuiObject, name: string, size: UDim2, pos: UDim2): TextLabel
		local band = lettering(parent,name,"",size,pos,14)
		band.TextXAlignment = Enum.TextXAlignment.Center
		band.BackgroundColor3, band.BackgroundTransparency = ink, 0
		Instrument.edge(band,steel,.32)
		band.Visible = false
		return band
	end

	function Instrument.sheet(panel: Frame)
        local art = script.Parent:FindFirstChild("art")
        local frames = if art then art:FindFirstChild("ConsoleFrame") else nil
        local original = if frames then frames:FindFirstChild("CASING-01") else nil
        if original and original:IsA("ImageLabel") then
            local skin = original:Clone()
            skin.Name = "FieldCase"
            skin.ScaleType = Enum.ScaleType.Slice
            skin.SliceCenter = Rect.new(40, 51, 112, 130)
            skin.BackgroundTransparency, skin.ZIndex = 1, 0
            skin.Size, skin.Parent = UDim2.fromScale(1, 1), panel
            skin.Visible = false
            original:GetPropertyChangedSignal("ImageContent"):Connect(function() skin.ImageContent = original.ImageContent end)
        end
		plate(panel,"BrassEdge",UDim2.new(0,58,0,3),UDim2.fromOffset(0,0),brass)
		plate(panel,"Seam",UDim2.new(1,-24,0,1),UDim2.fromOffset(12,51),steel)
	end

	function Instrument.paperRow(frame: TextLabel)
		frame.BackgroundColor3, frame.BackgroundTransparency = Color3.fromRGB(238,229,205), 0
		frame.TextColor3, frame.TextXAlignment = Color3.fromRGB(35,48,40), Enum.TextXAlignment.Left
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft, pad.PaddingRight = UDim.new(0,12), UDim.new(0,12)
		pad.PaddingTop, pad.PaddingBottom = UDim.new(0,5), UDim.new(0,5)
		pad.Parent = frame
		frame.AutomaticSize = Enum.AutomaticSize.Y
	end

	return table.freeze(Instrument)
end)()
local entryDisplay = Instrument.startup(playerGui, tx("ui.start.survive.the.ruins"), tx("ui.load.preparing.world"))
local remotes = ReplicatedStorage:WaitForChild("CoreRemotes")
local sync = remotes:WaitForChild("StateSync") :: RemoteEvent
local command = remotes:WaitForChild("Command") :: RemoteEvent
local result = remotes:WaitForChild("CommandResult") :: RemoteEvent
local fixtures = ReplicatedStorage:FindFirstChild("Proto08Fixture")
local preview = if fixtures then fixtures:WaitForChild("Exchange") :: RemoteEvent else nil
local gameplayView = if not preview then remotes:WaitForChild("GameplayView") :: RemoteEvent else nil
local world = Workspace:WaitForChild("WorldView")
local projection: View? = nil
local meterSource: View? = nil
local latestViewRevision = 0
local missingRevision: number? = nil
local function worldUnavailable(): boolean
	local phase = world:GetAttribute("Phase")
	return phase == "LOAD_FAILED" or phase == "PAUSED_STORAGE" or phase == "SESSION_LOST"
end
local function authorityUnavailable(): boolean
	return missingRevision ~= nil or worldUnavailable()
end

local palette = {
	ink = Color3.fromRGB(20, 31, 28),
	panel = Color3.fromRGB(34, 48, 44),
	control = Color3.fromRGB(49, 68, 59),
	paper = Color3.fromRGB(241, 240, 222),
	muted = Color3.fromRGB(180, 198, 181),
	green = Color3.fromRGB(156, 213, 187),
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
	round(frame, 2)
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
	node.TextWrapped = true
	node.Parent = parent
	round(node, 3)
	Instrument.edge(node, palette.muted, .68)
	return node
end

local gui = Instance.new("ScreenGui")
gui.Name = "SurvivalHUD"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.Parent = playerGui
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
local cue = Instance.new("BindableEvent")
cue.Name, cue.Parent = "Content05CommandCue", gui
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

local status = box(gui, "Vitals", UDim2.fromOffset(193, 67), UDim2.fromOffset(12, 8))
Instrument.vitals(status)
local hp = label(status, "HP", tx("ui.common.hp.2"), UDim2.new(1, -45, 0, 19), UDim2.fromOffset(37, 0))
local hunger = label(status, "Hunger", tx("ui.common.hunger.2"), UDim2.new(1, -45, 0, 18), UDim2.fromOffset(37, 27))
local armorBand = Instrument.band(status, "Armor", UDim2.new(1,0,0,26), UDim2.new(0,0,1,4))
hp.TextColor3, hunger.TextColor3 = palette.green, palette.amber
hp.TextXAlignment, hunger.TextXAlignment = Enum.TextXAlignment.Left, Enum.TextXAlignment.Left
for _,reading in {hp,hunger} do
	reading.TextScaled=true
	local constraint=Instance.new("UITextSizeConstraint")
	constraint.MinTextSize,constraint.MaxTextSize,constraint.Parent=13,16,reading
end
local reload = button(gui, "Reload", "", UDim2.fromOffset(103, 44), UDim2.new(1, -12, 0, 82))
reload.AnchorPoint, reload.Visible = Vector2.new(1, 0), false
local clock = box(gui, "Clock", UDim2.fromOffset(136, 67), UDim2.new(1, -12, 0, 8))
clock.AnchorPoint = Vector2.new(1, 0)
clock.BackgroundColor3,clock.BackgroundTransparency=palette.ink,.16
local clockHand = Instrument.dial(clock)
local day = label(clock, "Day", tx("ui.common.connecting"), UDim2.new(1,-56,.48,0), UDim2.fromOffset(53, 3))
day.Font = Enum.Font.GothamBold
local phase = label(clock, "Phase", "—", UDim2.new(1,-56,.44,0), UDim2.new(0,53,.50,0))
phase.TextColor3, phase.TextSize = palette.paper, 14
day.TextWrapped, phase.TextWrapped = true, true
phase.TextScaled=true
do
	local size=Instance.new("UITextSizeConstraint")
	size.MinTextSize,size.MaxTextSize,size.Parent=12,14,phase
end

local bar = box(gui, "Quickslots", UDim2.fromOffset(252, 56), UDim2.new(0.5, 0, 1, -12))
bar.AnchorPoint = Vector2.new(0.5, 1)
local weaponBand = Instrument.band(bar, "WeaponReadout", UDim2.fromOffset(282,40), UDim2.new(.5,0,0,-3))
weaponBand.AnchorPoint = Vector2.new(.5,1)
Instrument.weaponBand(weaponBand)
bar.BackgroundTransparency = 1
-- The belt webbing is visible only between item wells. Its ends leave the world exposed.
box(bar,"Webbing",UDim2.new(1,-8,0,5),UDim2.new(0,4,.79,-2)).BackgroundColor3 = Color3.fromRGB(75,80,65)
local slots: { TextButton } = {}
local action = button(gui, "Action", tx("ui.common.attack"), UDim2.fromOffset(103, 54), UDim2.new(1, -14, 1, -110))
action.AnchorPoint = Vector2.new(1, 1)
action.BackgroundColor3 = palette.amber
action.TextColor3 = palette.ink
local interact = button(gui, "Interact", "", UDim2.fromOffset(103, 48), UDim2.new(1, -14, 1, -170))
interact.AnchorPoint, interact.Visible = Vector2.new(1, 1), false
local notice = label(gui, "Notice", "", UDim2.new(0.8, 0, 0, 34), UDim2.new(0.5, 0, 1, -118))
notice.AnchorPoint = Vector2.new(0.5, 1)
notice.TextWrapped, notice.BackgroundColor3 = true, palette.ink
notice.BackgroundTransparency = 1
notice.TextColor3 = palette.paper
local toolbar = box(gui, "Tools", UDim2.fromOffset(242, 50), UDim2.fromOffset(12, 82))
local openBag = button(toolbar, "Bag", tx("ui.common.bag"), UDim2.fromOffset(65, 44), UDim2.fromOffset(3, 3))
local openFacilities =
	button(toolbar, "Facilities", tx("ui.common.workshop.2"), UDim2.fromOffset(93, 44), UDim2.fromOffset(72, 3))

local openMenu = button(toolbar, "Menu", tx("ui.common.menu"), UDim2.fromOffset(70, 44), UDim2.fromOffset(169, 3))
toolbar.BackgroundTransparency=1
Instrument.navKey(openBag,"bag","I")
Instrument.navKey(openFacilities,"workshop","F")
Instrument.navKey(openMenu,"menu","M")
Instrument.thumb(action,true)
Instrument.thumb(interact,false)
Instrument.thumbGlyph(action,"attack")
Instrument.thumbGlyph(interact,"use")
Instrument.keycap(reload,"reload",true)
local function arrangeHud()
	local width,height=gui.AbsoluteSize.X,gui.AbsoluteSize.Y
	local m=Dials.measure(width,height)
	-- The desktop strap sits above the belt line. Thumb and movement zones stay clear on landscape phones.
	local touch=Input.TouchEnabled
	local topVitals=m.compact or touch
	status.AnchorPoint=if topVitals then Vector2.zero else Vector2.new(0,1)
	status.Size=UDim2.fromOffset(m.status,53)
	status.Position=if topVitals then UDim2.fromOffset(m.margin,6) else UDim2.new(0,m.margin,1,-m.bottom)
	armorBand.Position=if topVitals then UDim2.new(0,0,1,3) else UDim2.fromOffset(0,-29)
	local clockWidth=m.clock+(if m.compact then math.clamp(width-320,0,16) else 0)
	clock.Size,clock.AnchorPoint=UDim2.fromOffset(clockWidth,50),Vector2.zero
	clock.Position=UDim2.fromOffset(if topVitals then m.margin+m.status+4 else m.margin,6)
	local iconsOnly=m.compact
	local sizes=if iconsOnly then {46,46,46} else {108,136,112}
	local navWidth=sizes[1]+sizes[2]+sizes[3]+6
	toolbar.Size,toolbar.AnchorPoint=UDim2.fromOffset(navWidth,46),Vector2.new(1,0)
	local instrumentsWidth=if topVitals then m.status+clockWidth+4 else clockWidth
	local secondRow=m.margin*2+instrumentsWidth+navWidth+6>width
	toolbar.Position=UDim2.new(1,-m.margin,0,if secondRow then 60 else 6)
	local left=0
	for i,key in {openBag,openFacilities,openMenu} do
		key.Size,key.Position=UDim2.fromOffset(sizes[i],46),UDim2.fromOffset(left,0)
		local glyph=key:FindFirstChild("Glyph") :: Frame
		local text=key:FindFirstChild("Legend") :: TextLabel
		local shortcut=key:FindFirstChild("Shortcut") :: TextLabel
		glyph.Position=if iconsOnly then UDim2.fromScale(.5,.5) else UDim2.new(0,22,.5,0)
		key:SetAttribute("IconOnly",iconsOnly)
		text.Visible,shortcut.Visible=not iconsOnly,not touch
		text.AnchorPoint=if iconsOnly then Vector2.new(1,0) else Vector2.zero
		text.Size=if iconsOnly then UDim2.fromOffset(112,34) else UDim2.new(1,-45,1,-2)
		text.Position=if iconsOnly then UDim2.new(1,0,1,3) else UDim2.fromOffset(41,1)
		text.BackgroundTransparency=if iconsOnly then .05 else 1
		text.BackgroundColor3=palette.ink
		text.TextXAlignment=if iconsOnly then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
		left+=sizes[i]+3
	end
	bar.Size,bar.AnchorPoint=UDim2.fromOffset(m.tray,m.trayHeight),Vector2.new(.5,1)
	bar.Position=UDim2.new(.5,0,1,-m.bottom)
	for index,slot in slots do
		slot.Size=UDim2.fromOffset(m.slot,m.trayHeight-12)
		slot.Position=UDim2.fromOffset(10+(index-1)*(m.slot+5),6)
	end
	local below=UDim2.new(.5,m.tray/2,1,-m.bottom-m.trayHeight-4)
	reload.Size=UDim2.fromOffset(if m.compact then 67 else 84,46)
	reload.AnchorPoint=Vector2.new(1,1)
	local reloadWidth=if reload.Visible then reload.Size.X.Offset+4 else 0
	weaponBand.Size,weaponBand.Position=UDim2.fromOffset(m.tray-reloadWidth,46),UDim2.fromOffset(0,-4)
	weaponBand.AnchorPoint=Vector2.new(0,1)
	reload.Position=below
	local primary=if touch then 64 else 52
	local secondary=if touch then 52 else 46
	local floor=if touch then 104 elseif m.compact then 80 else 70
	if touch then
		local controls=playerGui:FindFirstChild("TouchGui")
		local jump=if controls then controls:FindFirstChild("JumpButton",true) else nil
		if jump and jump:IsA("GuiObject") and jump.Visible and jump.AbsoluteSize.Y>0 then
			local clearance=gui.AbsolutePosition.Y+height-jump.AbsolutePosition.Y+12
			if clearance>0 and clearance<height*.55 then floor=math.max(floor,clearance) end
		end
	end
	local attackLegend=action:FindFirstChild("Legend") :: TextLabel
	local useLegend=interact:FindFirstChild("Legend") :: TextLabel
	attackLegend.Visible=not touch or preview~=nil
	for _,legend in {attackLegend,useLegend} do
		legend.AnchorPoint=if touch then Vector2.new(1,.5) else Vector2.new(.5,0)
		legend.Position=if touch then UDim2.new(0,-4,.5,0) else UDim2.new(.5,0,1,2)
		legend.Size=if touch then UDim2.fromOffset(94,32) else UDim2.new(1,10,0,27)
		legend.TextXAlignment=if touch then Enum.TextXAlignment.Right else Enum.TextXAlignment.Center
	end
	action.Size,action.Position=UDim2.fromOffset(primary,primary),UDim2.new(1,-m.margin-4,1,-floor)
	interact.Size=UDim2.fromOffset(secondary,secondary)
	interact.Position=if width<540 then UDim2.new(1,-m.margin-8,1,-floor-primary-12)
		else UDim2.new(1,-m.margin-primary-14,1,-floor-(if touch then 18 else 0))
	notice.Size=UDim2.new(0,math.min(440,math.max(180,width-240)),0,34)
	notice.Position=UDim2.new(.5,0,1,-m.bottom-m.trayHeight-54)
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(arrangeHud)
reload:GetPropertyChangedSignal("Visible"):Connect(arrangeHud)
Input:GetPropertyChangedSignal("TouchEnabled"):Connect(arrangeHud)
do
	local function watchJump(candidate: Instance)
		if candidate.Name~="JumpButton" or not candidate:IsA("GuiObject") then return end
		local touchGui=playerGui:FindFirstChild("TouchGui")
		if not touchGui or not candidate:IsDescendantOf(touchGui) then return end
		for _,property in {"AbsolutePosition","AbsoluteSize","Visible"} do
			candidate:GetPropertyChangedSignal(property):Connect(arrangeHud)
		end
		arrangeHud()
	end
	playerGui.DescendantAdded:Connect(watchJump)
	local touchGui=playerGui:FindFirstChild("TouchGui")
	local jump=if touchGui then touchGui:FindFirstChild("JumpButton",true) else nil
	if jump then watchJump(jump) end
end
arrangeHud()
if preview then
	local badge =
		label(gui, "FixtureIndicator", tx("ui.common.simulated.controls"), UDim2.fromOffset(126, 26), UDim2.fromOffset(12, 133))
	badge.BackgroundColor3, badge.BackgroundTransparency = palette.ink, 0.12
	badge.TextColor3, badge.TextSize = palette.amber, 12
	round(badge, 6)
end

local recoveryShade = box(gui,"RecoveryShade",UDim2.fromScale(1,1),UDim2.fromOffset(0,0))
recoveryShade.Visible, recoveryShade.Active, recoveryShade.ZIndex = false, false, 4
recoveryShade.BackgroundColor3, recoveryShade.BackgroundTransparency = Color3.fromRGB(12,19,18), .1
do
	local fade=Instance.new("UIGradient")
	fade.Transparency=NumberSequence.new({NumberSequenceKeypoint.new(0,1),NumberSequenceKeypoint.new(.55,.48),NumberSequenceKeypoint.new(1,.05)})
	fade.Rotation,fade.Parent=90,recoveryShade
end
local panel = box(gui, "Panel", UDim2.new(1, -24, 1, -20), UDim2.fromScale(0.5, 0.50))
panel.AnchorPoint, panel.Visible, panel.Active = Vector2.new(0.5, 0.5), false, true
panel.BackgroundColor3 = palette.panel
Instrument.sheet(panel)
local outline = Instance.new("UIStroke")
outline.Color, outline.Transparency, outline.Thickness, outline.Parent = palette.green, .55, 1, panel
local bounds = Instance.new("UISizeConstraint")
bounds.MaxSize = Vector2.new(880, 640)
bounds.Parent = panel
local title = label(panel, "Title", "", UDim2.new(1, -202, 0, 50), UDim2.fromOffset(14, 0))
title.TextXAlignment, title.TextSize, title.Font, title.TextWrapped = Enum.TextXAlignment.Left, 20, Enum.Font.GothamBold, true
local close = button(panel, "Close", tx("ui.common.close"), UDim2.fromOffset(88, 44), UDim2.new(1, -94, 0, 4))
local back = button(panel, "Back", tx("ui.common.back"), UDim2.fromOffset(88, 44), UDim2.new(1, -187, 0, 4))
panel.ZIndex = 5
notice.ZIndex = 6
local list = Instance.new("ScrollingFrame")
list.Name = "Rows"
list.BackgroundTransparency = 1
list.Position = UDim2.fromOffset(12, 56)
list.Size = UDim2.new(1, -24, 1, -66)
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.CanvasSize = UDim2.fromOffset(0, 0)
list.ScrollBarThickness = 4
list.ScrollBarImageColor3 = palette.green
list.Parent = panel
local menuGrid = Instance.new("UIGridLayout")
menuGrid.CellPadding = UDim2.fromOffset(6, 6)
menuGrid.SortOrder = Enum.SortOrder.LayoutOrder
local stack = Instance.new("UIListLayout")
stack.Padding = UDim.new(0, 6)
stack.SortOrder = Enum.SortOrder.LayoutOrder
stack.Parent = list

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
local unavailableSnapshot: Protocol.FullSync? = nil
local function activeSnapshot(): boolean
	local current = ClientState.read()
	return current ~= nil and current ~= unavailableSnapshot and not authorityUnavailable() and current.fullSnapshot.runStatus == "ACTIVE"
		and world:GetAttribute("Phase") == "ACTIVE"
end

-- Only a correlated claim reply can report the quantities the router actually transferred.
local lastClaim: {runId: string?, nonce: string?, stationId: string, jobId: string, seq: number, accepted: number?, remaining: number?, full: boolean}? = nil
local snapshotNeeded = true
local requests = ClientCommands.new(function()
		return if authorityUnavailable() then nil else ClientState.read()
	end, function(request)
	if preview and request.command ~= "Inventory.SelectQuickslot" then
		preview:FireServer("command", request)
	else
		command:FireServer(request)
	end
end, function(code)
	if code == "STALE_SESSION" or code == "STALE_RUN" or code == "STALE_REQUEST" then
		snapshotNeeded = true
	end
	message(tx("error." .. code))
end, os.clock, function(commandName, payload, reply)
	local receipt = reply.result
	if commandName=="Craft.Claim" then
		local previous=lastClaim
		local accepted=if reply.ok and receipt then receipt.acceptedQuantity else nil
		local remaining=if reply.ok and receipt then receipt.remainingQuantity else nil
		local full=not reply.ok and reply.code=="INVENTORY_FULL"
		if (full or (accepted~=nil and remaining~=nil)) and type(payload.stationId)=="string" and type(payload.jobId)=="string"
			and reply.seq and (not previous or previous.runId~=reply.runId or previous.nonce~=reply.sessionNonce or reply.seq>previous.seq) then
			lastClaim={runId=reply.runId,nonce=reply.sessionNonce,stationId=payload.stationId,jobId=payload.jobId,
				seq=reply.seq,accepted=accepted,remaining=remaining,full=full}
			if accepted~=nil and remaining~=nil then
				message(tx("ui.crafting.claimResult",{accepted=accepted,remaining=remaining}))
			end
		end
	end
	cue:Fire(commandName, payload, reply.ok, reply.code, projection ~= nil and projection.weapon ~= nil, if receipt then receipt.acceptedQuantity else nil)
end)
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

type Sheet = "Bag" | "Loot" | "Facilities" | "Death" | "Menu" | "Map" | "Records" | "Milestones" | "Shop" | "Settings" | "Collect" | "Destination" | "Recipes"
local page: Sheet? = nil
local confirmReset = false
local recovery = { identity = "", pending = false, failed = false, asked = false }
local useItem: string? = nil
local placement: Projection.Build? = nil
local ghost: Part? = nil
local rejectedPlacement: string? = nil
local placementPoint: Vector3? = nil
local placementPending, placementBlocked = false, false
local placementGeneration = 0
local buildModel: Model? = nil
local ghostParts: {BasePart} = {}
local rotation = 0
local gridX, gridZ = 0, 0
local function rootPart(): BasePart?
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	return if humanoid then humanoid.RootPart else nil
end

local function stopHold()
	heldInput = nil
	hold.release()
end
local function clearPreview()
	placementGeneration += 1
	placement, rejectedPlacement, placementPoint = nil, nil, nil
	placementPending, placementBlocked = false, false
	if buildModel then buildModel:Destroy() buildModel = nil end
	table.clear(ghostParts)
	if ghost then
		ghost:Destroy()
		ghost = nil
	end
end
local function selectSlot(index: number)
	if page then return end
	if placement then clearPreview() end
	if activeSnapshot() then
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
	cell.TextWrapped, cell.TextSize = true, 12
	cell.Activated:Connect(function()
		selectSlot(index)
	end)
	Instrument.socket(cell)
	slots[index] = cell
end
arrangeHud()

local phaseLabels: { [string]: string } = {
	AWAITING_AUTHORITY = "ui.common.synchronizing",
	LOADING = "ui.common.loading",
	LOAD_FAILED = "ui.common.load.failed",
	PAUSED_STORAGE = "error.STORAGE_UNAVAILABLE",
	SAVING_TRANSITION = "ui.common.saving",
	SESSION_LOST = "ui.common.session.disconnected",
	DEAD_PENDING = "ui.common.run.ended",
	CLOSING = "ui.common.closing",
}
local function meter(y: number, color: Color3)
	local rail = box(status, "Track", UDim2.new(1, -48, 0, 6), UDim2.fromOffset(37, y-5))
	rail.BackgroundColor3 = palette.control
	local fill = box(rail, "Fill", UDim2.fromScale(0, 1), UDim2.fromOffset(0, 0))
	fill.BackgroundColor3 = color
	for segment=1,7 do
		local mark=box(rail,"Division",UDim2.fromOffset(1,6),UDim2.fromScale(segment/8,0))
		mark.BackgroundColor3,mark.ZIndex=palette.ink,2
	end
	return fill
end
local hpFill, hungerFill = meter(26, palette.green), meter(52, palette.amber)
local function selectedMap(): Model?
	local selected = Workspace:GetAttribute("ActiveMapName")
	for _, name in { if type(selected) == "string" then selected else "", "RuinsDistrict", "DEV-PROTO-07" } do
		local candidate = if name ~= "" then Workspace:FindFirstChild(name) else nil
		if candidate and candidate:IsA("Model") and candidate:FindFirstChild("Buildings") then return candidate end
	end
	return nil
end

local function artIn(parent: GuiObject, id: string, size: UDim2, position: UDim2, modelOnly: boolean?, fallback: boolean?): boolean
	local art = script.Parent:FindFirstChild("art")
	if not art then return false end
	local family = art:FindFirstChild("FieldPlates")
	if family and not fallback then
		local plate = family:FindFirstChild(id, true)
		local page = if plate then plate.Parent else nil
		if plate and plate:IsA("ImageLabel") and page and page:GetAttribute("Ready") ~= false then
			local tile = plate:Clone()
			tile.Name, tile.Size, tile.Position = "Art", size, position
			tile.BackgroundTransparency, tile.ScaleType = 1, Enum.ScaleType.Fit
			tile:SetAttribute("ContentId",id)
			tile:SetAttribute("IconFamily","FieldPlate03")
			tile:SetAttribute("RenderPath",if plate:FindFirstChild("CSource") then "C_ModelRender" else "CatalogModelRender")
			tile.Visible, tile.Parent = true, parent
			local function bindPlate()
				tile.ImageRectOffset,tile.ImageRectSize=plate.ImageRectOffset,plate.ImageRectSize
				tile.ImageContent=plate.ImageContent
				tile:SetAttribute("DisplayMode",page:GetAttribute("DisplayMode"))
				tile:SetAttribute("TilePixels",page:GetAttribute("TilePixels"))
				local markup=plate:GetAttribute("FieldMarkup")
				if type(markup)~="string" then return end
				-- Shape the full mosaic at a readable reference font size, then scale
				-- its complete canvas. TextScaled alone stops at Roblox's font floor.
				local raster=Instance.new("TextLabel")
				raster.Name,raster.RichText,raster.Text="FieldRaster",true,markup
				raster.BackgroundTransparency,raster.TextTransparency=1,tile.ImageTransparency
				raster.Font,raster.TextSize,raster.TextWrapped=Enum.Font.Code,24,false
				raster.TextXAlignment,raster.TextYAlignment=Enum.TextXAlignment.Center,Enum.TextYAlignment.Center
				raster.AnchorPoint,raster.Position=Vector2.new(.5,.5),UDim2.fromScale(.5,.5)
				raster.Size=UDim2.fromOffset(504,468)
				raster.ClipsDescendants,tile.ClipsDescendants=true,true
				local scale=Instance.new("UIScale")
				scale.Scale,scale.Parent=1,raster
				raster.Parent=tile
				local function fit()
					local edge=math.min(tile.AbsoluteSize.X,tile.AbsoluteSize.Y)
					if edge>0 then scale.Scale=edge/504 end
				end
				tile:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
				fit()
				tile:GetPropertyChangedSignal("ImageTransparency"):Connect(function()
					raster.TextTransparency=tile.ImageTransparency
				end)
			end
			if page:GetAttribute("Ready") == true then
				bindPlate()
			else
				local ready: RBXScriptConnection?
				ready = page:GetAttributeChangedSignal("Ready"):Connect(function()
					if ready then ready:Disconnect() end
					if not tile.Parent then return end
					if page:GetAttribute("Ready") then
						bindPlate()
					else
						tile:Destroy()
						if parent.Parent then artIn(parent,id,size,position,true,true) end
					end
				end)
				tile.Destroying:Once(function() if ready then ready:Disconnect() end end)
				page:SetAttribute("Wanted",true)
			end
			return true
		end
	end
	local icons = art:FindFirstChild("Icons")
	local products = art:FindFirstChild("ProductIcons")
	local icon = if not family and products and products:GetAttribute("Ready") then products:FindFirstChild(id) else nil
	if not family and not icon and not modelOnly and icons and icons:GetAttribute("Ready") then icon = icons:FindFirstChild(id) end
	if icon and icon:IsA("ImageLabel") then
		local tile = icon:Clone()
		tile.Name, tile.Size, tile.Position = "Art", size, position
		tile:SetAttribute("RenderPath", if icon.Parent == products then "C_ModelRender" else "CatalogAtlas")
		tile.BackgroundTransparency, tile.Visible, tile.Parent = 1, true, parent
		return true
	end
	local catalog = art:FindFirstChild("Catalog")
	local original = if catalog then catalog:FindFirstChild(id) else nil
	if not original or not original:IsA("Model") then return false end
	local viewport = Instance.new("ViewportFrame")
	viewport.Name, viewport.Size, viewport.Position = "Art", size, position
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(178, 182, 170)
	viewport.LightColor = Color3.fromRGB(255, 241, 209)
	viewport.LightDirection = Vector3.new(-1, -1.4, -.8)
	local copy = original:Clone()
	copy.Parent = viewport
	local camera = Instance.new("Camera")
	camera.FieldOfView = 36
	camera.Parent = viewport
	local function aim(model: Model)
		local transform, extent = model:GetBoundingBox()
		local distance = math.max(.1, extent.Magnitude * .53 / math.tan(math.rad(18)))
		camera.CFrame = CFrame.lookAt(transform.Position + Vector3.new(.45, .45, .78).Unit * distance, transform.Position)
	end
	aim(copy)
	viewport.CurrentCamera, viewport.Parent = camera, parent
	if modelOnly then
		local acquire = art:FindFirstChild("AcquireVisual")
		if acquire and acquire:IsA("BindableFunction") then
			task.spawn(function()
				local ok, visual = pcall(function() return acquire:Invoke(id, 1) end)
				if not ok or typeof(visual) ~= "Instance" or not visual:IsA("Model") then return end
				if not viewport.Parent then visual:Destroy() return end
				visual.Parent = viewport
				aim(visual)
				copy:Destroy()
				viewport:SetAttribute("RenderPath", visual:GetAttribute("RenderPath"))
			end)
		end
	end
	return true
end
local artSlots: {[number]: string} = {}
local function showHud()
	local current = ClientState.read()
	local unavailable = authorityUnavailable()
	if unavailable then unavailableSnapshot = current end
	local full = if not unavailable and current and current ~= unavailableSnapshot then current.fullSnapshot else nil
	if full then unavailableSnapshot = nil end
	local data = if full then projection else nil
	-- Each gauge is calibrated to 100. Compact faces keep its value beside the
	-- translated condition; the full-size face also prints the instrument's range.
	local compact=gui.AbsoluteSize.X<850 or gui.AbsoluteSize.Y<545
	local function vital(key: string, value: number): string
		local reading=formatNumber(math.ceil(value))
		return tx(key).."  "..reading..(if compact then "" else " / "..formatNumber(100))
	end
	hp.Text=if full then vital("ui.hud.health",full.hp) else tx("ui.common.hp.2")
	if full then
		local key=if full.hunger<=0 then "ui.common.starving" elseif full.hunger<=10 then "ui.common.very.hungry" elseif full.hunger<=30 then "ui.common.hungry" else "ui.common.hunger"
		hunger.Text=vital(key,full.hunger)
	else
		hunger.Text=tx("ui.common.hunger.2")
	end
	hpFill.Size = UDim2.fromScale(if full then math.clamp(full.hp / 100, 0, 1) else 0, 1)
	hungerFill.Size = UDim2.fromScale(if full then math.clamp(full.hunger / 100, 0, 1) else 0, 1)
	hungerFill.BackgroundColor3 = if full and full.hunger <= 10 then palette.red else palette.amber
	local currentDay, period = world:GetAttribute("Day"), world:GetAttribute("Period")
	local activeSeconds, statusPhase = world:GetAttribute("ActiveSeconds"), world:GetAttribute("Phase")
	local knownTime = full ~= nil and type(activeSeconds) == "number" and type(currentDay) == "number" and (period == "DAY" or period == "NIGHT")
	clockHand.Visible = knownTime
	if type(activeSeconds) == "number" then clockHand.Rotation = (activeSeconds % 720) * .5 end
	day.Text = if knownTime and type(currentDay) == "number" then tx("ui.hud.day.value", {value=currentDay}) else tx("ui.common.connecting")
	local minutes = if type(activeSeconds) == "number" then math.floor(PresentationMath.clockHours(activeSeconds) * 60) % 1440 else nil
	phase.Text = if statusPhase == "ACTIVE" and knownTime and minutes
		then tx(if period == "NIGHT" then "ui.common.night" else "ui.common.day.2") .. "  " .. string.format("%02d:%02d", math.floor(minutes / 60), minutes % 60)
		else tx(phaseLabels[tostring(statusPhase)] or "status.IDLE")
	entryDisplay(full ~= nil and (statusPhase == "ACTIVE" or statusPhase == "DEAD_PENDING"),
		tx("ui.start.survive.the.ruins"), if statusPhase == "ACTIVE" then tx("ui.load.checking.the.previous.run") else phase.Text)
	local weapon = if data then data.weapon else nil
	local magazine=weaponBand:FindFirstChild("MagazineTrack") :: Frame
	magazine.Visible=weapon~=nil and weapon.capacity>0
	if weapon and weapon.capacity>0 then
		local load=magazine:FindFirstChild("Load") :: Frame
		load.Size=UDim2.fromScale(math.clamp(weapon.loaded/weapon.capacity,0,1),1)
		load.BackgroundColor3=if weapon.loaded==0 then palette.red else palette.amber
	end
	reload.Visible = weapon ~= nil and page == nil
	weaponBand.Visible = weapon ~= nil and page == nil
	if weapon then
		local detail = if data then data.weaponDetail else nil
		reload.Text = if detail and detail.reloading then tx("ui.common.reloading") else tx("ui.common.reload.loaded.capacity", {loaded=weapon.loaded, capacity=weapon.capacity})
		weaponBand.Text = if detail and detail.reserve ~= nil
			then tx("ui.hud.ammunition", {loaded=weapon.loaded, capacity=weapon.capacity, reserve=detail.reserve})
			else tx("ui.common.reload.loaded.capacity", {loaded=weapon.loaded, capacity=weapon.capacity})
		if data then
			for _, item in data.items do
				if item.id ~= weapon.id then continue end
				local cap = if data.durabilityCaps then data.durabilityCaps[item.id] else nil
				if item.durability ~= nil and cap and cap > 0 then
					weaponBand.Text ..= "\n" .. tx("ui.common.item.durability.value", {
						item=publicContentName(item.contentId or tr(item.name),tr(item.name)),
						value=formatNumber(item.durability) .. "/" .. formatNumber(cap),
					})
				end
				break
			end
		end
	end
	armorBand.Visible = false
	local hudItems: { [string]: Projection.Item } = {}
	if data then
		for _, item in data.items do
			hudItems[item.id] = item
		end
		for _, item in data.equipped do
			hudItems[item.id] = item
			if item.equipSlot == "ARMOR" then
				local cap = if data.durabilityCaps then data.durabilityCaps[item.id] else nil
				armorBand.Text = (publicContentName(item.contentId or tr(item.name),tr(item.name)))
					.. (if item.durability ~= nil and cap and cap > 0 then "   " .. formatNumber(math.round(100*item.durability/cap)) .. "%" else "")
				armorBand.Visible = page == nil
			end
		end
	end
	for index, cell in slots do
		local selected = full ~= nil and full.selectedSlot == index
		cell.BackgroundColor3 = if selected then Color3.fromRGB(79,67,44) else Color3.fromRGB(26,38,34)
		cell.BackgroundTransparency = if selected then .05 else .29
		local bezel = cell:FindFirstChildOfClass("UIStroke")
		if bezel then
			bezel.Color = if selected then palette.amber else palette.muted
			bezel.Transparency = if selected then .05 else .48
		end
		cell.TextColor3 = if selected then palette.amber else palette.paper
		local selector=cell:FindFirstChild("Selector") :: Frame
		selector.Visible=selected
		local ref = if data then data.quickslots[index] else nil
		local item = if ref then hudItems[ref] else nil
		if selected and not weapon and item and data and item.durability~=nil and page==nil then
			local cap=if data.durabilityCaps then data.durabilityCaps[item.id] else nil
			local id=Projection.itemContentId(item)
			weaponBand.Visible=true
			weaponBand.Text=tx("ui.common.item.durability.value",{
				item=publicContentName(id or tr(item.name),tr(item.name)),
				value=formatNumber(item.durability)..(if cap and cap>0 then " / "..formatNumber(cap) else ""),
			})
		end
		local fault=cell:FindFirstChild("Fault") :: Frame
		fault.Visible=item ~= nil and item.durability == 0
		local name = if item then item.name else nil
		local id = if item then Projection.itemContentId(item) else nil
		if artSlots[index] ~= id then
			local old = cell:FindFirstChild("Art")
			if old then old:Destroy() end
			artSlots[index] = if id and artIn(cell, id, UDim2.new(1,-8,1,-12), UDim2.fromOffset(4, 9)) then id else nil
		end
		local fallback=cell:FindFirstChild("FallbackName") :: TextLabel
		fallback.Text=if artSlots[index] then "" elseif id then publicContentName(id,name) elseif name then publicContentName(tr(name),nil) else ""
		local digit=cell:FindFirstChild("Index") :: TextLabel
		digit.TextColor3=if selected then palette.amber else palette.muted
		cell.TextYAlignment = if artSlots[index] then Enum.TextYAlignment.Top else Enum.TextYAlignment.Center
		cell.TextXAlignment = if artSlots[index] then Enum.TextXAlignment.Right else Enum.TextXAlignment.Center
		local count = cell:FindFirstChild("Count")
		if not count then
			count = label(cell, "Count", "", UDim2.new(1,-3,0,16), UDim2.new(0,0,1,-17))
			local badge = count :: TextLabel
			badge.TextXAlignment, badge.TextSize, badge.Font = Enum.TextXAlignment.Right, 12, Enum.Font.GothamBold
			badge.TextStrokeTransparency, badge.TextStrokeColor3 = .3, palette.ink
		end
		local badge = count :: TextLabel
		badge.Text = if item and item.durability == 0 then "×" elseif item and item.quantity > 1 then "×" .. formatNumber(item.quantity) else ""
		badge.TextColor3 = if item and item.durability == 0 then palette.red else palette.paper
		badge.ZIndex = 2
		local cap = if item and data and data.durabilityCaps then data.durabilityCaps[item.id] else nil
		local durability = cell:FindFirstChild("Durability")
		if cap and cap > 0 and item and item.durability then
			local gauge = if durability and durability:IsA("Frame") then durability else box(cell, "Durability", UDim2.fromOffset(0,2), UDim2.new(0,2,1,-3))
			gauge.ZIndex, gauge.BackgroundColor3 = 2, if item.durability <= 0 then palette.red else palette.amber
			gauge.Size = UDim2.new(math.clamp(item.durability/cap,0,1),0,0,2)
		elseif durability then durability:Destroy() end
		cell.Text = tostring(index) .. (if artSlots[index] then "" else "\n" .. (if id then publicContentName(id,name) elseif name then publicContentName(tr(name),nil) else "—"))
	end
end

gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(showHud)

local function row(text: string, key: string?, callback: (() -> ())?)
	local order = #list:GetChildren()
	if key and callback then
		local control = button(list, key, text, UDim2.new(1, -8, 0, 44), UDim2.fromOffset(0, 0))
		control.LayoutOrder = order
		control.TextWrapped = true
		control.AutomaticSize = Enum.AutomaticSize.Y
		if key == "NewRun" then
			control.BackgroundColor3, control.TextColor3 = Color3.fromRGB(117,54,41), palette.paper
		elseif key == "Claim" or key == "RunRecipe" then
			control.BackgroundColor3, control.TextColor3 = palette.amber, palette.ink
		end
        if page == "Bag" or page == "Recipes" or page == "Facilities" then
            local kind = ({Assign="assign", Equip="equip", Unequip="equip", Use="use", Drop="drop", RunRecipe="craft", Claim="claim"})[key]
            if kind then
                -- A full-height press cap must not participate in automatic row height.
                control.AutomaticSize = Enum.AutomaticSize.None
                control.Size = UDim2.new(1, -8, 0, 52)
                Instrument.keycap(control, kind, false)
            end
        end
		control.Activated:Connect(callback)
	else
		local line = label(list, "Detail", text, UDim2.new(1, -8, 0, 36), UDim2.fromOffset(0, 0))
		line.LayoutOrder, line.TextWrapped = order, true
		Instrument.paperRow(line)
	end
end
local setPage: (Sheet?) -> ()
local function heading(text: string)
	local header = box(list, "Section", UDim2.new(1, -8, 0, 31), UDim2.fromOffset(0, 0))
	header.LayoutOrder, header.BackgroundTransparency = #list:GetChildren() - 1, 1
	local accent = box(header, "Accent", UDim2.fromOffset(3, 16), UDim2.fromOffset(1, 8))
	accent.BackgroundColor3 = palette.amber
	local caption = label(header, "Caption", tx(text), UDim2.new(1, -17, 1, 0), UDim2.fromOffset(13, 0))
	caption.TextColor3, caption.TextXAlignment, caption.Font = palette.amber, Enum.TextXAlignment.Left, Enum.Font.GothamBold
end

local EquipmentSheetModel = require("./interface/EquipmentSheetModel")
local DetailPortrait = require("./art/DetailPortrait")

local function itemCard(item: Projection.Item, expanded: boolean?, equipped: boolean?)
	local id = Projection.itemContentId(item)
	local name = publicContentName(id or tr(item.name),tr(item.name))
	local hero = expanded == true
	local camera = Workspace.CurrentCamera
	local sideBySide = hero and gui.AbsoluteSize.X > 0 and (gui.AbsoluteSize.X < 780 or gui.AbsoluteSize.Y < 440)
	local showcase = hero and page == "Bag"
	local plateHeight = if sideBySide then (if showcase then math.clamp(math.floor(gui.AbsoluteSize.Y*.40),106,158) else 122)
		elseif showcase and camera then math.clamp(math.floor(camera.ViewportSize.Y*.43),220,322)
		elseif hero then 158 else 66
	local height = if sideBySide then plateHeight+12 elseif hero then plateHeight+66 else 78
	local frame = box(list, "Item", UDim2.new(1,-8,0,height), UDim2.fromOffset(0,0))
	frame.LayoutOrder = #list:GetChildren()-1
	frame.BackgroundColor3 = palette.panel
	local photoHeight = plateHeight
	local photoWidth = if sideBySide then UDim.new(.41,-8) elseif hero then UDim.new(1,-12) else UDim.new(0,70)
	local photo = box(frame, "EquipmentPortrait", UDim2.new(photoWidth,UDim.new(0,photoHeight)), UDim2.fromOffset(6,6))
	photo.BackgroundColor3 = Color3.fromRGB(48,61,53)
	if showcase then
		-- The inspection tag and the lit model have separate materials.
		-- Measurements and names stay legible even when only the compact image is available.
		frame.BackgroundColor3 = Color3.fromRGB(232,222,195)
		photo.BackgroundColor3 = Color3.fromRGB(77,89,78)
		local jawColor = Color3.fromRGB(178,184,152)
		for _, right in {false,true} do
			local x = if right then 1 else 0
			local inset = if right then -18 else 6
			local horizontal = box(photo,"InspectionJaw",UDim2.fromOffset(12,2),UDim2.new(x,inset,0,6))
			horizontal.BackgroundColor3 = jawColor
			local vertical = box(photo,"InspectionJaw",UDim2.fromOffset(2,12),UDim2.new(x,if right then -8 else 6,0,6))
			vertical.BackgroundColor3 = jawColor
		end
	end
	local light = Instance.new("UIGradient")
	light.Color = ColorSequence.new(Color3.fromRGB(227,234,227),Color3.fromRGB(103,125,108))
	light.Rotation, light.Parent = 110, photo
	if id then
		local edge = if hero then plateHeight-10 else 62
		local size=UDim2.fromOffset(edge,edge)
		local position=UDim2.new(.5,-math.floor(edge/2),.5,-math.floor(edge/2))
		if showcase then
			DetailPortrait.bind(photo,id,size,position,artIn)
		else
			artIn(photo,id,size,position)
		end
	end
	if equipped then
		local worn = label(photo,"Equipped","◆ " .. tx("ui.bag.equipped"),UDim2.new(.63,-4,0,22),UDim2.fromOffset(6,2))
		worn.TextSize, worn.TextColor3, worn.TextXAlignment = 13,palette.green,Enum.TextXAlignment.Left
		worn.TextWrapped,worn.ZIndex = true,photo.ZIndex+3
	end
	local quantity = label(photo,"Quantity","×" .. formatNumber(item.quantity),UDim2.new(0,60,0,23),UDim2.new(1,-63,1,-26))
	quantity.TextXAlignment, quantity.Font = Enum.TextXAlignment.Right,Enum.Font.GothamBold
	if showcase then
		quantity.TextSize,quantity.TextColor3,quantity.ZIndex=if sideBySide then 16 else 20,palette.paper,photo.ZIndex+2
		quantity.BackgroundColor3,quantity.BackgroundTransparency=palette.ink,.13
		quantity.TextXAlignment=Enum.TextXAlignment.Center
	end
	local x, y = if sideBySide then 7 elseif hero then 10 else 84, if sideBySide then 10 elseif hero then plateHeight+13 else 4
	local details = Instance.new("Frame")
	details.Name,details.BackgroundTransparency = "EquipmentDetails",1
	details.Position = UDim2.new(if sideBySide then .41 else 0,x,0,y)
	details.Size = UDim2.new(if sideBySide then .59 else 1,-x-8,0,0)
	details.AutomaticSize,details.Parent = Enum.AutomaticSize.Y,frame
	local layout = Instance.new("UIListLayout")
	layout.SortOrder,layout.Padding,layout.Parent = Enum.SortOrder.LayoutOrder,UDim.new(0,3),details
	local function fitDetails()
		frame.Size = UDim2.new(1,-8,0,math.max(height,y+layout.AbsoluteContentSize.Y+8))
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fitDetails)
	local title = label(details,"Name",name,UDim2.new(1,0,0,24),UDim2.fromOffset(0,0))
	title.AutomaticSize,title.TextSize,title.Font = Enum.AutomaticSize.Y,if showcase and not sideBySide then 24 elseif hero then 18 else 15,Enum.Font.GothamBold
	title.TextXAlignment,title.TextWrapped = Enum.TextXAlignment.Left,true
	if showcase then
		title.TextColor3 = Color3.fromRGB(32,43,37)
		local key = if equipped then "ui.bag.equipped" else "ui.bag.selected.gear"
		local stamp = label(details,"InspectionLabel",tx(key),UDim2.new(1,0,0,18),UDim2.fromOffset(0,0))
		stamp.LayoutOrder,stamp.TextXAlignment,stamp.Font = -1,Enum.TextXAlignment.Left,Enum.Font.GothamBold
		stamp.TextColor3,stamp.TextSize,stamp.TextWrapped = Color3.fromRGB(73,82,59),13,true
		stamp.AutomaticSize = Enum.AutomaticSize.Y
	end
	if item.durability == nil then return end
	local cap = if projection and projection.durabilityCaps then projection.durabilityCaps[item.id] else nil
	local text = tx("ui.repair.durability") .. "   " .. formatNumber(item.durability)
	if cap then text ..= "/" .. formatNumber(cap) end
	if item.durability == 0 then text = "×  " .. text end
	local condition = label(details,"Condition",text,UDim2.new(1,0,0,20),UDim2.fromOffset(0,0))
	condition.AutomaticSize,condition.LayoutOrder = Enum.AutomaticSize.Y,1
	condition.TextSize, condition.TextXAlignment, condition.TextWrapped = 14,Enum.TextXAlignment.Left,true
	condition.TextColor3 = if showcase then (if item.durability == 0 then Color3.fromRGB(138,48,35) else Color3.fromRGB(56,69,58))
		else (if item.durability == 0 then palette.red else palette.muted)
	local ratio = EquipmentSheetModel.ratio(item.durability,cap)
	if ratio then
		local rail = box(details,"Durability",UDim2.new(1,0,0,4),UDim2.fromOffset(0,0))
		rail.LayoutOrder = 2
		rail.BackgroundColor3 = palette.ink
		local fill = box(rail,"Remaining",UDim2.fromScale(ratio,1),UDim2.fromOffset(0,0))
		fill.BackgroundColor3 = if ratio <= .2 then palette.red elseif showcase then Color3.fromRGB(71,126,102) else palette.green
	end
end

local function changeRow(key: string, caption: string, value: string, callback: () -> ())
	local panelRow = button(list, key, "", UDim2.new(1, -8, 0, 48), UDim2.fromOffset(0, 0))
	panelRow.LayoutOrder = #list:GetChildren() - 1
	local left = label(panelRow, "Caption", caption, UDim2.new(.48, -16, 1, 0), UDim2.fromOffset(12, 0))
	left.TextWrapped, left.TextXAlignment = true, Enum.TextXAlignment.Left
	local right = label(panelRow, "Value", value .. "  ›", UDim2.new(.52, -12, 1, 0), UDim2.fromScale(.48, 0))
	right.TextWrapped, right.TextXAlignment, right.TextColor3 = true, Enum.TextXAlignment.Right, palette.green
	panelRow.Activated:Connect(callback)
end

local RecoveryRights = require("./interface/RecoveryRights")
local mapZoom = 1
local updateMapPosition: (() -> ())? = nil
local function mapPage(redraw: () -> ())
	local map = selectedMap()
	local active = Workspace:GetAttribute("ActiveMapName")
	if type(active) == "string" and (not map or map.Name ~= active) then map = nil end
	if not map then row(tx("ui.common.awaiting.map"), nil, nil) return end
	local terrain = map:FindFirstChild("Terrain")
	local ground = (if terrain then terrain:FindFirstChild("Ground") else nil) or map:FindFirstChild("Ground")
	if not ground or not ground:IsA("BasePart") then row(tx("ui.common.awaiting.map"), nil, nil) return end
	local formal = map:FindFirstChild("Gates") ~= nil
	local origin = ground.Position
	local span = math.max(ground.Size.X, ground.Size.Z)
	local width = math.max(150, list.AbsoluteSize.X - 8)
	local base = math.max(148, math.min(width - 12, list.AbsoluteSize.Y - 12, 430))
	local sideLegend = width - base >= 150 and base >= 185
	local holder = box(list, "MapCanvas", UDim2.new(1, -8, 0, base + 8), UDim2.fromOffset(0, 0))
	holder.LayoutOrder = #list:GetChildren() - 1
	local chart = Instance.new("Frame")
	chart.Name, chart.Size = "Map", UDim2.fromOffset(base, base)
	chart.AnchorPoint = Vector2.new(if sideLegend then 0 else .5, .5)
	chart.Position = if sideLegend then UDim2.fromOffset(4, base/2+4) else UDim2.fromScale(.5, .5)
	local border = Instance.new("UIStroke")
	border.Thickness, border.Color, border.Parent = 1, Color3.fromRGB(129,149,135), chart
	chart.ClipsDescendants, chart.BorderSizePixel = true, 0
	chart.BackgroundColor3, chart.Parent = Color3.fromRGB(59, 79, 69), holder
	local root = rootPart()
	local center = if mapZoom > 1 and root then root.Position else origin
	local size = span / mapZoom
	local function coord(x: number, z: number): UDim2
		return UDim2.fromScale((x - center.X) / size + .5, (z - center.Z) / size + .5)
	end
	local function patch(name: string, x: number, z: number, w: number, d: number, color: Color3, depth: number)
		local stamp = Instance.new("Frame")
		stamp.Name, stamp.AnchorPoint = name, Vector2.new(.5, .5)
		stamp.Position, stamp.Size = coord(x, z), UDim2.fromScale(w / size, d / size)
		stamp.BackgroundColor3, stamp.BorderSizePixel, stamp.ZIndex, stamp.Parent = color, 0, depth, chart
	end
	local function regionState(region: string): boolean?
		if region == "S" then return true end
		if region == "C" or region == "D" then return false end
		local status = world:GetAttribute("Region" .. region)
		if type(status) == "string" then return status == "OPEN" end
		local observed = map:GetAttribute("Region" .. region .. "Open")
		return if type(observed) == "boolean" then observed else nil
	end
	local function unlocked(region: string?): boolean
		return region == nil or regionState(region) == true
	end
	local function footprint(part: BasePart): (number, number)
		local x, z = part.CFrame.RightVector, part.CFrame.LookVector
		return math.abs(x.X) * part.Size.X + math.abs(z.X) * part.Size.Z,
			math.abs(x.Z) * part.Size.X + math.abs(z.Z) * part.Size.Z
	end
	local streets = map:FindFirstChild("Terrain") or map:FindFirstChild("Streets")
	if streets then
		for _, part in streets:GetChildren() do
			if part:IsA("BasePart") and (not formal or part.Name == "Road") then
				local w, d = footprint(part)
				patch("Road", part.Position.X, part.Position.Z, w, d, Color3.fromRGB(99, 110, 98), 1)
			end
		end
	end
	if formal then
		-- Show the full territorial outline, with no streets or sites revealed inside a locked district.
		local dim = {Color3.fromRGB(54,67,68), Color3.fromRGB(65,72,68), Color3.fromRGB(47,62,61), Color3.fromRGB(54,66,66)}
		for i, region in {"A","B","C","D"} do
			local sx, sz = if i % 2 == 1 then -1 else 1, if i < 3 then -1 else 1
			if not unlocked(region) then
				patch("Uncharted" .. region, origin.X+sx*span*.25, origin.Z+sz*span*.35, span*.5,span*.30,dim[i],2)
				patch("Uncharted" .. region, origin.X+sx*span*.35, origin.Z+sz*span*.10, span*.30,span*.20,dim[i],2)
			end
			-- The central square and four expansion zones share these boundary segments.
			local seam = Color3.fromRGB(106,123,112)
			patch("Boundary", origin.X, origin.Z+sz*span*.35, span*.004,span*.30,seam,3)
			patch("Boundary", origin.X+sx*span*.35, origin.Z, span*.30,span*.004,seam,3)
			patch("CentralBoundary", origin.X, origin.Z+sz*span*.2, span*.4,span*.004,seam,3)
			patch("CentralBoundary", origin.X+sx*span*.2, origin.Z, span*.004,span*.4,seam,3)
		end
	end
	local colors = { HOUSE = Color3.fromRGB(205, 207, 176), GROCERY = Color3.fromRGB(144, 207, 147),
		REPAIR_SHOP = Color3.fromRGB(233, 165, 113), WAREHOUSE = Color3.fromRGB(160, 167, 192),
		MEDICAL = Color3.fromRGB(245, 137, 136), POLICE = Color3.fromRGB(116, 187, 219) }
	local buildings = map:FindFirstChild("Buildings")
	if buildings then
		for _, model in buildings:GetChildren() do
			local floor = model:FindFirstChild("Floor", true)
			if floor and floor:IsA("BasePart") and unlocked(model:GetAttribute("RegionId")) then
				local w, d = footprint(floor)
				patch(model.Name, floor.Position.X, floor.Position.Z, w, d, colors[model:GetAttribute("BuildingType")] or palette.paper, 3)
			end
		end
	end
	local function tag(name: string, at: Vector3, text: string, color: Color3)
		local mark = label(chart, name, text, UDim2.fromOffset(38, 18), coord(at.X, at.Z))
		mark.AnchorPoint, mark.ZIndex = Vector2.new(.5,.5), 4
		mark.TextSize, mark.TextColor3, mark.Font = 13, color, Enum.Font.GothamBold
		mark.BackgroundTransparency, mark.BackgroundColor3 = .15, palette.ink
		round(mark, 3)
		return mark
	end
	local startArea = map:FindFirstChild("Start")
	local spawn = map:FindFirstChild("PlayerSpawn") or (if startArea then startArea:FindFirstChild("PlayerSpawn") else nil)
	if spawn and spawn:IsA("SpawnLocation") then
		local pin = tag("PlayerSpawn", spawn.Position, tx("ui.map.s.2"), palette.paper)
		pin.AnchorPoint = Vector2.new(.5, 1)
	end
	local gates = map:FindFirstChild("Gates")
	if gates then
		for i, region in {"A","B","C","D"} do
			local sx, sz = if i%2 == 1 then -1 else 1, if i<3 then -1 else 1
			local anchor = origin + Vector3.new(sx*span*.3,0,sz*span*.3)
			tag("District" .. region, anchor, region, if unlocked(region) then palette.green else palette.amber)
			local gate = gates:FindFirstChild(region)
			if gate and gate:IsA("BasePart") then
				local pin = box(chart, "Gate" .. region, UDim2.fromOffset(7,5), coord(gate.Position.X,gate.Position.Z))
				pin.AnchorPoint, pin.ZIndex = Vector2.new(.5,.5), 4
				pin.BackgroundColor3 = if unlocked(region) then palette.green else palette.amber
			end
		end
	end
	local arenas = map:FindFirstChild("Arenas")
	if arenas then
		for _, arena in arenas:GetChildren() do
			if arena:IsA("BasePart") and (arena.Name == "A" or arena.Name == "B") and unlocked(arena.Name) then
				tag("Arena" .. arena.Name, arena.Position, "◆", palette.red)
			end
		end
	else
		local trial = map:FindFirstChild("BossArena")
		local floor = if trial then trial:FindFirstChild("ArenaFloor") else nil
		if floor and floor:IsA("BasePart") and unlocked("A") then tag("ArenaA", floor.Position, "◆", palette.red) end
		local gate = if trial then trial:FindFirstChild("ExpansionBarrier") else nil
		if gate and gate:IsA("Model") then tag("GateA", gate:GetPivot().Position, "A", palette.amber) end
	end
	local marker = box(chart, "Player", UDim2.fromOffset(10, 10), UDim2.fromScale(.5, .5))
	marker.AnchorPoint, marker.ZIndex, marker.BackgroundColor3 = Vector2.new(.5,.5), 5, palette.green
	local line = Instance.new("UIStroke")
	line.Color, line.Thickness, line.Parent = palette.paper, 1.5, marker
	updateMapPosition = function()
		local avatar = rootPart()
		marker.Visible = avatar ~= nil
		if avatar then marker.Position = coord(avatar.Position.X, avatar.Position.Z) end
	end
	if updateMapPosition then updateMapPosition() end
	local function zoom()
		mapZoom = if mapZoom == 1 then 2 else 1
		redraw()
	end
	local legendText = {HOUSE="ui.common.house", GROCERY="ui.common.grocery", REPAIR_SHOP="ui.common.garage", WAREHOUSE="ui.common.warehouse", MEDICAL="ui.common.clinic", POLICE="ui.common.police"}
	local function keyLine(parent: Frame, n: number, name: string, tint: Color3)
		local swatch = box(parent, "Swatch", UDim2.fromOffset(8,8), UDim2.fromOffset(7, n*20+7))
		swatch.BackgroundColor3 = tint
		local text = label(parent, "Key", tx(name), UDim2.new(1,-25,0,20), UDim2.fromOffset(21,n*20))
		text.TextSize, text.TextXAlignment = 13, Enum.TextXAlignment.Left
	end
	local detail
	if sideLegend then
		detail = box(holder,"Legend",UDim2.new(1,-base-20,1,-10),UDim2.fromOffset(base+14,5))
	else
		detail = box(list,"Legend",UDim2.new(1,-8,0,188),UDim2.fromOffset(0,0))
		detail.LayoutOrder = #list:GetChildren()-1
	end
	detail.BackgroundColor3 = Color3.fromRGB(30, 46, 38)
	keyLine(detail,0,"ui.common.your.position",palette.green)
	keyLine(detail,1,"ui.common.gate",palette.amber)
	keyLine(detail,2,"ui.common.arena",palette.red)
	local visibleKinds = {"HOUSE","GROCERY","REPAIR_SHOP","WAREHOUSE","MEDICAL","POLICE"}
	for i, kind in visibleKinds do keyLine(detail, i+2, legendText[kind], colors[kind]) end
	if sideLegend and base >= 232 then
		local toggle = button(detail,"MapZoom",tx(if mapZoom == 1 then "ui.common.zoom.in" else "ui.common.zoom.out") .. "    " .. mapZoom .. "×",UDim2.new(1,-8,0,44),UDim2.new(0,0,1,-44))
		toggle.Activated:Connect(zoom)
	else
		changeRow("MapZoom",tx(if mapZoom == 1 then "ui.common.zoom.in" else "ui.common.zoom.out"), mapZoom .. "×", zoom)
	end
	local summary = {}
	for _, key in if formal then {"A","B","C","D"} else {"A"} do
		local access = regionState(key)
		table.insert(summary, key .. "  " .. (if access == nil then "—" elseif access then tx("ui.common.open") else tx("ui.common.locked")))
	end
	row(table.concat(summary, "    ·    "), nil, nil)
	if formal then row(tx("ui.map.boss.arena.no.access"), nil, nil) end
end
local metricLabel = { lifetimeActiveSeconds="ui.common.total.survival.time", lifetimeCrafts="ui.common.crafts.completed", lifetimeDeaths="ui.common.total.deaths", successfulRevives="ui.common.successful.revives",
	bestCompletedDays = "ui.common.best.completed.days", bestNoDeathDays = "ui.common.best.deathless.days", lifetimeEnemyKills = "ui.common.enemies.defeated",
	lifetimeHarvestUnits = "ui.common.resources.gathered", lifetimeFacilitiesPlaced = "ui.common.facilities.placed", lifetimeRobotsClaimed = "ui.common.robots.crafted",
	regionFirstOpened = "ui.common.district.opened", lifetimeBossKills = "ui.common.boss.defeated", specialCraftFirstClaim = "ui.common.first.crafted" }
local function dossier(caption: string, value: string, isRisk: boolean?)
	local card = box(list, "Dossier", UDim2.new(1, -8, 0, 88), UDim2.fromOffset(0, 0))
	card.LayoutOrder = #list:GetChildren() - 1
	card.BackgroundColor3 = if isRisk then Color3.fromRGB(82, 46, 38) else Color3.fromRGB(232, 224, 201)
	local rail = box(card, "Rule", UDim2.new(0, 4, 1, 0), UDim2.fromOffset(0, 0))
	rail.BackgroundColor3 = if isRisk then palette.red else palette.amber
	local titleLine = label(card, "Subject", caption, UDim2.new(1,-32,0,30), UDim2.fromOffset(16,4))
	titleLine.TextXAlignment, titleLine.TextWrapped = Enum.TextXAlignment.Left, true
	titleLine.TextColor3 = if isRisk then palette.paper else Color3.fromRGB(40,55,43)
	local mainLine = label(card, "Value", value, UDim2.new(1,-32,0,49), UDim2.fromOffset(16,33))
	mainLine.TextXAlignment, mainLine.TextWrapped, mainLine.Font = Enum.TextXAlignment.Left, true, Enum.Font.GothamBold
	mainLine.TextSize = if isRisk then 15 else 19
	mainLine.TextColor3 = if isRisk then palette.paper else Color3.fromRGB(26,44,34)
end
local function journalPage(data: View?, achievements: boolean)
	local journal = if data then data.journal else nil
	if not journal then
		row(tx("ui.journal.waiting.for.account.records"), nil, nil)
		return
	end
	if achievements then
		local lastMetric = ""
		for _, milestone in Journal do
			if lastMetric ~= milestone.metric then heading(metricLabel[milestone.metric]) end
			lastMetric = milestone.metric
			local target = milestone.targetId
			local args: {[string]: string | number} = {count = milestone.threshold}
			if target then
				args.target = if string.sub(target, 1, 6) == "ENEMY-" then tx("enemy." .. target .. ".name")
					elseif target == "A" or target == "B" then target else contentName(target)
			end
			local attained = journal.milestones[milestone.id]
			row((if attained == nil then "—" elseif attained then "✓" else "○") .. "    " .. tx("achievement." .. milestone.metric, args), nil, nil)
		end
		return
	end
	local best = journal.records.bestCompletedDays
	dossier(tx("ui.journal.best.completed.run"), if best ~= nil then tx("ui.journal.value.days", {value=best}) else "—")
	row(tx("ui.journal.view.milestones") .. "   ›", "Milestones", function() setPage("Milestones") end)
	heading("ui.common.current.run")
	local current = ClientState.read()
	row(if current then tx("ui.hud.day.value", {value=current.fullSnapshot.day}) else "—", nil, nil)
	heading("ui.common.account.records")
	for _, field in {"bestNoDeathDays","lifetimeEnemyKills","lifetimeHarvestUnits","lifetimeFacilitiesPlaced","lifetimeRobotsClaimed","lifetimeActiveSeconds","lifetimeCrafts","lifetimeDeaths","successfulRevives"} do
		local count = journal.records[field]
		local value = if count == nil then "—" elseif field == "lifetimeActiveSeconds" then tx("ui.craft.value.s", {value=count}) else formatNumber(count)
		row(tx(metricLabel[field]) .. "     " .. value, nil, nil)
	end
end

local themeIndex, subject = 1, 0
local function shopPage(data: View?, redraw: () -> ())
	local theme = string.format("THEME-%02d", themeIndex)
	local bot = string.format("BOT-%02d", subject)
	local skin = if subject == 0 then theme else bot .. "_" .. theme
	local wardrobe = if data then data.wardrobe else nil
	local target = if subject == 0 then "PLAYER" elseif data and data.robot and data.robot.definitionId == bot then data.robot.id else nil
	local offers = if data then data.offers else nil
	local function offerText(key: string): string
		local offer = if offers then offers[key] else nil
		return if not offer or offer.owned == nil then "—" elseif offer.owned then tx("ui.common.owned") else tx("ui.common.not.owned")
	end
	heading("ui.common.skin.preview")
	local card = box(list, "SkinPreview", UDim2.new(1, -8, 0, 155), UDim2.fromOffset(0, 0))
	card.LayoutOrder = #list:GetChildren() - 1
	local subjectName = if subject == 0 then tx("ui.common.survivor") else contentName(bot)
	local skinArt = artIn(card, skin, UDim2.fromScale(.52,1), UDim2.fromScale(.45,0), true)
	local caption = label(card, "SkinName", tx("skin." .. theme .. ".name"), UDim2.fromScale(.48,.36), UDim2.fromScale(.04,.17))
	caption.TextSize, caption.TextWrapped, caption.Font = 21, true, Enum.Font.GothamBold
	caption.TextXAlignment, caption.TextColor3 = Enum.TextXAlignment.Left, palette.paper
	local detail = label(card, "Subject", subjectName .. "   /   " .. offerText(string.format("PASS_SKIN_%02d", themeIndex)), UDim2.fromScale(.44,.35), UDim2.fromScale(.04,.51))
	detail.TextWrapped, detail.TextXAlignment, detail.TextColor3 = true, Enum.TextXAlignment.Left, palette.green
	if not skinArt then label(card, "ModelStatus", tx("ui.common.model.unavailable"), UDim2.fromScale(.48,1), UDim2.fromScale(.50,0)).TextWrapped = true end
	changeRow("Theme", tx("ui.common.skin.preview"), tx("skin." .. theme .. ".name"), function() themeIndex = themeIndex % 3 + 1 redraw() end)
	changeRow("SkinSubject", tx("ui.common.select"), subjectName, function() subject = (subject + 1) % 7 redraw() end)
	local skinOffer = if offers then offers[string.format("PASS_SKIN_%02d", themeIndex)] else nil
	if not wardrobe or not skinOffer or skinOffer.owned == nil then row(tx("ui.common.awaiting.entitlements"), nil, nil)
	elseif not skinOffer.owned then row(tx("ui.common.not.owned"), nil, nil)
	elseif not wardrobe.owned[theme] then row(tx("ui.common.awaiting.entitlements"), nil, nil)
	elseif not target then row(tx("ui.common.approach.a.robot.to.equip.its.skin"), nil, nil)
	elseif wardrobe.equipped[target] == theme then row(tx("ui.common.equipped"), nil, nil)
	elseif wardrobe.canSelect then
		row(tx("ui.common.wear.selected.skin"), "EquipSkin", function()
			local live = projection
			if not live or not data or live.runId ~= data.runId or live.sessionNonce ~= data.sessionNonce or world:GetAttribute("Phase") ~= "ACTIVE" then return end
			local rights = live.wardrobe
			if not rights or not rights.canSelect or not rights.owned[theme] then return end
			if subject > 0 and (not live or not live.robot or live.robot.id ~= target or live.robot.definitionId ~= bot) then return end
			requests.send("Skin.Select", { targetKind = if subject == 0 then "PLAYER" else "ROBOT", targetId = if subject > 0 then target else nil, themeId = theme })
		end)
	else row(tx("ui.common.owned"), nil, nil) end
	heading("ui.common.capacity.upgrades")
	row(tx("ui.common.bag.slots.6") .. "     " .. offerText("PASS_INV_06"), nil, nil)
	row(tx("ui.common.storage.slots.12") .. "     " .. offerText("PASS_STORAGE_12"), nil, nil)
	row(if offers then tx("ui.shop.sales.unavailable") else tx("ui.shop.waiting.for.offer.and.ownership"), nil, nil)
	row(tx("ui.common.view.revive.options.after.a.run.ends"), nil, nil)
end

local choosingLanguage = false
local function settingsPage(redraw: () -> ())
	local preference = playerGui:GetAttribute("Content05Language")
	local languageName = if type(preference) == "string" then Localization.names[preference] else nil
	changeRow("Language", tx("ui.common.language"), languageName or tx("ui.settings.auto"), function()
		choosingLanguage = not choosingLanguage
		redraw()
	end)
	if choosingLanguage then
		for index = 1, #Localization.order, 3 do
			local group = box(list, "Languages", UDim2.new(1, -8, 0, 48), UDim2.fromOffset(0, 0))
			group.LayoutOrder = #list:GetChildren() - 1
			group.BackgroundTransparency = 1
			for column = 0, 2 do
				local choice = Localization.order[index + column]
				if not choice then break end
				local name = Localization.names[choice] or tx("ui.settings.auto")
				local option = button(group, "Language_" .. choice, name, UDim2.new(1/3, -4, 1, 0), UDim2.fromScale(column/3, 0))
				option.TextWrapped = true
				if choice == preference then option.TextColor3 = palette.amber end
				option.Activated:Connect(function()
					choosingLanguage = false
					if choice == preference then redraw() else playerGui:SetAttribute("Content05Language", choice) end
				end)
			end
		end
	end
	local levels = {"Auto","Low","Medium","High"}
	local labels = { Auto = "ui.common.auto", Low = "ui.common.low", Medium = "ui.common.medium", High = "ui.common.high" }
	local quality = playerGui:GetAttribute("Content05Quality")
	changeRow("Quality", tx("ui.common.graphics.quality"), tx(labels[quality] or "ui.common.auto"), function()
		playerGui:SetAttribute("Content05Quality", levels[(table.find(levels, quality) or 0) % #levels + 1])
		redraw()
	end)
	for _, preference in { {"MasterVolume","ui.common.master.volume"}, {"EffectsVolume","ui.common.effects"}, {"AmbientVolume","ui.common.ambience"} } do
		local attribute = "Content05" .. preference[1]
		local value = math.round((playerGui:GetAttribute(attribute) or 1) * 100)
		local card = box(list, preference[1], UDim2.new(1, -8, 0, 50), UDim2.fromOffset(0, 0))
		card.LayoutOrder = #list:GetChildren() - 1
		local text = label(card, "Caption", tx(preference[2]) .. "   " .. formatNumber(value) .. "%", UDim2.new(1, -120, 1, 0), UDim2.fromOffset(12, 0))
		text.TextXAlignment = Enum.TextXAlignment.Left
		for i, delta in {-10, 10} do
			local adjust = button(card, if delta < 0 then "Lower" else "Raise", if delta < 0 then "−" else "+", UDim2.fromOffset(44,44), UDim2.new(1, -99 + (i-1)*50, 0,3))
			adjust.Activated:Connect(function()
				playerGui:SetAttribute(attribute, math.clamp(value + delta, 0, 100) / 100)
				redraw()
			end)
		end
	end
end

local collectSelection: Collection.Selection = {}
local collectRobot: string? = nil
local recallReceipt: {robotId: string, token: string, nonce: string, runId: string}? = nil
local FieldSwitchboard = (function()
	local Layout = require("./interface/FieldSwitchboard")
	local Board = {circuits=Layout.circuits}
	type Entry = {node: GuiObject, minHeight: number}

	-- Each row follows its tallest translation. Only the panel subtree owns listeners.
	function Board.rack(parent: GuiObject, name: string, minimum: number, limit: number): (GuiObject) -> ()
		local host = Instance.new("Frame")
		host.Name, host.BackgroundTransparency = name, 1
		host.LayoutOrder, host.Size = #parent:GetChildren(), UDim2.new(1,-8,0,0)
		host.Visible, host.Parent = false, parent
		local entries: {Entry} = {}
		local queued = false
		local function arrange()
			if not host.Parent then return end
			local width = math.floor(host.AbsoluteSize.X)
			if width <= 0 then return end
			local cols, cellWidth = Layout.columns(width, #entries, minimum, limit)
			local y, rowHeight = 0, 0
			for i, entry in entries do
				local col = (i-1) % cols
				local node = entry.node
				node.Size = UDim2.fromOffset(cellWidth,entry.minHeight)
				node.Position = UDim2.fromOffset(col*(cellWidth+6),y)
				rowHeight = math.max(rowHeight, entry.minHeight, math.ceil(node.AbsoluteSize.Y))
				if col+1 == cols or i == #entries then
					y += rowHeight+6
					rowHeight = 0
				end
			end
			host.Size = UDim2.new(1,-8,0,math.max(0,y-6))
		end
		local function queue()
			if queued then return end
			queued = true
			task.defer(function()
				queued = false
				arrange()
			end)
		end
		host:GetPropertyChangedSignal("AbsoluteSize"):Connect(queue)
		return function(node)
			table.insert(entries, {node = node, minHeight = node.Size.Y.Offset})
			node.Parent, host.Visible = host, true
			node:GetPropertyChangedSignal("AbsoluteSize"):Connect(queue)
			queue()
		end
	end

	-- Electrical symbols are stroked on the switch itself. They need no image allocation.
	local symbols: {[string]: {{number}}} = {
		run = {{5,3,20,12,5,21,5,3}},
		stop = {{5,5,19,5,19,19,5,19,5,5}},
		plug = {{7,2,7,8},{16,2,16,8},{4,8,19,8,19,12,15,16,9,16,4,12,4,8},{12,16,12,22}},
		recall = {{3,12,12,3,21,12},{6,10,6,21,18,21,18,10},{12,19,12,10},{9,13,12,10,15,13}},
		cancel = {{5,5,19,19},{5,19,19,5}},
	}
	function Board.mark(parent: GuiObject, kind: string, color: Color3): boolean
		local paths = symbols[kind]
		if not paths then return false end
		local mark = Instance.new("Frame")
		mark.Name, mark.Size = "SwitchSymbol", UDim2.fromOffset(22,22)
		mark.AnchorPoint, mark.Position = Vector2.new(.5,.5),UDim2.new(0,-17,.5,0)
		mark.BackgroundTransparency, mark.Parent = 1, parent
		for _, path in paths do
			for i=3,#path,2 do
				local x,y=path[i-2],path[i-1]
				local dx,dy=path[i]-x,path[i+1]-y
				local trace=Instance.new("Frame")
				trace.Name,trace.BorderSizePixel="Stroke",0
				trace.Size=UDim2.fromOffset(math.sqrt(dx*dx+dy*dy)*22/24,2)
				trace.AnchorPoint,trace.Position=Vector2.new(.5,.5),UDim2.fromScale((x+dx/2)/24,(y+dy/2)/24)
				trace.Rotation,trace.BackgroundColor3,trace.Parent=math.deg(math.atan2(dy,dx)),color,mark
			end
		end
		return true
	end

	function Board.readout(parent: GuiObject, name: string, color: Color3, inset: number): Frame
		local strip = Instance.new("Frame")
		strip.Name = name
		strip.BorderSizePixel, strip.BackgroundColor3 = 0, color
		strip.AutomaticSize = Enum.AutomaticSize.Y
		strip.Size = UDim2.new(1,-8,0,0)
		strip.LayoutOrder, strip.Parent = #parent:GetChildren(), parent
		local padding = Instance.new("UIPadding")
		padding.PaddingLeft, padding.PaddingRight = UDim.new(0,inset), UDim.new(0,8)
		padding.PaddingTop, padding.PaddingBottom = UDim.new(0,6), UDim.new(0,6)
		padding.Parent = strip
		local stack = Instance.new("UIListLayout")
		stack.SortOrder, stack.Padding, stack.Parent = Enum.SortOrder.LayoutOrder, UDim.new(0,2), strip
		return strip
	end

	function Board.line(parent: GuiObject, value: string, size: number, color: Color3, headline: boolean?)
		local text = Instance.new("TextLabel")
		text.Name = if headline then "InstrumentName" else "Reading"
		text.BackgroundTransparency, text.TextWrapped = 1, true
		text.AutomaticSize, text.Size = Enum.AutomaticSize.Y, UDim2.new(1,0,0,size+2)
		text.Text, text.TextSize, text.TextColor3 = value, size, color
		text.Font = if headline then Enum.Font.GothamBold else Enum.Font.GothamMedium
		text.TextXAlignment = Enum.TextXAlignment.Left
		text.LayoutOrder, text.Parent = #parent:GetChildren(), parent
		return text
	end

	return table.freeze(Board)
end)()
local function instrument(parent: GuiObject, definitionId: string?, name: string, readings: {string}, selected: boolean?): Frame
	local portrait = if selected then 108 else 44
	local card = box(parent, "Instrument", UDim2.new(1,-8,0,portrait+12), UDim2.fromOffset(0,0))
	card.LayoutOrder, card.BackgroundColor3 = #parent:GetChildren()-1, palette.control
	card.AutomaticSize = Enum.AutomaticSize.Y
	local photo = box(card, "Portrait", UDim2.fromOffset(portrait,portrait), UDim2.fromOffset(5,5))
	photo.BackgroundColor3 = palette.ink
	if definitionId then
		local size = UDim2.fromOffset(portrait-4,portrait-4)
		if selected then
			DetailPortrait.bind(photo,definitionId,size,UDim2.fromOffset(2,2),artIn)
		else
			artIn(photo,definitionId,size,UDim2.fromOffset(2,2))
		end
	end
	local face = FieldSwitchboard.readout(card,"Telemetry",palette.control,5)
	face.Size = UDim2.new(1,-portrait-14,0,0)
	face.Position = UDim2.fromOffset(portrait+8,0)
	FieldSwitchboard.line(face,name,if selected then 21 else 15,palette.paper,true)
	for _, reading in readings do FieldSwitchboard.line(face,reading,14,palette.green) end
	return card
end

-- Button names and callbacks are the same ports used by pointer, touch and controller.
local function inactiveTerminal(key: string, glyph: string)
	local card = box(list,"TerminalStandby",UDim2.new(1,-8,0,62),UDim2.fromOffset(0,0))
	card.LayoutOrder, card.AutomaticSize = #list:GetChildren()-1,Enum.AutomaticSize.Y
	card.BackgroundColor3 = palette.ink
	Instrument.punch(card,glyph,UDim2.fromOffset(23,27),25,palette.muted)
	local note = FieldSwitchboard.readout(card,"Status",palette.ink,4)
	note.Position, note.Size = UDim2.fromOffset(45,8),UDim2.new(1,-56,0,0)
	FieldSwitchboard.line(note,tx(key),16,palette.paper,true)
end

local function switchKeys(name: string, limit: number)
	local append = FieldSwitchboard.rack(list,name,152,limit)
	return function(caption: string, key: string, callback: ()->(), glyph: string?, primary: boolean?)
		local control = button(list,key,caption,UDim2.fromOffset(152,48),UDim2.fromOffset(0,0))
		control.AutomaticSize = Enum.AutomaticSize.Y
		control.TextXAlignment = Enum.TextXAlignment.Left
		control.BackgroundColor3 = if primary then palette.amber else palette.control
		control.TextColor3 = if primary then palette.ink else palette.paper
		local padding = Instance.new("UIPadding")
		padding.PaddingLeft, padding.PaddingRight = UDim.new(0,if glyph then 35 else 9), UDim.new(0,6)
		padding.PaddingTop, padding.PaddingBottom = UDim.new(0,5), UDim.new(0,5)
		padding.Parent = control
		if glyph then
			local color = if primary then palette.ink else palette.amber
			if glyph:match("^MAT%-") then
				artIn(control,glyph,UDim2.fromOffset(29,29),UDim2.new(0,-32,.5,-14))
			elseif not FieldSwitchboard.mark(control,glyph,color) then
				Instrument.punch(control,glyph,UDim2.new(0,-19,.5,0),19,color)
			end
		end
		control.Activated:Connect(callback)
		append(control)
	end
end

local function displaySerial(id: string): string
	local uuid = id:match("([%x%-]+)$")
	if uuid and #uuid == 36 and uuid:sub(9, 9) == "-" then
		return uuid:sub(1, 8) .. "…" .. uuid:sub(-4)
	end
	return id
end
local function powerReadings(data: View)
	local supply = data.power
	if not supply then
		inactiveTerminal("ui.power.notMetered","health")
		return
	end
	local function flow(key: string, amount: number): string
		local rate = WorkshopTelemetry.perMinute(amount, supply.windowStartMs, supply.windowEndMs)
		return tx(key) .. "  " .. (if rate then tx("ui.power.value.e.min", {value=rate}) else "—")
	end
	local subtotals: {[string]: WorkshopTelemetry.Grid} = {}
	for _, total in WorkshopTelemetry.subtotals(supply.meters) do subtotals[total.id] = total end
	for _, circuit in FieldSwitchboard.circuits(supply.meters) do
		-- Only endpoints with the same published battery share a conductor.
		local id = circuit.id
		if id then
			local heading = FieldSwitchboard.readout(list,"CircuitBus",palette.ink,12)
			local subtotal = subtotals[id]
			FieldSwitchboard.line(heading,tx("ui.power.battery") .. "  ·  " .. displaySerial(id),15,palette.paper,true)
			local values = {}
			if subtotal and subtotal.generatedE ~= nil then table.insert(values,flow("ui.power.actual.output",subtotal.generatedE)) end
			if subtotal and subtotal.consumedE ~= nil then table.insert(values,flow("ui.power.actual.draw",subtotal.consumedE)) end
			if #values > 0 then
				FieldSwitchboard.line(heading,tx("ui.power.partial") .. "    " .. table.concat(values,"    /    "),14,palette.amber)
			end
			local bus = box(list,"Conductor",UDim2.new(1,-8,0,2),UDim2.fromOffset(0,0))
			bus.LayoutOrder, bus.BackgroundColor3 = #list:GetChildren()-1, palette.amber
		end
		local add = FieldSwitchboard.rack(list,if id then "CircuitEndpoints" else "UnlinkedMeter",202,3)
		for _, meter in circuit.meters do
			local values = {}
			if meter.generatedE ~= nil then table.insert(values, flow("ui.power.actual.output", meter.generatedE)) end
			if meter.storedE ~= nil then
				table.insert(values, if meter.capacityE then tx("ui.power.value.value2.e", {value=meter.storedE, value2=meter.capacityE})
					else tx("ui.power.value.e", {value=meter.storedE}))
			end
			if meter.consumedE ~= nil then table.insert(values, flow("ui.power.actual.draw", meter.consumedE)) end
			local state = meter.generationStatus or meter.chargerSupply
			if state and WorkshopTelemetry.meterKey[state] then table.insert(values,tx(WorkshopTelemetry.meterKey[state])) end
			if #values == 0 then table.insert(values,tx("ui.power.notMetered")) end
			local card = instrument(list,meter.definitionId,contentName(meter.definitionId) .. " · " .. displaySerial(meter.facilityId),values)
			add(card)
		end
	end
end

local function storageLabel(s: Collection.Storage): string
	return (if s.definitionId then contentName(s.definitionId) else tr(s.name)) .. "  ·  " .. displaySerial(s.id)
end

local function collectionPage(data: View?, redraw: () -> ())
	local robot = if data then data.robot else nil
	local robotId = if robot and (robot.definitionId == "BOT-01" or robot.definitionId == "BOT-02" or robot.definitionId == "BOT-05") then robot.id else nil
	if collectRobot ~= robotId then
		table.clear(collectSelection)
		collectRobot = robotId
		if robot and robotId then
			collectSelection.producer = robot.targetId
			collectSelection.output = robot.resourceId
			collectSelection.storage = robot.storageId
		end
	end
	local authority = if data then data.collectOptions else nil
	if not preview and (not robotId or not authority) then
		row(tx("ui.common.no.eligible.worker.nearby"), nil, nil)
		return
	end
	local nearStorage = if data then data.storage else nil
	local options: Collection.Options = authority or { enabled = false, producers = Collection.previewProducers,
		storages = if nearStorage then {{id = nearStorage.id, name = nearStorage.facilityId}} else {{id = "LOCAL-PREVIEW", name = "미리보기 보관함"}} }
	if not options.enabled then row(tx("ui.common.collection.preview.awaiting.server"), nil, nil) end
	Collection.normalize(options, collectSelection)
	if page == "Destination" then
		if #options.storages == 0 then row(tx("ui.common.awaiting.storage"), nil, nil) end
		for _, destination in options.storages do
			local mark = if destination.id == collectSelection.storage then "◆   " else ""
			row(mark .. storageLabel(destination), "ChooseStorage", function()
				local current = projection
				if not preview and (not current or not current.robot or current.robot.id ~= robotId) then return end
				collectSelection.storage = destination.id
				setPage("Collect")
			end)
		end
		return
	end
	local producer = Collection.producer(options, collectSelection.producer)
	local function nextChoice<T>(entries: {T}, match: (T) -> boolean): T?
		if #entries == 0 then return nil end
		for i,entry in entries do if match(entry) then return entries[i % #entries + 1] end end
		return entries[1]
	end
	changeRow("Producer", tx("ui.common.producer.type"), if producer then contentName(producer.definitionId) else "—", function()
		local nextEntry = nextChoice(options.producers, function(p) return p.definitionId == collectSelection.producer end)
		collectSelection.producer = if nextEntry then nextEntry.definitionId else nil
		Collection.normalize(options, collectSelection)
		redraw()
	end)
	changeRow("Output", tx("ui.common.output.item"), if collectSelection.output then contentName(collectSelection.output) else "—", function()
		if producer then collectSelection.output = nextChoice(producer.outputs, function(id) return id == collectSelection.output end) end
		redraw()
	end)
	local storageName = "—"
	for _, s in options.storages do if s.id == collectSelection.storage then storageName = storageLabel(s) end end
	changeRow("Storage", tx("ui.robot.storage"), storageName, function() setPage("Destination") end)
	if authority and authority.enabled and robotId and collectSelection.storage then
		local destination = collectSelection.storage
		for _, resource in {"MAT-01", "MAT-02", "MAT-03", "MAT-04"} do
			row(tx("ui.common.harvest.deliver.target", {target=contentName(resource)}), "Harvest", function()
				requests.send("Robot.Configure", {robotId=robotId, mode="HARVEST", resourceId=resource, storageId=destination})
			end)
		end
	end
	if Collection.payload(authority, collectSelection, robotId) then
		row(tx("ui.common.apply.collection.route"), "ApplyCollect", function()
			local live = projection
			if not live or not live.robot or live.robot.id ~= robotId then return end
			local payload = Collection.payload(live.collectOptions, collectSelection, robotId)
			if payload then requests.send("Robot.Configure", table.clone(payload) :: ClientCommands.Payload) end
		end)
	elseif options.enabled then row(tx(if robotId then "ui.common.awaiting.storage" else "ui.common.no.eligible.worker.nearby"), nil, nil) end
end
local function menuButton(key: Sheet, caption: string, motif: string?)
	local tile = button(list, key, "", UDim2.fromOffset(0,0), UDim2.fromOffset(0,0))
	tile.LayoutOrder = #list:GetChildren() - 1
	local decorated = motif ~= nil and artIn(tile, motif, UDim2.fromOffset(43, 43), UDim2.fromOffset(4, 7))
	if not decorated then
		local icon = Instance.new("Frame")
		icon.Name, icon.BackgroundTransparency = "Symbol", 1
		icon.Size, icon.Position, icon.Parent = UDim2.fromOffset(34,34), UDim2.fromOffset(9,11), tile
		local function shape(x: number, y: number, w: number, h: number, color: Color3, angle: number?)
			local stroke = Instance.new("Frame")
			stroke.Size, stroke.Position = UDim2.fromOffset(w,h), UDim2.fromOffset(x,y)
			stroke.BorderSizePixel, stroke.BackgroundColor3 = 0, color
			stroke.Rotation, stroke.Parent = angle or 0, icon
		end
		if key == "Map" then
			-- Three folded map panels joined by alternating ridges.
			for i, offset in {4,1,4} do
				local x = (i-1)*9+3
				shape(x,offset+4,9,19,if i==2 then palette.amber else palette.muted)
				shape(x,offset+11,9,2,palette.control,if i==2 then -18 else 18)
			end
		elseif key == "Settings" then
			for i,x in {9,22,14} do
				local y = 4 + (i-1)*10
				shape(3,y+2,28,2,palette.muted)
				shape(x,y,6,6,palette.amber)
			end
		elseif key == "Records" then
			for i,h in {10,17,23} do shape(3+(i-1)*10,27-h,6,h,if i==3 then palette.amber else palette.muted) end
			shape(2,29,29,2,palette.muted)
		else
			shape(6,6,22,22,palette.muted,45)
			shape(11,11,12,12,palette.control,45)
		end
	end
	local name = label(tile, "Caption", tx(caption), UDim2.new(1, -69, 1, -6), UDim2.fromOffset(50, 3))
	name.TextWrapped, name.TextXAlignment = true, Enum.TextXAlignment.Left
	name.Font = Enum.Font.GothamBold
	local arrow = label(tile, "Open", "›", UDim2.fromOffset(16, 56), UDim2.new(1, -18, 0, 0))
	arrow.TextSize, arrow.TextColor3 = 20, palette.muted
	tile.Activated:Connect(function() setPage(key) end)
end
local FieldSheets = (function()
	type Thumbnail = (GuiObject, string, UDim2, UDim2, boolean?) -> boolean
	type Entry = { caption: string, value: string }
	local paper = Color3.fromRGB(240, 231, 207)
	local ink = Color3.fromRGB(34, 46, 36)
	local amber = Color3.fromRGB(245, 196, 118)
	local metal = Color3.fromRGB(43, 59, 50)
	local FieldSheets = {}

	local function column(parent: Frame, gap: number)
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, gap)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = parent
	end

	local function printedLabel(parent: Frame, text: string, width: UDim, x: UDim, bold: boolean): TextLabel
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Font = if bold then Enum.Font.GothamBold else Enum.Font.Gotham
		label.TextSize, label.TextColor3 = 15, ink
		label.TextWrapped, label.TextXAlignment = true, Enum.TextXAlignment.Left
		label.AutomaticSize, label.Size = Enum.AutomaticSize.Y, UDim2.new(width, UDim.new(0,22))
		label.Position, label.Text = UDim2.new(x, UDim.new()), text
		label.Parent = parent
		return label
	end

	function FieldSheets.manifest(parent: ScrollingFrame, title: string, entries: {Entry})
		local sheet = Instance.new("Frame")
		sheet.Name, sheet.BackgroundColor3, sheet.BorderSizePixel = "WorkOrder", paper, 0
		sheet.Size, sheet.AutomaticSize = UDim2.new(1,-8,0,0), Enum.AutomaticSize.Y
		sheet.LayoutOrder, sheet.Parent = #parent:GetChildren(), parent
		local edges = Instance.new("UIPadding")
		edges.PaddingLeft, edges.PaddingRight = UDim.new(0,12), UDim.new(0,12)
		edges.PaddingTop, edges.PaddingBottom = UDim.new(0,8), UDim.new(0,8)
		edges.Parent = sheet
		column(sheet, 5)
		local titleLabel = printedLabel(sheet, title, UDim.new(1,0), UDim.new(), true)
		titleLabel.TextSize = 17
		for index, entry in entries do
			local line = Instance.new("Frame")
			line.Name, line.BackgroundTransparency = "Specification", 1
			line.Size, line.AutomaticSize = UDim2.new(1,0,0,0), Enum.AutomaticSize.Y
			line.LayoutOrder, line.Parent = index, sheet
			printedLabel(line, entry.caption, UDim.new(.47,-4), UDim.new(), false)
			local value = printedLabel(line, entry.value, UDim.new(.53,-4), UDim.new(.47,4), true)
			value.TextXAlignment = Enum.TextXAlignment.Right
		end
	end

	function FieldSheets.emptyRack(parent: ScrollingFrame)
		local rack = box(parent,"Item",UDim2.new(1,-8,0,134),UDim2.fromOffset(0,0))
		rack.LayoutOrder,rack.BackgroundColor3 = #parent:GetChildren()-1,metal
		local rail = box(rack,"RackRail",UDim2.new(.82,0,0,4),UDim2.fromScale(.09,.26))
		rail.BackgroundColor3 = Color3.fromRGB(96,109,93)
		for index = 1,3 do
			local pin = box(rail,"EmptyHook",UDim2.fromOffset(4,25),UDim2.new((index-.5)/3,-2,0,-9))
			pin.BackgroundColor3 = Color3.fromRGB(122,133,114)
			local toe = box(pin,"Lip",UDim2.fromOffset(10,4),UDim2.fromOffset(0,22))
			toe.BackgroundColor3 = pin.BackgroundColor3
		end
		local caption = label(rack,"EmptyRack",tx("ui.bag.no.item.selected"),UDim2.new(1,-16,0,48),UDim2.new(0,8,1,-55))
		caption.TextColor3,caption.TextWrapped = palette.muted,true
	end

	function FieldSheets.capacity(parent: ScrollingFrame, used: number, capacity: number)
		local frame = box(parent,"PackCapacity",UDim2.new(1,-8,0,42),UDim2.fromOffset(0,0))
		frame.LayoutOrder,frame.BackgroundColor3 = #parent:GetChildren()-1,metal
		local caption = label(frame,"PackLoad",tx("ui.common.bag.used.capacity",{used=used,capacity=capacity}),UDim2.new(1,-18,0,26),UDim2.fromOffset(9,2))
		caption.TextWrapped,caption.TextXAlignment,caption.Font = true,Enum.TextXAlignment.Left,Enum.Font.GothamBold
		local fraction = EquipmentSheetModel.ratio(used,capacity)
		if fraction then
			local rail = box(frame,"SlotCapacity",UDim2.new(1,-18,0,4),UDim2.fromOffset(9,31))
			local fill = box(rail,"Occupied",UDim2.fromScale(fraction,1),UDim2.fromOffset(0,0))
			fill.BackgroundColor3 = if used >= capacity then palette.amber else palette.green
		end
	end

	-- Compact landscape pins the actual actions ahead of the inspection card.
	function FieldSheets.actionRail(parent: ScrollingFrame, compact: boolean)
		local rail=box(parent,"BagActionRail",UDim2.new(1,-8,0,52),UDim2.fromOffset(0,0))
		rail.LayoutOrder,rail.BackgroundTransparency=#parent:GetChildren()-1,1
		rail:SetAttribute("Compact",compact)
		local keys: {TextButton} = {}
		local height = if compact then 48 else 64
		local gap = 6
		local function fit()
			local width = math.floor(rail.AbsoluteSize.X)
			if width <= 0 or #keys == 0 then return end
			local maxColumns = if compact then 5 else 3
			local columns = math.min(#keys, math.clamp(math.floor((width+gap)/92),1,maxColumns))
			-- Round the two edges, not each width independently. The fourth action must
			-- remain inside its rail even when four equal cells cannot occupy whole pixels.
			for index,key in keys do
				local col = (index-1)%columns
				local left = math.floor(col*(width+gap)/columns)
				local right = math.floor((col+1)*(width+gap)/columns)-gap
				key.Position = UDim2.fromOffset(left, math.floor((index-1)/columns)*(height+gap))
				key.Size = UDim2.fromOffset(right-left,height)
			end
			rail.Size = UDim2.new(1,-8,0,math.ceil(#keys/columns)*(height+gap)-gap)
		end
		rail:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		return function(caption: string, name: string, glyph: string, onPress: ()->())
			local key = button(rail,name,caption,UDim2.fromOffset(82,height),UDim2.fromOffset(0,0))
			table.insert(keys,key)
			key.LayoutOrder = #keys
			Instrument.keycap(key,glyph,true)
			key.Activated:Connect(onPress)
			fit()
		end
	end

	function FieldSheets.worn(parent: ScrollingFrame, data: View, selected: string?, selectItem: (string)->())
		local docked = parent.AbsoluteSize.X >= 440
		local rack = box(parent,"WornSlots",UDim2.new(1,-8,0,if docked then 174 else 82),UDim2.fromOffset(0,0))
		rack.LayoutOrder, rack.BackgroundTransparency = #parent:GetChildren()-1,1
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = if docked then Enum.FillDirection.Vertical else Enum.FillDirection.Horizontal
		layout.Padding,layout.SortOrder = UDim.new(0,6),Enum.SortOrder.LayoutOrder
		layout.Parent = rack
		local slots = {
			{"ARMOR","ui.bag.armor","ARMOR-01"},
			{"SHOE","ui.bag.footwear","SHOE-01"},
			{"BAG","ui.common.bag","BAG-01"},
		}
		for i, spec in slots do
			local worn: Projection.Item? = nil
			for _, item in data.equipped do
				if item.equipSlot == spec[1] then worn=item break end
			end
			local socket = Instance.new("TextButton")
			socket.Name, socket.Text, socket.AutoButtonColor = "Worn"..spec[1],"",worn~=nil
			socket:SetAttribute("EquipSlot",spec[1])
			socket:SetAttribute("Occupied",worn~=nil)
			socket.BackgroundColor3 = if worn then metal else Color3.fromRGB(32,39,37)
			socket.Size = if docked then UDim2.new(1,0,0,54) else UDim2.new(1/3,-4,1,0)
			socket.LayoutOrder, socket.BorderSizePixel = i,0
			socket.Parent=rack
			local imageId = if worn then Projection.itemContentId(worn) else spec[3]
			if imageId then
				artIn(socket,imageId,if docked then UDim2.fromOffset(39,43) else UDim2.new(1,-16,0,51),
					if docked then UDim2.fromOffset(2,4) else UDim2.fromOffset(8,3))
			end
			if not worn then
				local ghost = socket:FindFirstChild("Art")
				if ghost and ghost:IsA("ImageLabel") then
					ghost.ImageColor3,ghost.ImageTransparency = Color3.fromRGB(203,213,199),.37
				end
			end
			local tag = label(socket,"SlotLabel",tx(spec[2]),UDim2.new(1,-6,0,26),UDim2.new(0,3,1,-28))
			tag.TextWrapped,tag.TextSize,tag.Font=true,14,Enum.Font.GothamMedium
			tag.TextColor3 = if worn then palette.paper else palette.muted
			if docked then
				tag.Size,tag.Position=UDim2.new(1,-44,1,-8),UDim2.fromOffset(41,4)
				tag.TextXAlignment=Enum.TextXAlignment.Left
				tag.TextScaled=true
				local typeSize=Instance.new("UITextSizeConstraint")
				typeSize.MinTextSize,typeSize.MaxTextSize,typeSize.Parent=13,15,tag
			end
			local edge=box(socket,"Occupancy",UDim2.new(1,0,0,2),UDim2.new(0,0,1,-2))
			edge.BackgroundColor3=if worn and worn.id==selected then amber elseif worn then palette.green else Color3.fromRGB(68,79,71)
			if worn then
				local id=worn.id
				socket:SetAttribute("ItemId",id)
				socket.Activated:Connect(function() selectItem(id) end)
			else
				socket.Selectable=false
			end
		end
	end

	function FieldSheets.tray(
		parent: ScrollingFrame, items: {Projection.Item}, capacity: number, selected: string?, artIn: Thumbnail,
		nameOf: (Projection.Item) -> string, numberText: (number) -> string, onSelect: (string) -> ()
	)
		local tray = Instance.new("Frame")
		tray.Name, tray.BackgroundTransparency = "ItemTray", 1
		tray.LayoutOrder, tray.Size = #parent:GetChildren(), UDim2.new(1,-8,0,54)
		tray.Parent = parent
		local grid = Instance.new("UIGridLayout")
		grid.SortOrder, grid.CellSize, grid.CellPadding = Enum.SortOrder.LayoutOrder, UDim2.fromOffset(70,70), UDim2.fromOffset(5,5)
		grid.Parent = tray
		local function fit()
			local width = tray.AbsoluteSize.X
			if width <= 0 then return end
			local columns = math.clamp(math.floor((width+5)/65),1,8)
			local side = math.clamp(math.floor((width+5)/columns)-5,48,76)
			grid.CellSize = UDim2.new(1/columns,-5,0,side)
		end
		tray:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		fit()
		local function resize()
			tray.Size = UDim2.new(1,-8,0,grid.AbsoluteContentSize.Y)
		end
		grid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(resize)
		-- Empty cells describe spare capacity. Filled stacks always remain selectable.
		for index = 1, math.max(#items, math.min(capacity, 40)) do
			local item = items[index]
			if not item then
				local empty = Instance.new("Frame")
				empty.Name, empty.BackgroundColor3, empty.BackgroundTransparency = "Empty", metal, .64
				empty.BorderSizePixel, empty.LayoutOrder, empty.Parent = 0, index, tray
				continue
			end
			local tile = Instance.new("TextButton")
			tile.Name, tile.LayoutOrder = "SelectItem", index
			tile:SetAttribute("ItemId", item.id)
			tile.BackgroundColor3 = if selected == item.id then Color3.fromRGB(84,75,51) else metal
			tile.BorderSizePixel, tile.Text, tile.Parent = 0, "", tray
			local stroke = Instance.new("UIStroke")
			stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			stroke.Color = if selected == item.id then amber else Color3.fromRGB(85,104,89)
			stroke.Thickness, stroke.Parent = if selected == item.id then 2 else 1, tile
			local id = Projection.itemContentId(item)
			if not id or not artIn(tile,id,UDim2.new(1,-8,1,-8),UDim2.fromOffset(4,1)) then
				tile.Text, tile.TextSize, tile.TextWrapped = nameOf(item), 14, true
				tile.TextColor3 = Color3.fromRGB(239,237,218)
			end
			if selected == item.id then
				local indexTab = label(tile,"Selected","◆",UDim2.fromOffset(20,19),UDim2.fromOffset(0,0))
				indexTab.TextColor3,indexTab.ZIndex = amber,tile.ZIndex+2
			end
			local cap = if projection and projection.durabilityCaps then projection.durabilityCaps[item.id] else nil
			local ratio = EquipmentSheetModel.ratio(item.durability,cap)
			if ratio then
				local rail = box(tile,"Durability",UDim2.new(1,-8,0,3),UDim2.new(0,4,1,-5))
				local fill = box(rail,"Remaining",UDim2.fromScale(ratio,1),UDim2.fromOffset(0,0))
				fill.BackgroundColor3 = if ratio <= .2 then palette.red else palette.green
			end
			local count = Instance.new("TextLabel")
			count.Name, count.Text = "Quantity", numberText(item.quantity)
			count.Font, count.TextSize = Enum.Font.GothamBold, 14
			count.TextColor3, count.BackgroundColor3 = Color3.fromRGB(243,239,219), ink
			count.BackgroundTransparency, count.BorderSizePixel = .14, 0
			count.AnchorPoint, count.Position = Vector2.new(1,1), UDim2.new(1,-2,1,-9)
			count.Size, count.AutomaticSize = UDim2.fromOffset(18,17), Enum.AutomaticSize.X
			count.ZIndex, count.Parent = tile.ZIndex+2, tile
			tile.Activated:Connect(function() onSelect(item.id) end)
		end
		resize()
	end

	-- A rail for worn gear, a bin for loose stacks and a separate illuminated inspection surface.
	-- Each keeps the existing button instance and server callback when the panel is laid out.
	local function packColumns(parent: ScrollingFrame, inspect: boolean)
		local spread = box(parent,"FieldSpread",UDim2.new(1,-5,0,0),UDim2.fromOffset(0,0))
		spread.AutomaticSize,spread.BackgroundTransparency = Enum.AutomaticSize.Y,1
		local dockWidth = if inspect then 128 else math.clamp(math.floor(parent.AbsoluteSize.X*.24),116,162)
		local function section(name: string, width: UDim, x: UDim): Frame
			local pane = box(spread,name,UDim2.new(width,UDim.new()),UDim2.new(x,UDim.new()))
			pane.AutomaticSize,pane.BackgroundTransparency = Enum.AutomaticSize.Y,1
			column(pane,5)
			return pane
		end
		local dock = section("LoadoutDock",UDim.new(0,dockWidth),UDim.new())
		local fraction = if inspect then .53 else 1
		local tray = section("Tray",UDim.new(fraction,-dockWidth-7),UDim.new(0,dockWidth+6))
		local details = if inspect then section("Details",UDim.new(1-fraction,-4),UDim.new(fraction,4)) else nil
		local group = dock
		for _,child in parent:GetChildren() do
			if child == spread or not child:IsA("GuiObject") then continue end
			if child.Name == "PackCapacity" then group = tray end
			if child.Name == "Item" and details then group = details end
			child.Parent = group
		end
	end

	-- Loot retains the two-sided source/destination spread.
	function FieldSheets.arrange(parent: ScrollingFrame)
		local rail=parent:FindFirstChild("BagActionRail")
		if page == "Bag" then
			if parent.AbsoluteSize.X >= 440 and parent:FindFirstChild("WornSlots") then
				packColumns(parent,parent:FindFirstChild("Item") ~= nil and parent.AbsoluteSize.X >= 560)
			end
			return
		end
		if parent.AbsoluteSize.X < 560 or (rail and rail:GetAttribute("Compact")) then return end
		local before, after = {}, {}
		local detail = false
		for _, child in parent:GetChildren() do
			if not child:IsA("GuiObject") then continue end
			if child.Name == "Item" then detail = true end
			table.insert(if detail then after else before, child)
		end
		if #after == 0 or #before == 0 then return end
		local spread = Instance.new("Frame")
		spread.Name, spread.BackgroundTransparency = "FieldSpread", 1
		spread.Size, spread.AutomaticSize = UDim2.new(1,-4,0,0), Enum.AutomaticSize.Y
		spread.Parent = parent
		for index, children in {before, after} do
			local columnFrame = Instance.new("Frame")
			columnFrame.Name = if index == 1 then "Tray" else "Details"
			columnFrame.BackgroundTransparency = 1
			columnFrame.Position = if index == 1 then UDim2.fromOffset(0,0) else UDim2.new(.49,4,0,0)
			columnFrame.Size = UDim2.new(if index == 1 then .49 else .51, -4, 0, 0)
			columnFrame.AutomaticSize, columnFrame.Parent = Enum.AutomaticSize.Y, spread
			column(columnFrame, 6)
			for _, child in children do child.Parent = columnFrame end
		end
	end

	return table.freeze(FieldSheets)
end)()
local workSelection = { bag = "", inspecting = false, loot = "", source = "", run = "", nonce = "", cancelJob = "", quantity = 1 }

local function selectContext(data: View)
	if workSelection.run ~= data.runId or workSelection.nonce ~= data.sessionNonce then
		workSelection.run, workSelection.nonce = data.runId, data.sessionNonce
		workSelection.bag, workSelection.loot, workSelection.source, workSelection.cancelJob = "", "", "", ""
		workSelection.quantity, workSelection.inspecting = 1, false
	end
end

local function itemTitle(item: Projection.Item): string
	local id = Projection.itemContentId(item)
	return publicContentName(id or tr(item.name),tr(item.name))
end

local function bagPage(data: View, redraw: () -> ())
	selectContext(data)
	local chosen: Projection.Item? = nil
	local equipped = false
	for _, item in data.items do
		if item.id == workSelection.bag then chosen = item break end
	end
	if not chosen then
		for _, item in data.equipped do
			if item.id == workSelection.bag then chosen, equipped = item, true break end
		end
	end
	if not chosen then
		chosen = data.items[1] or data.equipped[1]
		equipped = #data.items == 0 and chosen ~= nil
	end
	local compact = gui.AbsoluteSize.X > 0 and (gui.AbsoluteSize.X < 780 or gui.AbsoluteSize.Y < 440)
	local function selectItem(id: string)
		workSelection.bag,workSelection.inspecting = id,true
		if compact then list.CanvasPosition = Vector2.zero end
		redraw()
	end
	if not compact or not workSelection.inspecting or not chosen then
		heading("ui.common.equipment")
		FieldSheets.worn(list,data,if chosen then chosen.id else nil,selectItem)
		FieldSheets.capacity(list,#data.items,data.bagCapacity)
		if #data.items == 0 then row(tx("ui.common.your.bag.is.empty"),nil,nil) end
		FieldSheets.tray(list,data.items,data.bagCapacity,if chosen then chosen.id else nil,artIn,itemTitle,formatNumber,selectItem)
		if compact and chosen then return end
	end
	if not chosen then FieldSheets.emptyRack(list) return end
	local item = chosen
	if not compact then itemCard(item,true,equipped) end
	local action=FieldSheets.actionRail(list,compact)
	if compact then
		action(tx("ui.common.back"),"ReturnToBag","bag",function()
			workSelection.inspecting=false
			list.CanvasPosition=Vector2.zero
			redraw()
		end)
		itemCard(item,true,equipped)
	end
	if item.durability == 0 then row(tx("ui.bag.broken.repair.required"),nil,nil) end
	if equipped then
		action(tx("ui.gear.unequip"),"Unequip","equip", function()
			requests.send("Inventory.Unequip", {equipSlot=item.equipSlot})
		end)
		return
	end
	if item.usable then
		action(tx("ui.gear.ready"),"Use","use", function()
			useItem = item.id
			setPage(nil)
		end)
	end
	if item.equipSlot then
		action(tx("ui.bag.equip"),"Equip","equip", function()
			requests.send("Inventory.Equip", {itemId=item.id, equipSlot=item.equipSlot})
		end)
	end
	local state = ClientState.read()
	if state then
		local selected = state.fullSnapshot.selectedSlot
		local assigned = data.quickslots[selected] == item.id
		action((if assigned then "✓ " else "") .. tx("ui.gear.slot",{slot=selected}),"Assign","assign", function()
			requests.send("Inventory.SetQuickslot", {index=selected, itemId=item.id})
		end)
	end
	if item.robot then
		action(tx("ui.gear.deploy"),"PlaceRobot","explore", function()
			local root = rootPart()
			if root then
				local position = root.Position + root.CFrame.LookVector * 6
				requests.send("Robot.Place", {robotItemId=item.id, position={position.X,position.Y,position.Z}})
			end
		end)
	end
	if item.build then
		for _, build in data.builds or {} do
			if build.itemId ~= item.id then continue end
			action(tx("ui.common.preview"),"Preview","workshop", function()
				clearPreview()
				placement, rotation = build, 0
				setPage(nil)
				message(tx("ui.common.select.ground.rotate.then.place"))
			end)
			break
		end
	end
	if not preview then
		local storage = data.storage
		if storage then
			action(tx("ui.loot.store"),"Store","claim", function()
				requests.send("Inventory.Move",{fromContainerId="bag",toContainerId=storage.id,itemId=item.id,quantity=item.quantity})
			end)
		end
		action(tx("ui.gear.drop"),"DropItem","drop", function()
			requests.send("Inventory.Drop", {itemId=item.id, quantity=1})
		end)
	end
end

local function lootPage(data: View, redraw: () -> ())
	selectContext(data)
	local loot = data.loot
	if not loot then row(tx("ui.common.no.open.loot.source"), nil, nil) return end
	local source = if loot.kind == "SITE" then loot.siteId or loot.name elseif loot.kind == "BOSS" then tx("ui.common.boss.reward") elseif loot.kind ~= nil then tx("ui.common.dropped.items") else tr(loot.name)
	FieldSheets.manifest(list, tx("ui.loot.salvage"), {
		{caption=tx("ui.robot.source"),value=source},
		{caption=tx("ui.common.bag"),value=tx("ui.common.bag.used.capacity",{used=#data.items,capacity=data.bagCapacity})},
	})
	if #loot.items == 0 then row(tx("ui.common.no.items.remain"), nil, nil) return end
	if workSelection.source ~= loot.id then
		workSelection.source, workSelection.loot, workSelection.quantity = loot.id, "", 1
	end
	local selected = loot.items[1]
	for _, item in loot.items do if item.id == workSelection.loot then selected = item break end end
	if workSelection.loot ~= selected.id then workSelection.loot, workSelection.quantity = selected.id, selected.quantity end
	local quantity = math.clamp(workSelection.quantity, 1, selected.quantity)
	FieldSheets.tray(list, loot.items, #loot.items, selected.id, artIn, itemTitle, formatNumber, function(id)
		workSelection.loot, workSelection.quantity = id, 1
		redraw()
	end)
	itemCard(selected,true)
	if selected.quantity > 1 then
		local adjust = box(list, "LootQuantity", UDim2.new(1,-8,0,48), UDim2.fromOffset(0,0))
		adjust.LayoutOrder = #list:GetChildren()-1
		local caption = label(adjust, "Quantity", tx("ui.loot.quantity") .. "  " .. formatNumber(quantity) .. " / " .. formatNumber(selected.quantity), UDim2.new(1,-124,1,0), UDim2.fromOffset(8,0))
		caption.TextWrapped, caption.TextXAlignment = true, Enum.TextXAlignment.Left
		for offset, delta in {-1,1} do
			local control = button(adjust, if delta == 1 then "More" else "Less", if delta == 1 then "+" else "−", UDim2.fromOffset(46,44), UDim2.new(1,-110+(offset-1)*53,0,2))
			control.Activated:Connect(function()
				workSelection.quantity = math.clamp(quantity+delta, 1, selected.quantity)
				redraw()
			end)
		end
	end
	row(tx("ui.common.target.take",{target=itemTitle(selected)}) .. "   ×" .. formatNumber(quantity), "Take", function()
		requests.send("Loot.Take",{sourceContainerId=loot.id,itemId=selected.id,quantity=quantity})
	end)
	row(tx("ui.loot.take.all"), "TakeAll", function()
		requests.send("Loot.TakeAll",{sourceContainerId=loot.id})
	end)
end

local FieldPrint = (function()
	-- Ink, stock and hardware shared by the workbench and recovery sheet.
	local Print = {
		ink = Color3.fromRGB(28, 39, 35), steel = Color3.fromRGB(62, 78, 69),
		paper = Color3.fromRGB(234, 224, 196), white = Color3.fromRGB(245, 242, 220),
		brass = Color3.fromRGB(238, 178, 91), mint = Color3.fromRGB(158, 206, 178),
		rust = Color3.fromRGB(146, 65, 45),
	}
	function Print.block(parent: Instance, name: string, size: UDim2, pos: UDim2, color: Color3): Frame
		local frame = Instance.new("Frame")
		frame.Name, frame.Size, frame.Position = name, size, pos
		frame.BorderSizePixel, frame.BackgroundColor3, frame.Parent = 0, color, parent
		return frame
	end
	function Print.text(parent: Instance, name: string, value: string, size: UDim2, pos: UDim2, fontSize: number, color: Color3): TextLabel
		local label = Instance.new("TextLabel")
		label.Name, label.Text, label.Size, label.Position = name, value, size, pos
		label.BackgroundTransparency, label.TextWrapped, label.TextXAlignment = 1, true, Enum.TextXAlignment.Left
		label.Font, label.TextSize, label.TextColor3, label.Parent = Enum.Font.GothamMedium, fontSize, color, parent
		return label
	end
	function Print.button(parent: Instance, name: string, value: string, size: UDim2, pos: UDim2, bg: Color3, fg: Color3, callback: () -> ()): TextButton
		local button = Instance.new("TextButton")
		button.Name, button.Size, button.Position = name, size, pos
		button.BorderSizePixel, button.Text, button.TextWrapped = 0, value, true
		button.BackgroundColor3, button.TextColor3 = bg, fg
		button.Font, button.TextSize, button.Parent = Enum.Font.GothamBold, 14, parent
		button.Activated:Connect(callback)
		return button
	end
	function Print.line(parent: GuiObject, color: Color3, weight: number)
		local edge = Instance.new("UIStroke")
		edge.ApplyStrokeMode, edge.Color, edge.Thickness, edge.Parent = Enum.ApplyStrokeMode.Border, color, weight, parent
	end
	function Print.flow(parent: GuiObject, gap: number, horizontal: boolean?)
		local flow = Instance.new("UIListLayout")
		flow.SortOrder, flow.Padding = Enum.SortOrder.LayoutOrder, UDim.new(0, gap)
		if horizontal then flow.FillDirection = Enum.FillDirection.Horizontal end
		flow.Parent = parent
	end
	function Print.scroll(parent: Instance, name: string, size: UDim2, pos: UDim2, horizontal: boolean?): ScrollingFrame
		local pane = Instance.new("ScrollingFrame")
		pane.Name, pane.Size, pane.Position = name, size, pos
		pane.CanvasSize = UDim2.fromOffset(0,0)
		pane.AutomaticCanvasSize = if horizontal then Enum.AutomaticSize.X else Enum.AutomaticSize.Y
		pane.ScrollingDirection = if horizontal then Enum.ScrollingDirection.X else Enum.ScrollingDirection.Y
		pane.BackgroundTransparency, pane.BorderSizePixel, pane.ScrollBarThickness = 1, 0, 3
		pane.ScrollBarImageColor3, pane.Parent = Print.brass, parent
		return pane
	end
	return table.freeze(Print)
end)()
local Fabrication = (function()
	type Recipe = { id: string, outputId: string, stationTypeId: string?, durationSeconds: number?,
		ingredients: {{contentId: string, required: number, bag: number, storage: number?}}?, canStart: boolean?, reason: string? }
	type Job = { status: string, remainingSeconds: number, totalSeconds: number?, receipt: string?, partial: boolean, claim: (() -> ())? }
	type Input = {
		categories: {string}, category: number, choices: {Recipe}, current: Recipe?, page: number, pages: number, columns: number,
		selectCategory: (number) -> (), selectRecipe: (string) -> (), turn: (number) -> (), act: (() -> ())?, verb: string, reason: string?,
		instant: boolean, job: Job?, inset: number, scroll: { x: number, y: number, detail: number },
		tx: (string) -> string, content: (string) -> string, num: (number) -> string, time: (number) -> string,
		art: (GuiObject,string,UDim2,UDim2,boolean?) -> boolean,
	}
	local icons = {"FAC-01","MELEE-01","TOOL-01","ARMOR-01","FOOD-01","FAC-03","BOT-01","MAT-03"}
	-- A thumb-scrollable tool index leaves the top of the bench free for the work order.
	local function categories(parent: Frame, m: Input, compact: boolean)
		local pane = FieldPrint.scroll(parent,"RecipeCategories",UDim2.new(1,0,1,0),UDim2.fromOffset(0,0))
		FieldPrint.flow(pane,4)
		for index,key in m.categories do
			local selected = index == m.category
			local tab = FieldPrint.button(pane,"RecipeCategory",m.tx(key),UDim2.new(1,-4,0,if compact then 44 else 49),
				UDim2.fromOffset(0,0),if selected then FieldPrint.brass else FieldPrint.steel,FieldPrint.white,function() m.selectCategory(index) end)
			tab.LayoutOrder=index
			tab:SetAttribute("CategoryIndex",index)
			if m.art(tab,icons[index],UDim2.fromOffset(35,35),UDim2.new(.5,-17,.5,-17)) then tab.TextTransparency=1 end
			if selected then
				FieldPrint.block(tab,"IndexTongue",UDim2.fromOffset(4,19),UDim2.new(0,1,.5,-9),FieldPrint.ink)
				tab.TextColor3=FieldPrint.ink
			end
		end
		pane.CanvasPosition=Vector2.new(0,m.scroll.x)
		pane:GetPropertyChangedSignal("CanvasPosition"):Connect(function() m.scroll.x=pane.CanvasPosition.Y end)
	end
	local function gallery(parent: Frame, m: Input, compact: boolean)
		local caption = FieldPrint.text(parent,"SelectedCategory",m.tx(m.categories[m.category]),UDim2.new(1,-8,0,32),
			UDim2.fromOffset(4,0),if compact then 14 else 18,FieldPrint.white)
		caption.Font=Enum.Font.GothamBold
		local gridPane = FieldPrint.scroll(parent,"RecipeGallery",UDim2.new(1,-7,1,-79),UDim2.fromOffset(3,33))
		local grid = Instance.new("UIGridLayout")
		grid.FillDirectionMaxCells, grid.SortOrder = m.columns, Enum.SortOrder.LayoutOrder
		local function fit()
			local rows=if compact then 2 else 3
			local height=math.clamp(math.floor((gridPane.AbsoluteSize.Y-5*(rows-1))/rows),if compact then 48 else 76,if compact then 78 else 128)
			grid.CellSize=UDim2.new(1/m.columns,-5,0,height)
		end
		grid.CellPadding=UDim2.fromOffset(4,5)
		fit()
		gridPane:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		grid.Parent = gridPane
		for index,entry in m.choices do
			local on = m.current ~= nil and m.current.id==entry.id
			local tile = FieldPrint.button(gridPane,"SelectRecipe",m.content(entry.outputId),UDim2.fromOffset(60,60),UDim2.fromOffset(0,0),
				if on then Color3.fromRGB(94,82,53) else Color3.fromRGB(43,56,48), FieldPrint.white, function() m.selectRecipe(entry.id) end)
			tile.LayoutOrder = index
			tile:SetAttribute("RecipeId",entry.id)
			if m.art(tile,entry.outputId,UDim2.new(1,-9,1,-7),UDim2.fromOffset(4,3)) then tile.TextTransparency=1 end
			if on then
				FieldPrint.line(tile,FieldPrint.brass,2)
				FieldPrint.block(tile,"Selection",UDim2.fromOffset(13,4),UDim2.fromOffset(0,0),FieldPrint.brass)
			end
		end
		gridPane.CanvasPosition=Vector2.new(0,m.scroll.y)
		gridPane:GetPropertyChangedSignal("CanvasPosition"):Connect(function() m.scroll.y=gridPane.CanvasPosition.Y end)
		local pager = FieldPrint.block(parent,"RecipePages",UDim2.new(1,-6,0,44),UDim2.new(0,3,1,-44),FieldPrint.ink)
		local number = FieldPrint.text(pager,"Page",m.num(m.page).." / "..m.num(m.pages),UDim2.new(1,-90,1,0),UDim2.fromOffset(45,0),14,FieldPrint.paper)
		number.TextXAlignment=Enum.TextXAlignment.Center
		for _,step in {-1,1} do
			if m.page+step < 1 or m.page+step > m.pages then continue end
			FieldPrint.button(pager,if step<0 then "PreviousRecipes" else "NextRecipes",if step<0 then "‹" else "›",UDim2.fromOffset(44,44),
				if step<0 then UDim2.fromOffset(0,0) else UDim2.new(1,-44,0,0),FieldPrint.steel,FieldPrint.white,function() m.turn(step) end)
		end
	end
	local function preview(parent: ScrollingFrame, recipe: Recipe, m: Input, compact: boolean)
		local height = if compact then 74 else math.clamp(math.floor(parent.AbsoluteSize.Y*.38),110,166)
		local plate=FieldPrint.block(parent,"RecipeDetail",UDim2.new(1,-3,0,height),UDim2.fromOffset(0,0),Color3.fromRGB(53,68,58))
		plate.LayoutOrder=1
		local mount=FieldPrint.block(plate,"ProofMount",UDim2.new(.38,0,1,0),UDim2.fromOffset(0,0),FieldPrint.steel)
		FieldPrint.block(mount,"Clamp",UDim2.new(.35,0,0,3),UDim2.new(.325,0,0,3),FieldPrint.mint)
		DetailPortrait.bind(mount,recipe.outputId,UDim2.new(1,-6,1,-8),UDim2.fromOffset(3,4),artIn)
		local slip=FieldPrint.block(plate,"OutputTicket",UDim2.new(.62,-2,1,0),UDim2.new(.38,2,0,0),FieldPrint.paper)
		local text=FieldPrint.text(slip,"OutputName",m.content(recipe.outputId),UDim2.new(1,-14,.59,0),UDim2.fromOffset(8,1),
			if compact then 17 else 22,FieldPrint.ink)
		text.Font=Enum.Font.GothamBold
		local spec = {}
		if recipe.stationTypeId then table.insert(spec,m.content(recipe.stationTypeId)) end
		if recipe.durationSeconds then table.insert(spec,m.time(recipe.durationSeconds)) end
		FieldPrint.text(slip,"Specification",table.concat(spec,"  ·  "),UDim2.new(1,-14,.41,-1),UDim2.new(0,8,.59,0),13,FieldPrint.ink)
		local costs=recipe.ingredients
		if not costs then
			local pending=FieldPrint.text(parent,"Pending",m.tx("ui.common.awaiting.ingredient.and.timing.details"),UDim2.new(1,-8,0,48),UDim2.fromOffset(0,0),14,FieldPrint.paper)
			pending.LayoutOrder=2
			return
		end
		if #costs == 0 then return end
		local rack=FieldPrint.block(parent,"MaterialLedger",UDim2.new(1,-3,0,0),UDim2.fromOffset(0,0),FieldPrint.paper)
		rack.AutomaticSize,rack.LayoutOrder=Enum.AutomaticSize.Y,2
		FieldPrint.flow(rack,2)
		if not compact then
			local header=FieldPrint.text(rack,"Ingredients",m.tx("ui.common.ingredients"),UDim2.new(1,-9,0,24),
				UDim2.fromOffset(0,0),14,FieldPrint.ink)
			header.Font=Enum.Font.GothamBold
		end
		local function material(line: Frame, cost: {contentId: string, required: number, bag: number, storage: number?}, pos: number, width: number)
			local stock=EquipmentSheetModel.stock(cost,m.instant)
			local row=FieldPrint.block(line,"Ingredient",UDim2.new(width,-1,1,0),UDim2.fromScale(pos,0),FieldPrint.paper)
			row:SetAttribute("ContentId",cost.contentId)
			row:SetAttribute("Stock",stock)
			local ix=if compact then 28 else 40
			m.art(row,cost.contentId,UDim2.fromOffset(ix,ix),UDim2.new(0,4,.5,-math.floor(ix/2)))
			local left=ix+8
			local held=if m.instant or stock=="IN_BAG" and cost.storage==nil then m.num(cost.bag)
				elseif cost.storage~=nil then m.num(cost.bag+cost.storage) else "—"
			local name=FieldPrint.text(row,"Material",m.content(cost.contentId),UDim2.new(1,-left-3,0,if compact then 25 else 28),
				UDim2.fromOffset(left,0),if compact then 13 else 16,FieldPrint.ink)
			name.Font,name.AutomaticSize=Enum.Font.GothamBold,Enum.AutomaticSize.Y
			local qty=FieldPrint.text(row,"AvailableRequired",held.." / "..m.num(cost.required),UDim2.new(1,-left-2,0,22),
				UDim2.fromOffset(left,if compact then 24 else 26),if compact then 14 else 17,if stock=="SHORT" then FieldPrint.rust else FieldPrint.ink)
			qty.Font,qty.AutomaticSize=Enum.Font.GothamBold,Enum.AutomaticSize.Y
			-- Preserve the public bag/storage split even on a small work order.
			local origin=m.tx("ui.common.bag").." "..m.num(cost.bag)
			if not m.instant then
				origin..="  ·  "..m.tx("ui.common.storage").." "..(if cost.storage~=nil then m.num(cost.storage) else "—")
			end
			local source=FieldPrint.text(row,"StockSources",origin,UDim2.new(1,-8,0,24),UDim2.new(0,5,1,-28),13,FieldPrint.ink)
			source.AutomaticSize=Enum.AutomaticSize.Y
			local function typeset()
				local nameH,qtyH,sourceH=name.AbsoluteSize.Y,qty.AbsoluteSize.Y,source.AbsoluteSize.Y
				qty.Position=UDim2.fromOffset(left,nameH)
				source.Position=UDim2.fromOffset(5,nameH+qtyH+1)
				local required=nameH+qtyH+sourceH+6
				if required>line.Size.Y.Offset then line.Size=UDim2.new(1,0,0,required) end
			end
			for _,word in {name,qty,source} do word:GetPropertyChangedSignal("AbsoluteSize"):Connect(typeset) end
			typeset()
			local amount=if m.instant then cost.bag elseif cost.storage~=nil then cost.bag+cost.storage else nil
			local fraction=EquipmentSheetModel.ratio(amount,cost.required)
			if fraction then
				local track=FieldPrint.block(row,"MaterialCapacity",UDim2.new(1,-8,0,3),UDim2.new(0,4,1,-4),Color3.fromRGB(188,181,158))
				FieldPrint.block(track,"InStock",UDim2.fromScale(fraction,1),UDim2.fromOffset(0,0),
					if stock=="SHORT" then FieldPrint.rust else Color3.fromRGB(66,115,90))
			end
		end
		local columns=if parent.AbsoluteSize.X >= 290 then 2 else 1
		for startIndex=1,#costs,columns do
			local line=FieldPrint.block(rack,"MaterialLine",UDim2.new(1,0,0,if compact then 78 else 85),UDim2.fromOffset(0,0),FieldPrint.ink)
			line.LayoutOrder=startIndex
			local cells = math.min(columns,#costs-startIndex+1)
			for offset=0,cells-1 do
				material(line,costs[startIndex+offset],offset/cells,1/cells)
			end
		end
	end
	local function controls(parent: Frame, content: ScrollingFrame, m: Input)
		local footer=FieldPrint.block(parent,"WorkbenchControl",UDim2.new(1,-3,0,46),UDim2.new(0,0,1,-46),FieldPrint.ink)
		local job=m.job
		if job then
			local ready=job.status=="READY"
			local progress=FieldPrint.block(content,"StationJob",UDim2.new(1,-4,0,34),UDim2.fromOffset(0,0),FieldPrint.steel)
			progress.LayoutOrder=0
			local info=FieldPrint.text(progress,"JobStatus",if job.receipt then job.receipt elseif ready then m.tx("ui.craft.ready.to.claim") else m.tx(EquipmentSheetModel.jobStatus(job.status)).."  ·  "..m.time(math.ceil(job.remainingSeconds)),UDim2.new(1,-8,1,-6),UDim2.fromOffset(4,0),14,FieldPrint.white)
			info.Font=Enum.Font.GothamBold
			if ready or (job.totalSeconds and job.totalSeconds>0) then
				local ratio=if ready then 1 else math.clamp(1-job.remainingSeconds/(job.totalSeconds :: number),0,1)
				FieldPrint.block(progress,"Completed",UDim2.new(ratio,0,0,4),UDim2.new(0,0,1,-4),if ready then FieldPrint.mint else FieldPrint.brass)
			end
		end
		local act=if m.reason then nil else m.act
		local claim=if job then job.claim else nil
		if claim then
			local width=if act then .5 else 1
			FieldPrint.button(footer,"Claim",m.tx(if job and job.partial then "ui.craft.claim.remainder" else "ui.common.claim.output"),UDim2.new(width,-1,1,0),UDim2.fromOffset(0,0),FieldPrint.mint,FieldPrint.ink,claim)
		end
		if act then
			local start=if claim then .5 else 0
			local execute=FieldPrint.button(footer,"RunRecipe",m.tx(m.verb),UDim2.new(1-start,-1,1,0),UDim2.fromScale(start,0),FieldPrint.brass,FieldPrint.ink,act)
			Instrument.keycap(execute,if m.verb=="ui.common.preview" then "workshop" else "craft",false)
		elseif not claim then
			local condition=m.reason or (if job then m.tx(EquipmentSheetModel.jobStatus(job.status)) else m.tx("ui.common.approach.the.required.station"))
			local note=FieldPrint.text(footer,"StartCondition",condition,UDim2.new(1,-12,1,0),UDim2.fromOffset(6,0),14,FieldPrint.paper)
			note.TextXAlignment=Enum.TextXAlignment.Center
		end
	end
	local function draw(parent: ScrollingFrame, m: Input)
		local compact=parent.AbsoluteSize.Y<380 or parent.AbsoluteSize.X<630
		local board=FieldPrint.block(parent,"FabricationBench",UDim2.new(1,-5,0,math.max(192,parent.AbsoluteSize.Y-m.inset-5)),UDim2.fromOffset(0,0),FieldPrint.ink)
		board.LayoutOrder=#parent:GetChildren()
		local indexWidth=if compact then 50 else 60
		local spine=FieldPrint.block(board,"ToolIndex",UDim2.new(0,indexWidth,1,0),UDim2.fromOffset(0,0),FieldPrint.ink)
		categories(spine,m,compact)
		local split=if compact then .40 else .44
		local rack=FieldPrint.block(board,"Patterns",UDim2.new(split,-indexWidth-5,1,0),UDim2.fromOffset(indexWidth+3,0),FieldPrint.ink)
		gallery(rack,m,compact)
		local sheet=FieldPrint.block(board,"WorkOrder",UDim2.new(1-split,-4,1,0),UDim2.new(split,3,0,0),FieldPrint.ink)
		local content=FieldPrint.scroll(sheet,"Blueprint",UDim2.new(1,0,1,-49),UDim2.fromOffset(0,0))
		FieldPrint.flow(content,3)
		if m.current then preview(content,m.current,m,compact) else
			FieldPrint.text(content,"Empty",m.tx("ui.common.no.recipes.available.in.this.category"),UDim2.new(1,-5,0,62),UDim2.fromOffset(0,0),15,FieldPrint.paper)
		end
		controls(sheet,content,m)
		content.CanvasPosition=Vector2.new(0,m.scroll.detail)
		content:GetPropertyChangedSignal("CanvasPosition"):Connect(function() m.scroll.detail=content.CanvasPosition.Y end)
	end
	return table.freeze({draw=draw})
end)()
local RecoverySheet = (function()
	type Model = {
		day: string, survivalTime: string, rights: string, state: string, confirming: boolean,
		pending: boolean, failed: boolean, note: string?, tx: (string) -> string,
		revive: (() -> ())?, reviveText: string?, reset: () -> (), cancel: () -> (),
	}

	local function copy(parent: Frame, name: string, value: string, size: number, color: Color3, order: number): TextLabel
		local line=FieldPrint.text(parent,name,value,UDim2.new(1,0,0,size+5),UDim2.fromOffset(0,0),size,color)
		line.AutomaticSize,line.LayoutOrder=Enum.AutomaticSize.Y,order
		return line
	end

	local function column(parent: Frame, name: string, size: UDim2, position: UDim2, color: Color3, order: number): Frame
		local area=FieldPrint.block(parent,name,size,position,color)
		area.AutomaticSize,area.LayoutOrder=Enum.AutomaticSize.Y,order
		local inset=Instance.new("UIPadding")
		inset.PaddingTop,inset.PaddingBottom=UDim.new(0,8),UDim.new(0,9)
		inset.PaddingLeft,inset.PaddingRight=UDim.new(0,12),UDim.new(0,12)
		inset.Parent=area
		FieldPrint.flow(area,6)
		return area
	end

	local function incident(parent: Frame, m: Model, narrow: boolean)
		-- The folded roll-call strip carries only the last authoritative day and active time.
		local strip=FieldPrint.block(parent,"IncidentTag",UDim2.new(1,0,0,if narrow then 94 else 66),UDim2.fromOffset(0,0),FieldPrint.paper)
		strip.LayoutOrder=1
		local stamp=FieldPrint.block(strip,"StruckSignal",UDim2.fromOffset(43,strip.Size.Y.Offset),UDim2.fromOffset(0,0),FieldPrint.rust)
		local metal=FieldPrint.block(stamp,"Tag",UDim2.fromOffset(20,29),UDim2.new(.5,-10,.5,-14),FieldPrint.paper)
		metal.Rotation=-12
		local eyelet=FieldPrint.block(metal,"Eyelet",UDim2.fromOffset(5,5),UDim2.fromOffset(7,3),FieldPrint.rust)
		round(eyelet,3)
		local strike=FieldPrint.block(metal,"Strike",UDim2.fromOffset(26,3),UDim2.fromOffset(-3,16),FieldPrint.rust)
		strike.Rotation=-28
		local caption=FieldPrint.text(strip,"Run",m.tx("ui.death.run.ended"),UDim2.new(if narrow then 1 else .46,-62,0,23),UDim2.fromOffset(55,4),14,FieldPrint.rust)
		caption.Font=Enum.Font.GothamBold
		local day=FieldPrint.text(strip,"SurvivedTo",m.day,UDim2.new(if narrow then 1 else .46,-60,0,34),UDim2.fromOffset(54,25),26,FieldPrint.ink)
		day.Font=Enum.Font.GothamBlack
		local divider=FieldPrint.block(strip,"RecordFold",if narrow then UDim2.new(1,-66,0,1) else UDim2.new(0,1,1,-22),if narrow then UDim2.fromOffset(55,60) else UDim2.new(.48,0,0,11),FieldPrint.steel)
		divider.BackgroundTransparency=.5
		local time=FieldPrint.text(strip,"ActiveTime",m.survivalTime,if narrow then UDim2.new(1,-65,0,26) else UDim2.new(.52,-22,1,-8),if narrow then UDim2.fromOffset(55,64) else UDim2.new(.48,11,0,4),15,FieldPrint.ink)
		time.Font=Enum.Font.RobotoMono
	end

	local function draw(parent: ScrollingFrame, m: Model)
		local field=FieldPrint.block(parent,"RecoveryRecord",UDim2.new(1,-6,0,0),UDim2.fromOffset(0,0),FieldPrint.ink)
		field.AutomaticSize,field.BackgroundTransparency=Enum.AutomaticSize.Y,1
		FieldPrint.flow(field,8)
		incident(field,m,parent.AbsoluteSize.X<405)
		if m.pending or m.failed then
			local state=if m.pending then (if m.confirming then "ui.death.saving" else "ui.craft.pending") else "ui.death.request.failed.refresh.rights.and.state"
			copy(field,if m.pending then "Pending" else "Failure",m.tx(state),15,FieldPrint.brass,2)
			if m.pending then return end
		end
		local route=FieldPrint.block(field,"RightsAndRecovery",UDim2.new(1,0,0,0),UDim2.fromOffset(0,0),FieldPrint.ink)
		route.AutomaticSize,route.BackgroundTransparency,route.LayoutOrder=Enum.AutomaticSize.Y,1,3
		local split=parent.AbsoluteSize.X>=530
		if m.confirming then
			local form=column(route,"ConfirmRecovery",UDim2.new(1,0,0,0),UDim2.fromOffset(0,0),FieldPrint.ink,1)
			FieldPrint.line(form,FieldPrint.rust,1)
			copy(form,"ConfirmationTitle",m.tx("ui.death.start.a.new.run"),19,FieldPrint.brass,1).Font=Enum.Font.GothamBold
			copy(form,"ResetConsequences",m.tx("ui.death.resetConsequences"),15,FieldPrint.paper,2)
			local h=if split then 49 else 104
			local actions=FieldPrint.block(form,"ResetActions",UDim2.new(1,0,0,h),UDim2.fromOffset(0,0),FieldPrint.ink)
			actions.LayoutOrder=3
			local width=if split then UDim2.new(.5,-4,0,49) else UDim2.new(1,0,0,49)
			FieldPrint.button(actions,"CancelNewRun",m.tx("ui.action.cancel"),width,UDim2.fromOffset(0,0),FieldPrint.steel,FieldPrint.white,m.cancel)
			FieldPrint.button(actions,"NewRun",m.tx("ui.death.confirm.free.reset"),width,if split then UDim2.new(.5,4,0,0) else UDim2.fromOffset(0,55),FieldPrint.rust,FieldPrint.white,m.reset)
			return
		end
		if not split then FieldPrint.flow(route,7) end
		local size=if split then UDim2.new(.5,-4,0,0) else UDim2.new(1,0,0,0)
		local pass=column(route,"ReviveTicket",size,UDim2.fromOffset(0,0),FieldPrint.steel,1)
		local rightsColor=if m.state=="CONFIRMED" then FieldPrint.white else FieldPrint.brass
		copy(pass,"Rights",m.rights,16,rightsColor,1).Font=Enum.Font.GothamBold
		if m.note then copy(pass,"Terms",m.note,14,FieldPrint.paper,2) end
		if m.revive and m.reviveText then
			local use=FieldPrint.button(pass,"Revive",m.reviveText,UDim2.new(1,0,0,49),UDim2.fromOffset(0,0),FieldPrint.mint,FieldPrint.ink,m.revive)
			use.LayoutOrder=3
		end
		local reset=column(route,"RestartSlip",size,if split then UDim2.new(.5,4,0,0) else UDim2.fromOffset(0,0),FieldPrint.ink,2)
		FieldPrint.line(reset,FieldPrint.rust,1)
		copy(reset,"ResetMeaning",m.tx("ui.death.resetConsequences"),15,FieldPrint.paper,1)
		local begin=FieldPrint.button(reset,"NewRun",m.tx("ui.death.free.new.game"),UDim2.new(1,0,0,49),UDim2.fromOffset(0,0),FieldPrint.steel,FieldPrint.white,m.reset)
		begin.LayoutOrder=2
	end
	return table.freeze({draw=draw})
end)()
local recipeScroll = { x=0, y=0, detail=0 }
local jobReceipts: {[string]: {id: string, seconds: number}} = {}
local selectedRecipe: string? = nil
local recipeCategory, recipeSheet = 1, 1
local categories = {"ui.common.all", "ui.common.weapons.ammo", "ui.common.tools", "ui.common.equipment", "ui.common.consumables", "ui.common.construction", "ui.common.robots", "ui.common.components"}
local function recipePage(data: View, redraw: () -> (), inset: number)
	local entries: {RecipeInfo} = {}
	local known: {[string]: boolean} = {}
	local actions: {[string]: () -> ()} = {}
	local instant: {[string]: boolean} = {}
	local placements: {[string]: boolean} = {}
	for _, entry in data.recipeBook or {} do
		table.insert(entries, entry)
		known[entry.id] = true
	end
	local function add(id: string, name: string, execute: () -> ())
		if not known[id] then
			local definition = ItemNames[name]
			table.insert(entries, {id = id, outputId = if definition then definition.id else name})
			known[id] = true
		end
		actions[id] = execute
	end
	for _, recipe in data.freeCraft or {} do
		instant[recipe.id] = true
		add(recipe.id, recipe.name, function() requests.send("Craft.Instant", {recipeId = recipe.id}) end)
	end
	local station = data.station
	if station and not station.jobId then
		for _, recipe in station.recipes or {{id=station.recipeId, name=station.recipeName}} do
			add(recipe.id, recipe.name, function()
				requests.send("Craft.Start", {stationId=station.id, recipeId=recipe.id}, function(reply)
					if not reply or not reply.ok or not reply.result or not reply.result.jobId then return end
					for _,entry in entries do
						if entry.id==recipe.id and entry.durationSeconds then
							jobReceipts[station.id]={id=reply.result.jobId,seconds=entry.durationSeconds}
							break
						end
					end
				end)
			end)
		end
	end
	for _, build in data.builds or (if data.build then {data.build} else {}) do
		if build.recipeId == "" then continue end
		placements[build.recipeId]=true
		add(build.recipeId, build.name, function()
			clearPreview()
			placement, rotation = build, 0
			setPage(nil)
		end)
	end
	local categoryByPrefix: {[string]: number} = { MELEE=2, RANGED=2, AMMO=2, TOOL=3, ARMOR=4, SHOE=4, BAG=4, MED=5, FOOD=5, FAC=6, BOT=7 }
	local visible: {RecipeInfo} = {}
	for _, entry in entries do
		local prefix = entry.outputId:match("^([A-Z]+)") or ""
		if recipeCategory == 1 or (categoryByPrefix[prefix] or 8) == recipeCategory then table.insert(visible, entry) end
	end
	local compact = list.AbsoluteSize.Y<380 or list.AbsoluteSize.X<630
	local gridWidth = list.AbsoluteSize.X*(if compact then .40 else .44) - (if compact then 62 else 72)
	local columns = math.clamp(math.floor(gridWidth/52),1,if compact then 3 else 4)
	local perSheet = columns * (if compact then 2 else 3)
	local pages = math.max(1, math.ceil(#visible/perSheet))
	recipeSheet = math.clamp(recipeSheet,1,pages)
	local choices: {RecipeInfo} = {}
	local current: RecipeInfo? = nil
	for index=(recipeSheet-1)*perSheet+1,math.min(recipeSheet*perSheet,#visible) do
		local entry=visible[index]
		table.insert(choices,entry)
		if selectedRecipe==entry.id then current=entry end
	end
	current=current or choices[1]
	local reason: string? = nil
	if current and current.canStart==false then
		reason=tx(if current.reason and Localization.has("error."..current.reason) then "error."..current.reason else "error.INVALID_STATE")
	elseif current and instant[current.id] then
		for _,cost in current.ingredients or {} do
			if cost.bag<cost.required then reason=tx("error.INSUFFICIENT_ITEMS") break end
		end
	end
	local job = nil
	local progress = data.jobProgress
	if station and station.jobId and progress and progress.stationId==station.id and progress.jobId==station.jobId then
		local id=progress.jobId
		local receipt=jobReceipts[station.id]
		local claimed=lastClaim
		local claimText: string?=nil
		local partial=false
		if claimed and claimed.nonce==data.sessionNonce and claimed.runId==data.runId and claimed.stationId==station.id and claimed.jobId==id then
			if claimed.full then
				claimText=tx("ui.craft.bag.full.output.retained")
			elseif claimed.remaining and claimed.remaining>0 and claimed.accepted~=nil then
				partial=true
				claimText=tx("ui.crafting.claimResult",{accepted=claimed.accepted,remaining=claimed.remaining})
			end
		end
		job={
			receipt=claimText,partial=partial,
			status=progress.status,remainingSeconds=progress.remainingSeconds,
			totalSeconds=if receipt and receipt.id==id then receipt.seconds else nil,
			claim=if station.ready==true then function() requests.send("Craft.Claim",{stationId=station.id,jobId=id}) end else nil,
		}
	end
	Fabrication.draw(list,{
		categories=categories, category=recipeCategory, choices=choices, current=current, page=recipeSheet, pages=pages, columns=columns,
		selectCategory=function(index) recipeCategory,recipeSheet,selectedRecipe=index,1,nil recipeScroll.y,recipeScroll.detail=0,0 redraw() end,
		selectRecipe=function(id) selectedRecipe=id recipeScroll.detail=0 redraw() end,
		turn=function(step) recipeSheet+=step selectedRecipe=nil recipeScroll.y,recipeScroll.detail=0,0 redraw() end,
		act=if current then actions[current.id] else nil, verb=if current and placements[current.id] then "ui.common.preview" else "ui.craft.start",reason=reason,instant=current~=nil and instant[current.id]==true,job=job,
		inset=inset,scroll=recipeScroll,art=artIn,tx=tx,content=function(id) return publicContentName(id,nil) end,num=formatNumber,
		time=function(seconds) return tx("ui.craft.value.s",{value=seconds}) end,
	})
end
local workshopFilter = "Craft"
local panelPointers: {[InputObject]: boolean} = {}
local deferredPage: Sheet? = nil

local function renderPanel()
	deferredPage = nil
	updateMapPosition = nil
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	if page == "Menu" then
		stack.Parent = nil
		menuGrid.CellSize = if list.AbsoluteSize.X >= 840 then UDim2.new(1/3,-7,0,68) elseif list.AbsoluteSize.X >= 380 then UDim2.new(.5,-7,0,60) else UDim2.new(1,-8,0,54)
		menuGrid.Parent = list
	else
		menuGrid.Parent = nil
		stack.Parent = list
	end
	-- Keep the native movement controls available in the world and behind open sheets.
	local touchGui = playerGui:FindFirstChild("TouchGui")
	gui.DisplayOrder = if page and touchGui and touchGui:IsA("ScreenGui") then touchGui.DisplayOrder + 1 else 0
	panel.Visible = page ~= nil
	recoveryShade.Visible = page=="Death"
	status.Visible,clock.Visible,bar.Visible=page==nil,page==nil,page==nil
	if page then
		action.Visible,interact.Visible,reload.Visible=false,false,false
	end
	panel.AnchorPoint=if page=="Death" then Vector2.new(.5,1) else Vector2.new(.5,.5)
	panel.Position=if page=="Death" then UDim2.new(.5,0,1,-8) else UDim2.fromScale(.5,.5)
	if page~="Death" then bounds.MaxSize=Vector2.new(880,640) end
    local case = panel:FindFirstChild("FieldCase")
    if case and case:IsA("ImageLabel") then
        case.Visible = page == "Bag" or page == "Recipes" or (page == "Facilities" and workshopFilter == "Craft")
        panel.BackgroundTransparency = if case.Visible then .3 else 0
    end
	close.Visible = page ~= "Death"
	back.Visible = page ~= "Death" and page ~= "Menu"
	toolbar.Visible = page == nil
	if not page then
		showHud()
		return
	end
	local data = projection
	local sheetName = ({
		Bag = tx("ui.common.inventory"),
		Loot = tx("ui.common.loot.salvage"),
		Facilities = tx("ui.common.workshop"),
		Death = tx("ui.death.run.recovery"), Menu = tx("ui.common.menu"), Map = tx("ui.common.district.map"), Records = tx("ui.common.run.records"),
		Milestones = tx("ui.common.milestones"), Shop = tx("ui.common.store.wardrobe"), Settings = tx("ui.settings.title"), Collect = tx("ui.common.collection.route"), Destination = tx("ui.settings.storagePicker"), Recipes = tx("ui.common.recipe.book"),
	})[page]
	title.Text = if preview then tx("ui.common.target.sim", {target=sheetName}) else sheetName
	if page == "Death" then
		local current = ClientState.read()
		local death = if current then current.fullSnapshot.death else nil
		local mock = if preview and data then data.death else nil
		local phase = world:GetAttribute("Phase")
		if not current or (not death and not mock) or (not mock and (phase ~= "DEAD_PENDING" or current.fullSnapshot.runStatus ~= "DEAD_PENDING")) then
			row(tx("ui.death.saving.death.state"), nil, nil)
			if current and current.fullSnapshot.runStatus == "DEAD_PENDING" and not death then snapshotNeeded = true end
			return
		end
		local deathId = if death then death.id else assert(mock).id
		local revision = if death then death.revision else 0
		local identity = current.sessionNonce .. "/" .. current.runId .. "/" .. deathId .. "/" .. tostring(revision)
		if mock then identity ..= "/" .. tostring(mock.rightId) end
		if recovery.identity ~= identity then
			recovery.identity, recovery.pending, recovery.failed, recovery.asked = identity, false, false, false
			confirmReset = false
		end
		local function sameDeath(): boolean
			local live = ClientState.read()
			if not live or recovery.identity ~= identity or live.runId ~= current.runId or live.sessionNonce ~= current.sessionNonce then return false end
			if mock then return projection ~= nil and projection.death ~= nil and projection.death.id == deathId end
			local snapshot = live.fullSnapshot
			return world:GetAttribute("Phase") == "DEAD_PENDING" and snapshot.runStatus == "DEAD_PENDING" and snapshot.death ~= nil
				and snapshot.death.id == deathId and snapshot.death.revision == revision
		end
		local function rightsState(): string
			if not sameDeath() then return "PENDING" end
			if mock then return "CONFIRMED" end
			return RecoveryRights.classify(projection, current.runId, current.sessionNonce, revision, world:GetAttribute("Phase"))
		end
		local function send(name: string, payload: ClientCommands.Payload)
			if recovery.pending or not sameDeath() or (name ~= "Run.NewGame" and rightsState() ~= "CONFIRMED") then return end
			recovery.pending, recovery.failed = true, false
			local sent = requests.send(name, payload, function(reply)
				if recovery.identity ~= identity then return end
				recovery.failed = not reply or not reply.ok
				recovery.pending = not recovery.failed
				snapshotNeeded = true
				if page == "Death" then renderPanel() end
			end)
			if not sent then recovery.pending, recovery.failed = false, true end
			renderPanel()
		end
		local rightId = if death and death.rights[1] then death.rights[1].id elseif mock then mock.rightId else nil
		local status = rightsState()
		local rightText, note, reviveText = "", nil :: string?, nil :: string?
		local revive: (() -> ())? = nil
		if status ~= "CONFIRMED" then
			rightText = tx(if status == "UNAVAILABLE" then "ui.death.rights.unavailable.ownership.unknown" else "ui.journal.checking")
			if not recovery.asked then recovery.asked, snapshotNeeded = true, true end
		elseif rightId then
			rightText = tx("ui.common.revive.rights") .. "   ×" .. formatNumber(if death then #death.rights else 1)
			reviveText = tx("ui.death.use.existing.right")
			revive = function() send("Payment.UseRevive",{deathId=deathId,reviveRightId=rightId}) end
		else
			rightText = tx("ui.death.no.eligible.revive.right")
			if mock or (death and death.mockPurchase) then
				note,reviveText=tx("ui.common.local.purchase.simulation"),tx("ui.common.request.simulated.revive")
				revive=function() send("Payment.RequestRevive",{deathId=deathId}) end
			else
				note=tx("ui.death.sales.disabled.purchase.unavailable")
			end
		end
		RecoverySheet.draw(list,{
			day=tx("ui.hud.day.value",{value=current.fullSnapshot.day}),
			survivalTime=tx("ui.common.survival").."  ·  "..tx("ui.craft.value.s",{value=math.floor(current.fullSnapshot.activeTimeMs/1000)}),
			state=status, rights=rightText, note=note, pending=recovery.pending, failed=recovery.failed,
			confirming=confirmReset, revive=revive, reviveText=reviveText, tx=tx,
			reset=function()
				if not sameDeath() then return end
				if confirmReset then send("Run.NewGame",{deathId=deathId,confirmed=true}) return end
				confirmReset=true
				list.CanvasPosition=Vector2.zero
				renderPanel()
			end,
			cancel=function() confirmReset=false renderPanel() end,
		})
		return
	end
	if page == "Menu" then
		menuButton("Map", "ui.common.district.map", nil)
		menuButton("Bag", "ui.common.inventory", "BAG-01")
		menuButton("Facilities", "ui.common.workshop", "FAC-01")
		menuButton("Collect", "ui.common.collection.route", "BOT-01")
		menuButton("Records", "ui.common.records.milestones", nil)
		menuButton("Shop", "ui.common.store.wardrobe", "THEME-01")
		menuButton("Settings", "ui.settings.title", nil)
		return
	elseif page == "Settings" then settingsPage(renderPanel) return
	elseif page == "Map" then mapPage(renderPanel) return
	elseif page == "Records" or page == "Milestones" then journalPage(data, page == "Milestones") return
	elseif page == "Shop" then shopPage(data, renderPanel) return
	elseif page == "Collect" or page == "Destination" then collectionPage(data, renderPanel) return end
	if not data then
		row(tx("ui.common.awaiting.server.details"), nil, nil)
		return
	end

	if page == "Recipes" then
		recipePage(data, renderPanel, 0)
		return
	end
	if page == "Bag" then
		bagPage(data, renderPanel)
		FieldSheets.arrange(list)
	elseif page == "Loot" then
		lootPage(data, renderPanel)
		FieldSheets.arrange(list)
	elseif page == "Facilities" then
		local station, robot = data.station, data.robot
		local filters = {"All", "Craft", "Build", "Power", "Robot"}
		local labels = { All="ui.common.all", Craft="ui.common.craft.repair", Build="ui.common.construction", Power="ui.common.facilities.power", Robot="ui.common.robots" }
		local tabs = box(list, "WorkshopSections", UDim2.new(1,-8,0,47), UDim2.fromOffset(0,0))
		tabs.LayoutOrder, tabs.BackgroundTransparency = #list:GetChildren() - 1, 1
		for i, key in filters do
			local control = button(tabs, key, tx(labels[key]), UDim2.new(.2,-3,1,0), UDim2.fromScale((i-1)*.2,0))
			control.TextSize = 13
			if workshopFilter=="Craft" then
				local symbols={All="BAG-01",Craft="FAC-01",Build="TOOL-07",Power="FAC-17",Robot="BOT-01"}
				if artIn(control,symbols[key],UDim2.fromOffset(34,34),UDim2.fromOffset(4,6)) then
					control.TextTransparency=1
					local text=label(control,"Caption",tx(labels[key]),UDim2.new(1,-41,1,-2),UDim2.fromOffset(39,1))
					text.TextWrapped,text.TextSize=true,13
					text.TextColor3=if key=="Craft" then palette.ink else palette.paper
				end
			end
			if workshopFilter == key then control.BackgroundColor3, control.TextColor3 = palette.green, palette.ink end
			control.Activated:Connect(function() workshopFilter = key list.CanvasPosition = Vector2.zero renderPanel() end)
		end
		local all = workshopFilter == "All"
		local craft, buildTab, power, robotTab = all or workshopFilter == "Craft", all or workshopFilter == "Build", all or workshopFilter == "Power", all or workshopFilter == "Robot"
		if craft then recipePage(data, renderPanel, 53) end
		if buildTab then heading("ui.common.construction") end
		for _, build in if buildTab then data.builds or (if data.build then { data.build } else {}) else {} do
			row(tx("ui.common.preview.target",{target=if build.contentId then contentName(build.contentId) else tr(build.name)}), "Preview", function()
				clearPreview()
				placement, rotation = build, 0
				setPage(nil)
				message(tx("ui.common.select.ground.rotate.then.place"))
			end)
		end
		if craft and not station then row(tx("ui.common.no.station.in.range"), nil, nil) end
		if craft and station then
			selectContext(data)
			row(if station.definitionId then contentName(station.definitionId) else tr(station.name), nil, nil)
			if preview then
				row(tx("ui.common.toggle.light"), "Light", function()
					requests.send("Facility.SetLight", { facilityId = station.id, enabled = not station.light })
				end)
			end
			local jobId = station.jobId
			if jobId then
				local progress = data.jobProgress
				if progress and (progress.stationId ~= station.id or progress.jobId ~= jobId) then progress = nil end
				if (station.ready == true and not progress) or (preview and station.ready == nil) then
					row(tx("ui.common.claim.output"), "Claim", function()
						requests.send("Craft.Claim",{stationId=station.id,jobId=jobId})
					end)
				elseif station.ready == false then
					if workSelection.cancelJob == jobId then
						if progress and progress.cancelReturn then
							local refunds = {}
							for _, refund in progress.cancelReturn do
								local destination = if refund.destination == "bag" then tx("ui.common.bag") else tx("ui.common.awaiting.server.details")
								table.insert(refunds,{caption=contentName(refund.contentId),value=formatNumber(refund.quantity) .. "  →  " .. destination})
							end
							FieldSheets.manifest(list,tx("ui.craft.return.consumed.inputs"),refunds)
							row(tx("ui.craft.returns.to.bag.cancellation.may.fail.if.full"), nil, nil)
						end
						row(tx("ui.craft.confirm.cancel"),"CancelCraft",function()
							workSelection.cancelJob = ""
							requests.send("Craft.Cancel",{stationId=station.id,jobId=jobId})
							renderPanel()
						end)
						row(tx("ui.action.cancel"),"BackToJob",function()
							workSelection.cancelJob = ""
							renderPanel()
						end)
					else
						row(tx("ui.craft.review.cancellation"),"ReviewCancel",function()
							workSelection.cancelJob = jobId
							renderPanel()
						end)
					end
				end
			else
				for _, item in station.repairItems or {} do
					itemCard(item)
					row(tx("ui.common.repair.target",{target=itemTitle(item)}), "Repair", function()
						requests.send("Craft.StartRepair", { stationId = station.id, itemId = item.id })
					end)
				end
			end
		end
		local storage = data.storage
		if power then
			heading("ui.common.facilities.power")
			powerReadings(data)
		end
		if power and storage and #storage.items > 0 then
			heading("ui.common.storage")
			local withdraw = switchKeys("StoredGoods",3)
			for _, item in storage.items do
				withdraw(tx("ui.common.withdraw.target", {target=(if item.contentId then contentName(item.contentId) else tr(item.name)) .. " ×" .. Localization.number(item.quantity,locale)}), "Withdraw", function()
					requests.send("Inventory.Move", { fromContainerId = storage.id, toContainerId = "bag",
						itemId = item.id, quantity = item.quantity })
				end,"claim")
			end
		end
		local facility = data.facility
		if power and not facility then row(tx("ui.common.no.facility.in.range"), nil, nil) end
		if power and facility then
			local details = {tx("ui.facility.health", {hp=facility.hp})}
			if facility.battery ~= nil then table.insert(details, tx("ui.power.value.e", {value=facility.battery})) end
			if facility.powered ~= nil then table.insert(details, tx(if facility.powered then "ui.power.powered" else "ui.power.no.power")) end
			if facility.lightOn == false then table.insert(details, tx("ui.power.switch.off")) end
			if facility.fuel ~= nil then table.insert(details,tx("ui.common.fuel") .. "  " .. formatNumber(facility.fuel)) end
			local fid = facility.definitionId
			instrument(list,fid,if fid then contentName(fid) else tx("ui.common.facilities.power"),details)
			local toggle = switchKeys("FacilitySwitches",3)
			if facility.lightOn ~= nil then
				toggle(if facility.lightOn then tx("ui.common.switch.light.off") else tx("ui.common.switch.light.on"), "Light", function()
					requests.send("Facility.SetLight", { facilityId = facility.id, enabled = not facility.lightOn })
				end,"use")
			end
			for _, id in facility.production or {} do
				toggle(tx("ui.common.output.target", {target=contentName(id)}), "Production", function()
					requests.send("Facility.SetProduction", { facilityId = facility.id, resourceContentId = id })
				end,"assign")
			end
			if facility.fuel ~= nil then
				toggle(tx("ui.common.deposit.1.fuel"), "DepositFuel", function()
					requests.send("Facility.TransferFuel", { facilityId = facility.id, direction = "DEPOSIT", quantity = 1 })
				end,"drop")
			end
		end
		if robotTab and not robot then
			heading("ui.common.robots")
			inactiveTerminal("ui.common.no.robot.in.range","explore")
			row(tx("ui.common.collection.route") .. "   ›", "Collect", function() setPage("Collect") end)
		end
		if robotTab and robot then
			local robotName = robot.customName or (if robot.definitionId then contentName(robot.definitionId) else robot.name)
			local modeLabel = if robot.mode == "HARVEST" and robot.targetId and robot.targetId:match("^FAC%-") then "COLLECT" else robot.mode
			local readings = {
				tx("status." .. robot.status) .. "    /    " .. tx("status." .. modeLabel),
				tx("ui.common.hp") .. "  " .. formatNumber(robot.hp) .. "    ·    " .. tx("ui.robot.energy") .. "  " .. tx("ui.power.value.e",{value=robot.energy}),
			}
			local reason = robot.storageWaitReason
			if robot.status == "WAIT_STORAGE" and reason and WorkshopTelemetry.waitKey[reason] then
				table.insert(readings,tx(WorkshopTelemetry.waitKey[reason]))
			end
			local stage = robot.chargeStage
			if stage and WorkshopTelemetry.stageKey[stage] then
				local draw = ViewChanges.chargeReading(data)
				table.insert(readings,tx(WorkshopTelemetry.stageKey[stage]) .. (if robot.chargeStationId then "   ·   " .. displaySerial(robot.chargeStationId) else ""))
				table.insert(readings,tx("ui.power.actual.draw") .. "  " .. (if draw ~= nil then tx("ui.power.value.e",{value=draw}) else tx("ui.power.notMetered")))
			end
			instrument(list,robot.definitionId,robotName,readings,not all)
			local operate = switchKeys("RobotOperationSwitches",4)
			local running = robot.enabled == true
			operate(if running then tx("ui.common.stop.robot") else tx("ui.common.start.robot"), "RobotToggle", function()
				requests.send(if running then "Robot.Stop" else "Robot.Start", { robotId = robot.id })
			end,if running then "stop" else "run",true)
			if not preview then
				local receipt = recallReceipt
				if receipt and receipt.robotId == robot.id and receipt.nonce == data.sessionNonce and receipt.runId == data.runId then
					operate(tx("ui.robot.cancel.recall"), "CancelRecall", function()
						requests.send("Robot.CancelRecall", {actionToken=receipt.token}, function(reply)
							if reply and (reply.ok or reply.code == "INVALID_TARGET") and recallReceipt == receipt then
								recallReceipt = nil
								if page == "Facilities" then renderPanel() end
							end
						end)
					end,"cancel")
				else
					operate(tx("ui.robot.recall"), "RobotRecall", function()
						requests.send("Robot.BeginRecall", {robotId=robot.id}, function(reply)
							local token = if reply and reply.ok and reply.result then reply.result.actionToken else nil
							if token then
								recallReceipt = {robotId=robot.id, token=token, nonce=data.sessionNonce, runId=data.runId}
								if page == "Facilities" then renderPanel() end
							end
						end)
					end,"recall")
				end
				operate(tx("ui.common.request.charge"), "RobotCharge", function()
					requests.send("Robot.RequestCharge", { robotId = robot.id })
				end,"plug")
				operate(tx("ui.common.take.cargo"), "RobotCargo", function()
					requests.send("Robot.TakeCargo", { robotId = robot.id })
				end,"claim")
			end
			local route = FieldSwitchboard.rack(list,"WorkRoute",166,3)
			local function point(key: string, definitionId: string?, value: string)
				route(instrument(list,definitionId,tx(key),{value}))
			end
			if robot.targetId then
				if robot.targetId == "A" or robot.targetId == "B" then
					point("ui.common.work.target",nil,tx("ui.robot.barrier",{region=robot.targetId}))
				else
					point("ui.common.work.target",robot.targetId,publicContentName(robot.targetId,nil))
				end
			end
			if robot.resourceId then point("ui.common.work.resource",robot.resourceId,contentName(robot.resourceId)) end
			if robot.storageId then
				local name, definitionId = tx("ui.common.awaiting.server.details"), nil :: string?
				if data.collectOptions then
					for _, destination in data.collectOptions.storages do
						if destination.id == robot.storageId then name,definitionId=storageLabel(destination),destination.definitionId break end
					end
				end
				point("ui.robot.storage",definitionId,name)
			end
			if robot.cargo then
				local manifest = {}
				for _, carriedItem in robot.cargo do
					table.insert(manifest, (if carriedItem.contentId then contentName(carriedItem.contentId) else tr(carriedItem.name)) .. " ×" .. Localization.number(carriedItem.quantity,locale))
				end
				local cargo = FieldSwitchboard.readout(list,"CargoManifest",palette.ink,12)
				FieldSwitchboard.line(cargo,tx("ui.common.cargo") .. "    " .. (if #manifest>0 then table.concat(manifest,"   ·   ") else "—"),14,palette.paper)
			end
			local configure = switchKeys("WorkOrders",3)
			configure(tx("ui.common.collection.route"),"Collect",function() setPage("Collect") end,"assign")
			if (robot.definitionId == "BOT-01" or robot.definitionId == "BOT-02" or robot.definitionId == "BOT-05") and storage then
				for _, id in {"MAT-01", "MAT-02", "MAT-03", "MAT-04"} do
					configure(tx("ui.common.harvest.deliver.target", {target=contentName(id)}), "RobotConfigure", function()
						requests.send("Robot.Configure", { robotId = robot.id, mode = "HARVEST",
							resourceId = id, storageId = storage.id })
					end,id)
				end
			end
			if robot.definitionId == "BOT-02" or robot.definitionId == "BOT-05" then
				for _, region in {"A","B"} do
					configure(tx("ui.common.breach.district.region", {region=region}),"RobotConfigure",function()
						requests.send("Robot.Configure",{robotId=robot.id,mode="EXPLORE",targetId=region})
					end)
				end
			elseif robot.definitionId == "BOT-03" or robot.definitionId == "BOT-04" or robot.definitionId == "BOT-06" then
				local mode = if robot.mode == "FOLLOW" then "DEFEND" else "FOLLOW"
				configure(if mode == "FOLLOW" then tx("status.FOLLOW") else tx("status.DEFEND"), "RobotConfigure", function()
					requests.send("Robot.Configure", { robotId = robot.id, mode = mode })
				end)
			elseif preview then
				configure(tx("ui.common.change.task"), "RobotConfigure", function()
					requests.send("Robot.Configure", { robotId = robot.id, mode = "HARVEST_CARRY" })
				end)
			end
		end

	end
end

do
	local function recoveryWidthClass(): number
		local width=list.AbsoluteSize.X
		return if width<405 then 1 elseif width<530 then 2 else 3
	end
	local previous=recoveryWidthClass()
	list:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local current=recoveryWidthClass()
		if current==previous then return end
		previous=current
		if page=="Death" then
			if next(panelPointers) then deferredPage=page else task.defer(function() if page=="Death" then renderPanel() end end) end
		end
	end)
end

stack:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
	if page=="Death" and stack.AbsoluteContentSize.Y>0 then
		bounds.MaxSize=Vector2.new(818,math.clamp(math.ceil(stack.AbsoluteContentSize.Y)+72,182,600))
	end
end)
setPage = function(nextPage)
	if nextPage == "Bag" or page == "Bag" then workSelection.inspecting = false end
	workSelection.cancelJob = ""
	stopHold()
	page, confirmReset = nextPage, false
	list.CanvasPosition = Vector2.zero
	renderPanel()
end
openMenu.Activated:Connect(function()
	if page ~= "Death" then setPage("Menu") end
end)
back.Activated:Connect(function()
	if page == "Milestones" then setPage("Records")
	elseif page == "Destination" then setPage("Collect")
	elseif page == "Collect" or page == "Recipes" then setPage("Facilities")
	elseif page ~= "Death" then setPage("Menu") end
end)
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

local placementCard = label(gui, "BuildReadout", "", UDim2.new(.33,0,0,58), UDim2.new(.5,0,0,80))
placementCard.AnchorPoint, placementCard.Visible = Vector2.new(.5,0), false
placementCard.TextWrapped, placementCard.BackgroundTransparency = true, .08
placementCard.BackgroundColor3 = palette.ink
local rotate = button(gui, "Rotate", tx("ui.common.rotate"), UDim2.fromOffset(86, 46), UDim2.new(1, -14, 1, -171))
local cancel = button(gui, "CancelBuild", tx("ui.common.cancel"), UDim2.fromOffset(86, 46), UDim2.new(1, -14, 1, -222))
rotate.AnchorPoint, cancel.AnchorPoint = Vector2.new(1, 1), Vector2.new(1, 1)
rotate.Visible, cancel.Visible = false, false
local function rotatePreview()
	rotation = (rotation + 90) % 360
end
rotate.Activated:Connect(rotatePreview)
cancel.Activated:Connect(clearPreview)
local function refreshLanguage()
	locale = resolvedLocale()
	openBag.Text, openFacilities.Text, openMenu.Text = tx("ui.common.bag"), tx("ui.common.workshop.2"), tx("ui.common.menu")
	back.Text, close.Text, action.Text = tx("ui.common.back"), tx("ui.common.close"), tx("ui.common.attack")
	rotate.Text, cancel.Text = tx("ui.common.rotate"), tx("ui.common.cancel")
	local badge = gui:FindFirstChild("FixtureIndicator")
	if badge and badge:IsA("TextLabel") then badge.Text = tx("ui.common.simulated.controls") end
	showHud()
	renderPanel()
end
playerGui:GetAttributeChangedSignal("Content05Language"):Connect(refreshLanguage)
LocalizationService:GetPropertyChangedSignal("RobloxLocaleId"):Connect(function()
	if playerGui:GetAttribute("Content05Language") == "auto" then refreshLanguage() end
end)

type Interaction = { kind: "LOOT" | "HARVEST" | "EXPLORE" | "DROP" | "REPAIR", id: string }
type Anchor = Model | BasePart
local indexedMap: Model? = nil
local indexedEntities: Instance? = nil
local movingAnchors: {[BasePart]: RBXScriptConnection} = {}
local mapListeners: {RBXScriptConnection} = {}
local bins: {[string]: {[Anchor]: boolean}} = {}
local binOf: {[Anchor]: string} = {}
local function binKey(x: number, z: number): string
	return tostring(x) .. ":" .. tostring(z)
end
local function indexMap(map: Model?, entities: Instance?)
	for _, connection in mapListeners do connection:Disconnect() end
	table.clear(mapListeners)
	for _, connection in movingAnchors do connection:Disconnect() end
	table.clear(movingAnchors)
	table.clear(bins)
	table.clear(binOf)
	indexedMap, indexedEntities = map, entities
	if not map then return end
	local function forget(part: Anchor)
		local key = binOf[part]
		if key then
			bins[key][part] = nil
			if not next(bins[key]) then bins[key] = nil end
			binOf[part] = nil
		end
	end
	local function record(part: Anchor)
		local at = part:GetPivot().Position
		local cell = binKey(math.floor(at.X / 32), math.floor(at.Z / 32))
		if binOf[part] == cell then return end
		forget(part)
		local bucket = bins[cell] or {}
		bins[cell], bucket[part], binOf[part] = bucket, true, cell
	end
	local function add(part: Instance)
		if not (part:IsA("BasePart") or part:IsA("Model")) then return end
		if part:GetAttribute("LootSiteId") or part:GetAttribute("NodeId") or part:GetAttribute("BarrierId")
			or (part.Parent and part.Parent.Name == "Gates" and (part.Name == "A" or part.Name == "B")) then record(part) end
	end
	for _, part in map:GetDescendants() do add(part) end
	table.insert(mapListeners, map.DescendantAdded:Connect(add))
	table.insert(mapListeners, map.DescendantRemoving:Connect(function(part)
		if part:IsA("BasePart") or part:IsA("Model") then forget(part) end
	end))
	if entities then
		-- WorldView parents each proxy using its stable kind before installing the facility/drop ID.
		local function addEntity(part: Instance)
			if not part:IsA("BasePart") or not (part.Name == "Drop" or part.Name:match("^BOT%-%d+$") or part.Name:match("^FAC%-%d+$") or part:GetAttribute("DropId") or part:GetAttribute("FacilityId")) then return end
			record(part)
			movingAnchors[part] = part:GetPropertyChangedSignal("Position"):Connect(function() record(part) end)
		end
		for _, part in entities:GetChildren() do addEntity(part) end
		table.insert(mapListeners, entities.ChildAdded:Connect(addEntity))
		table.insert(mapListeners, entities.ChildRemoved:Connect(function(part)
			if not part:IsA("BasePart") then return end
			forget(part)
			if movingAnchors[part] then movingAnchors[part]:Disconnect() movingAnchors[part] = nil end
		end))
	end
end

local function nearby(root: BasePart): Interaction?
	local map = selectedMap()
	local entities = world:FindFirstChild("Entities")
	if map ~= indexedMap or entities ~= indexedEntities then indexMap(map, entities) end
	if not map then return nil end
	local best: Interaction? = nil
	local distance = 8
	local origin = root.Position
	local function consider(part: Anchor)
		local loot = part:GetAttribute("LootSiteId")
		local node = part:GetAttribute("NodeId")
		local barrier = part:GetAttribute("BarrierId") or (if part.Parent and part.Parent.Name == "Gates" then part.Name else nil)
		local region = part:GetAttribute("RegionId") or "A"
		if barrier and (world:GetAttribute("Region" .. region) == "OPEN" or map:GetAttribute("Region" .. region .. "Open") == true) then return end
		local drop, facility = part:GetAttribute("DropId"), part:GetAttribute("FacilityId")
		local robotId = if part.Name:match("^BOT%-") then part:GetAttribute("EntityId") else nil
		local id = loot or node or barrier or drop or facility or robotId
		if type(id) ~= "string" then return end
		local offset = part:GetPivot().Position - origin
		local planar = Vector2.new(offset.X, offset.Z).Magnitude
		if planar >= math.min(distance, if facility or barrier then 4.5 else 8) or (not barrier and math.abs(offset.Y) >= 5) then return end
		distance = planar
		local nodeLoot = node and projection and projection.loot and projection.loot.siteId == node
		best = { kind = if loot then "LOOT" elseif nodeLoot or drop then "DROP" elseif node then "HARVEST"
			elseif facility or robotId then "REPAIR" else "EXPLORE", id = id }
	end
	local cx, cz = math.floor(origin.X / 32), math.floor(origin.Z / 32)
	for x = cx-1, cx+1 do
		for z = cz-1, cz+1 do
			local near = bins[binKey(x,z)]
			if near then for part in near do consider(part) end end
		end
	end
	return best
end

local function canAct(): boolean
	return page == nil and activeSnapshot()
end
local function pickGround(position: Vector2)
	if not placement or page or placementPending then return end
	local camera, root = Workspace.CurrentCamera, rootPart()
	if not camera or not root then return end
	local ray = camera:ViewportPointToRay(position.X, position.Y)
	if ray.Direction.Y >= -.001 then return end
	local t = (root.Position.Y - 3 - ray.Origin.Y) / ray.Direction.Y
	if t > 0 then placementPoint = ray.Origin + ray.Direction * t end
end

Input.TouchTapInWorld:Connect(function(position, processed)
	if not processed then pickGround(position) end
end)
Input.InputChanged:Connect(function(input, processed)
	if not processed and input.UserInputType == Enum.UserInputType.MouseMovement and placement then
		local xy = Input:GetMouseLocation()
		if #playerGui:GetGuiObjectsAtPosition(xy.X, xy.Y) == 0 then pickGround(xy) end
	end
end)

local function buildVisual(build: Projection.Build)
	local catalogRoot = script.Parent:FindFirstChild("art")
	local catalog = if catalogRoot then catalogRoot:FindFirstChild("Catalog") else nil
	local legacy = if not build.contentId then ItemNames[build.name] else nil
	local definitionId = build.contentId or (if legacy then legacy.id else nil)
	local original = if catalog and definitionId then catalog:FindFirstChild(definitionId) else nil
	if not original or not original:IsA("Model") then return end
	local model = original:Clone()
	model.Name = "ClientBuildModel"
	local _, size = model:GetBoundingBox()
	model:ScaleTo(math.min(build.width / math.max(.01,size.X), build.depth / math.max(.01,size.Z)))
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery = true, false, false, false
			part.CastShadow, part.Transparency, part.Material = false, .65, Enum.Material.SmoothPlastic
			table.insert(ghostParts, part)
		end
	end
	local cf, extent = model:GetBoundingBox()
	model.WorldPivot = CFrame.new(cf.Position - Vector3.yAxis * extent.Y * .5)
	model.Parent, buildModel = Workspace, model
end
local function candidateBlocked(at: Vector3, size: Vector3, root: BasePart): boolean
	if Vector2.new(at.X-root.Position.X, at.Z-root.Position.Z).Magnitude > 16 then return true end
	local map = selectedMap()
	if not map then return true end
	local include: {Instance} = {map}
	local entities = world:FindFirstChild("Entities")
	if entities then table.insert(include, entities) end
	local params = OverlapParams.new()
	params.FilterType, params.FilterDescendantsInstances = Enum.RaycastFilterType.Include, include
	params.RespectCanCollide, params.MaxParts = true, 1
	return #Workspace:GetPartBoundsInBox(CFrame.new(at + Vector3.new(0,2.1,0)), size, params) > 0
end
local nextInteraction: Interaction? = nil
local function press(input: InputObject, contextual: boolean)
	if heldInput or not canAct() then
		return
	end
	heldInput = input
	if placement then
		if ghost and not placementBlocked and not placementPending then
			placementPending = true
			local generation = placementGeneration
			local itemId = placement.itemId
			local payload: ClientCommands.Payload = { gridX = gridX, gridZ = gridZ, rotation = rotation }
			if itemId then payload.itemId = itemId else payload.recipeId = placement.recipeId end
			local attempt = string.format("%d,%d,%d",gridX,gridZ,rotation)
			requests.send(if itemId then "Build.PlaceItem" else "Build.PlaceDirect", payload, function(reply)
				if generation ~= placementGeneration then return end
				placementPending = false
				if reply and reply.ok then
					clearPreview()
				elseif reply and reply.code == "BLOCKED" then
					rejectedPlacement = attempt
				end
			end)
		end
		return
	end
	if useItem and (contextual or preview) then
		hold.begin("USE", nil, useItem)
		useItem = nil
		return
	end
	local context = if contextual or preview then nextInteraction else nil
	if context and context.kind == "DROP" then
		setPage("Loot")
		return
	end
	if context and context.kind == "LOOT" then
		requests.send("Loot.Open", { lootSiteId = context.id }, function(reply)
			if reply and reply.ok and page == nil then
				setPage("Loot")
			end
		end)
		return
	end
	if context then
		hold.begin(if context.kind == "HARVEST" then "HARVEST" elseif context.kind == "REPAIR" then "REPAIR" else "EXPLORE", context.id)
	else
		hold.begin("ATTACK")
	end
end
action.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		press(input, preview ~= nil)
	end
end)
interact.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		press(input, true)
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
	if page and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
		panelPointers[input] = true
	end
	if consumed or Input:GetFocusedTextBox() then
		return
	end
	local key = input.KeyCode
	local slot = keys[key]
	if slot and not page then
		selectSlot(slot)
	elseif key == Enum.KeyCode.M and page ~= "Death" then
		setPage(if page == "Menu" then nil else "Menu")
	elseif (key == Enum.KeyCode.I or key == Enum.KeyCode.Tab) and page ~= "Death" then
		setPage(if page == "Bag" then nil else "Bag")
	elseif key == Enum.KeyCode.F and page ~= "Death" then
		setPage(if page == "Facilities" then nil else "Facilities")
	elseif placement and input.UserInputType == Enum.UserInputType.MouseButton2 then
		clearPreview()
	elseif key == Enum.KeyCode.Escape and page == "Death" and confirmReset then
		confirmReset = false
		renderPanel()
	elseif key == Enum.KeyCode.Escape and page ~= "Death" then
		setPage(nil)
		clearPreview()
	elseif key == Enum.KeyCode.R and not page then
		if placement then
			rotatePreview()
		else
			reloadWeapon()
		end
	elseif key == Enum.KeyCode.E then
		press(input, true)
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		press(input, false)
	end
end)
local function finishPanelGesture()
	if deferredPage and deferredPage == page and next(panelPointers) == nil then
		task.defer(function()
			if deferredPage and deferredPage == page and next(panelPointers) == nil then renderPanel() end
		end)
	end
end
-- Some sheet layouts choose their column structure at creation time. Reflow the
-- open sheet once the safe area settles, after an in-progress press completes.
do
	local pending: thread? = nil
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if pending then task.cancel(pending) pending = nil end
		local current = page
		if current ~= "Bag" and current ~= "Death" and current ~= "Recipes" and current ~= "Facilities" then return end
		pending = task.delay(.12, function()
			pending = nil
			if current ~= page then return end
			if next(panelPointers) then deferredPage = current else renderPanel() end
		end)
	end)
end
Input.InputEnded:Connect(function(input)
	panelPointers[input] = nil
	finishPanelGesture()
	if input == heldInput then
		stopHold()
	end
end)
Input.WindowFocusReleased:Connect(function()
	stopHold()
	table.clear(panelPointers)
	finishPanelGesture()
end)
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
local function applyView(payload: View)
	local prior = projection
	local visible, source = ViewChanges.confirmPower(payload, prior, ClientState.read(), ClientState.activeTimeMs())
	meterSource = source
	projection = visible :: View
	GeneratorIndicator.update(visible.power)
	if page and ViewChanges.changed(page, workshopFilter, prior, visible) then
		if next(panelPointers) then deferredPage = page else renderPanel() end
	end
end

sync.OnClientEvent:Connect(function(packet: Protocol.SyncMessage)
	local previous = ClientState.read()
	local previousClock = ClientState.activeTimeMs()
	local changed, gap = ClientState.receiveWithGap(packet)
	-- The snapshot responder can resend the same authoritative state after a pause.
	if not changed and snapshotNeeded and not worldUnavailable() and ClientState.confirms(packet)
		and previous and previous.stateRevision >= (missingRevision or 0) then
		snapshotNeeded, missingRevision = false, nil
		unavailableSnapshot = nil
		showHud()
		if page then renderPanel() end
	end
	if gap and packet.kind == "DELTA" then
		snapshotNeeded = true
		missingRevision = math.max(missingRevision or 0, packet.toRevision)
		projection, meterSource, useItem = nil, nil, nil
		GeneratorIndicator.update(nil)
		stopHold()
		clearPreview()
		showHud()
		if page then renderPanel() end
	end
	if changed then
		local current = assert(ClientState.read())
		local ownerChanged = not previous or current.sessionNonce ~= previous.sessionNonce or current.runId ~= previous.runId
		if packet.kind ~= "DELTA" and (ownerChanged or current.stateRevision >= (missingRevision or 0)) then
			snapshotNeeded, missingRevision = false, nil
		end
		if ownerChanged then
			projection, meterSource = nil, nil
			GeneratorIndicator.update(nil)
			latestViewRevision = 0
			noticeIndex += 1
			notice.Text, notice.BackgroundTransparency = "", 1
			collectRobot = nil
			table.clear(collectSelection)
			table.clear(jobReceipts)
			lastClaim=nil
			recipeCategory,recipeSheet,selectedRecipe=1,1,nil
			recipeScroll.x,recipeScroll.y,recipeScroll.detail=0,0,0
			useItem = nil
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
	if meterSource and not authorityUnavailable() and ClientState.activeTimeMs() ~= previousClock then
		applyView(meterSource)
	end
end)
local function receiveCommand(reply: Protocol.CommandResult)
	local before=lastClaim
	requests.receive(reply)
	if before~=lastClaim and (page=="Recipes" or (page=="Facilities" and workshopFilter=="Craft")) then
		if next(panelPointers) then deferredPage=page else renderPanel() end
	end
end
result.OnClientEvent:Connect(receiveCommand)
if gameplayView then
	gameplayView.OnClientEvent:Connect(function(payload: View)
		if not Projection.accepts(ClientState.read(), projection, payload) or payload.viewRevision <= latestViewRevision then return end
		latestViewRevision = payload.viewRevision
		if authorityUnavailable() then return end
		local prior = projection
		applyView(payload)
		if placement and rejectedPlacement and prior and not Value.equal((prior.items :: unknown) :: Value.Data, (payload.items :: unknown) :: Value.Data) then rejectedPlacement = nil end
		showHud()
	end)
end
if preview then
	preview.OnClientEvent:Connect(function(kind, payload)
		if kind == "result" then
			receiveCommand(payload)
		elseif kind == "view" and Projection.accepts(ClientState.read(), projection, payload) then
			if authorityUnavailable() then return end
			applyView(payload)
			updatePanelAuthority()
			showHud()
			renderPanel()
		end
	end)
end
for _, attribute in { "RegionA", "RegionB", "RegionC", "RegionD" } do
	world:GetAttributeChangedSignal(attribute):Connect(function() if page == "Map" then renderPanel() end end)
end
Workspace:GetAttributeChangedSignal("ActiveMapName"):Connect(function()
	if page == "Map" then renderPanel() end
end)
for _, attribute in { "Day", "Period", "Phase", "ActiveSeconds" } do
	world:GetAttributeChangedSignal(attribute):Connect(function()
		if attribute == "Phase" then
			if authorityUnavailable() then
				projection, meterSource = nil, nil
				GeneratorIndicator.update(nil)
				stopHold()
				clearPreview()
				useItem = nil
				confirmReset = false
			elseif projection == nil then
				snapshotNeeded = true
			end
			if page then renderPanel() end
		end
		showHud()
		if attribute == "Day" and page == "Records" then renderPanel() end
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
	if updateMapPosition then updateMapPosition() end
	local root = rootPart()
	nextInteraction = if root and canAct() then nearby(root) else nil
	local build = placement
	placementCard.Visible = build ~= nil and root ~= nil and page == nil
	rotate.Visible, cancel.Visible = build ~= nil and page == nil, build ~= nil and page == nil
	local contextual = if build
		then tx("ui.common.place")
		elseif useItem then tx("ui.common.hold.to.use")
		elseif not nextInteraction then tx("ui.common.attack")
		elseif nextInteraction.kind == "LOOT" then tx("ui.common.open.loot")
		elseif nextInteraction.kind == "DROP" then tx("ui.common.take")
		elseif nextInteraction.kind == "HARVEST" then tx("status.HARVEST")
		elseif nextInteraction.kind == "REPAIR" then tx("ui.common.repair")
		else tx("status.EXPLORE")
	local glyph=if build then "assign" elseif useItem then "use" elseif not nextInteraction then "attack"
		elseif nextInteraction.kind=="LOOT" then "bag" elseif nextInteraction.kind=="DROP" then "claim"
		elseif nextInteraction.kind=="HARVEST" then "harvest" elseif nextInteraction.kind=="REPAIR" then "craft" else "explore"
	if preview then
		Instrument.thumbGlyph(action,glyph)
		action.Visible = page == nil
		action.Text = contextual
	else
		action.Visible = page == nil and build == nil
		interact.Visible = page == nil and (build ~= nil or useItem ~= nil or nextInteraction ~= nil)
		if build then
			interact.Position=action.Position
		elseif interact:GetAttribute("WasPlacing")==true then
			arrangeHud()
		end
		if interact:GetAttribute("WasPlacing")~=(build~=nil) then interact:SetAttribute("WasPlacing",build~=nil) end
		Instrument.thumbGlyph(interact,glyph)
		interact.Text = contextual
	end
	if build and root then
		if not ghost then
			ghost = Instance.new("Part")
			ghost.Name, ghost.Anchored = "ClientBuildPreview", true
			ghost.CanCollide, ghost.CanTouch, ghost.CanQuery = false, false, false
			ghost.Transparency, ghost.Color, ghost.Material = 0.55, palette.green, Enum.Material.Neon
			ghost.Size = Vector3.new(build.width, .12, build.depth)
			ghost.Parent = Workspace
			buildVisual(build)
		end
		local point = placementPoint or root.Position + root.CFrame.LookVector * 8
		local quarter = rotation == 90 or rotation == 270
		local width, depth = if quarter then build.depth else build.width, if quarter then build.width else build.depth
		gridX = math.round((point.X - width / 2) / build.gridStuds)
		gridZ = math.round((point.Z - depth / 2) / build.gridStuds)
		local at = Vector3.new(gridX * build.gridStuds + width / 2, 0, gridZ * build.gridStuds + depth / 2)
		local attempt = string.format("%d,%d,%d",gridX,gridZ,rotation)
		if rejectedPlacement ~= attempt then rejectedPlacement = nil end
		placementBlocked = rejectedPlacement ~= nil or candidateBlocked(at, Vector3.new(width-.02,4,depth-.02), root)
		local tint = if placementBlocked then palette.red else palette.green
		local definition = if build.contentId then contentName(build.contentId) else tr(build.name)
		local summary = tx("ui.common.preview.target",{target=definition}) .. "\n" .. (if placementBlocked then tx("ui.build.placement.blocked") .. "  ·  " .. formatNumber(rotation) .. "°" else tx("ui.build.can.place.value",{value=rotation}))
		if placementCard.Text ~= summary then placementCard.Text = summary end
		placementCard.TextColor3 = tint
		ghost.Color = tint
		ghost.CFrame = CFrame.new(at + Vector3.new(0,.15,0)) * CFrame.Angles(0, math.rad(rotation), 0)
		if buildModel then
			buildModel:PivotTo(ghost.CFrame)
			for _, part in ghostParts do if part.Color ~= tint then part.Color = tint end end
		end
	end
end)

-- Subscribe before asking. Pulse only while the initial handshake or a delta gap needs recovery.
while script:IsDescendantOf(game) do
	if snapshotNeeded then
		sync:FireServer()
	end
	task.wait(1)
end
