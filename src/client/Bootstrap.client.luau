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
		caption.TextScaled,caption.TextWrapped=true,true
		local font=Instance.new("UITextSizeConstraint")
		font.MinTextSize,font.MaxTextSize,font.Parent=11,14,caption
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

	local function capsule(surface: GuiObject)
		local rim=surface:FindFirstChildOfClass("UICorner") or Instance.new("UICorner")
		rim.CornerRadius,rim.Parent=UDim.new(.5,0),surface
	end

	-- Both rings are the actual Roblox input surfaces. The attack button has a second rim.
	function Instrument.thumb(control: TextButton, primary: boolean)
		control.AutoButtonColor,control.TextTransparency=false,1
		local signal=if primary then brass else cyan
		control.BackgroundColor3,control.BackgroundTransparency=ink,.09
		capsule(control)
		local edge=control:FindFirstChildOfClass("UIStroke")
		if edge then edge.Color,edge.Transparency,edge.Thickness=signal,.07,2 end
		local face=plate(control,"ThumbPlate",UDim2.new(1,-8,1,-8),UDim2.fromOffset(4,4),ink)
		face.BackgroundTransparency=1
		capsule(face)
		if primary then Instrument.edge(face,signal,.25) end
		local caption=lettering(control,"Legend",control.Text,UDim2.fromOffset(116,30),UDim2.fromOffset(-6,0),13)
		caption.TextColor3,caption.TextXAlignment,caption.BackgroundColor3,caption.BackgroundTransparency=signal,Enum.TextXAlignment.Center,ink,.05
		capsule(caption)
		control:GetPropertyChangedSignal("GuiState"):Connect(function()
			local down=control.GuiState==Enum.GuiState.Press
			if primary then caption.Visible=down or control.GuiState==Enum.GuiState.Hover end
			face.BackgroundTransparency=if down then .15 else 1
			face.BackgroundColor3=if primary then Color3.fromRGB(85,65,34) else Color3.fromRGB(42,78,67)
		end)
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

	function Instrument.navKey(control: TextButton, kind: string, shortcut: string)
		control.AutoButtonColor,control.TextTransparency=false,1
		control.BackgroundColor3,control.BackgroundTransparency=ink,.1
		capsule(control)
		local edge=control:FindFirstChildOfClass("UIStroke")
		if edge then edge.Color,edge.Transparency=bone,.45 end
		local glyph=Instrument.punch(control,kind,UDim2.fromScale(.5,.5),21,bone)
		local text=lettering(control,"Legend",control.Text,UDim2.fromOffset(142,38),UDim2.new(0,-5,.5,0),13)
		text.AnchorPoint,text.TextXAlignment=Vector2.new(1,.5),Enum.TextXAlignment.Center
		text.BackgroundColor3,text.BackgroundTransparency=ink,.04
		capsule(text)
		local function update()
			local active=control.GuiState==Enum.GuiState.Press or control.GuiState==Enum.GuiState.Hover
			text.Visible=active
			text.Text=if Input.TouchEnabled then control.Text else shortcut.."  ·  "..control.Text
			glyph.Rotation=if control.GuiState==Enum.GuiState.Press then -5 else 0
		end
		update()
		control:GetPropertyChangedSignal("GuiState"):Connect(update)
		control:GetPropertyChangedSignal("Text"):Connect(update)
	end

	function Instrument.weaponBand(band: TextLabel)
		capsule(band)
		band.TextTransparency,band.BackgroundTransparency=1,0
		Instrument.punch(band,"craft",UDim2.new(0,13,0,12),15,bone).Name="ToolMark"
		Instrument.punch(band,"reload",UDim2.new(0,13,0,12),15,brass).Name="AmmoMark"
		local track=plate(band,"MagazineTrack",UDim2.fromOffset(27,3),UDim2.new(1,-35,0,11),steel)
		plate(track,"Load",UDim2.fromScale(0,1),UDim2.fromOffset(0,0),cyan)
		local numbers=lettering(band,"Charge","",UDim2.new(1,-62,0,23),UDim2.fromOffset(23,0),17)
		numbers.Font,numbers.TextWrapped,numbers.TextScaled=Enum.Font.RobotoMono,false,true
		local fontSize=Instance.new("UITextSizeConstraint")
		fontSize.MinTextSize,fontSize.MaxTextSize,fontSize.Parent=12,17,numbers
		local service=lettering(band,"Condition","",UDim2.new(1,-29,0,20),UDim2.fromOffset(23,22),15)
		service.TextColor3=Color3.fromRGB(166,234,215)
		numbers.TextColor3=Color3.fromRGB(255,245,210)
		numbers.TextStrokeColor3,numbers.TextStrokeTransparency=ink,.45
		service.Font,service.TextWrapped=Enum.Font.RobotoMono,false
	end

	function Instrument.weaponReading(band: TextLabel, gun: boolean, reading: string, health: string?, fraction: number?)
		local tool=band:FindFirstChild("ToolMark") :: Frame
		local ammo=band:FindFirstChild("AmmoMark") :: Frame
		local main=band:FindFirstChild("Charge") :: TextLabel
		local second=band:FindFirstChild("Condition") :: TextLabel
		local track=band:FindFirstChild("MagazineTrack") :: Frame
		local load=track:FindFirstChild("Load") :: Frame
		local double=health~=nil
		tool.Visible,ammo.Visible=not gun or double,gun
		tool.Position=UDim2.new(0,13,0,if double then 32 else 12)
		main.Text,second.Text,second.Visible=reading,health or "",double
		track.Visible=fraction~=nil
		main.Size=UDim2.new(1,if fraction and not gun then -63 else -30,0,23)
		if gun then
			track.Position,track.Size=UDim2.new(1,-37,1,-11),UDim2.fromOffset(28,3)
			if not double then track.Position=UDim2.new(1,-37,0,11) main.Size=UDim2.new(1,-63,0,23) end
		else
			track.Position,track.Size=UDim2.new(1,-35,0,11),UDim2.fromOffset(27,3)
		end
		if fraction then load.Size=UDim2.fromScale(math.clamp(fraction,0,1),1) end
		load.BackgroundColor3=if fraction==0 then Color3.fromRGB(234,138,106) else cyan
		band.Size=UDim2.fromOffset(if gun then 182 else 139,if double then 43 else 24)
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
		local rivet=plate(cell,"Selector",UDim2.new(1,-5,0,3),UDim2.new(0,2,1,-3),bone)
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
		local shade = plate(screen,"EntryShade",UDim2.fromScale(1,1),UDim2.fromOffset(0,0),ink)
		shade.BackgroundTransparency = .30
		local panel = plate(shade,"LoadingCard",UDim2.new(.88,0,0,162),UDim2.fromScale(.5,.5),ink)
		panel.AnchorPoint = Vector2.new(.5,.5)
		local limit = Instance.new("UISizeConstraint")
		limit.MaxSize, limit.Parent = Vector2.new(550,162), panel
		Instrument.chassis(panel)
		local stock=plate(panel,"FieldStock",UDim2.new(1,-20,0,82),UDim2.fromOffset(10,10),bone)
		local seal=plate(stock,"SurveySeal",UDim2.fromOffset(60,60),UDim2.fromOffset(10,11),ink)
		Instrument.edge(seal,steel,.1)
		Instrument.punch(seal,"explore",UDim2.fromScale(.5,.5),46,brass)
		for _,corner in {0,1} do
			plate(seal,"Sight",UDim2.fromOffset(8,2),UDim2.new(corner,-corner*8,.5,-1),bone)
			plate(seal,"Sight",UDim2.fromOffset(2,8),UDim2.new(.5,-1,corner,-corner*8),bone)
		end
		local heading=lettering(stock,"Title",title,UDim2.new(1,-98,1,-14),UDim2.fromOffset(83,7),36)
		heading.Font,heading.TextColor3,heading.TextScaled=Enum.Font.RobotoCondensed,ink,true
		local titleLimit=Instance.new("UITextSizeConstraint")
		titleLimit.MinTextSize,titleLimit.MaxTextSize,titleLimit.Parent=15,37,heading
		local radio=plate(panel,"Receiver",UDim2.new(1,-20,0,54),UDim2.fromOffset(10,98),ink)
		-- A status lamp signals a pending connection. Its size never implies a load percentage.
		local lamp=plate(radio,"Signal",UDim2.fromOffset(8,8),UDim2.fromOffset(14,23),brass)
		capsule(lamp)
		local detail=lettering(radio,"State",message,UDim2.new(1,-54,1,-6),UDim2.fromOffset(34,3),17)
		detail.TextColor3,detail.TextScaled=cyan,true
		local detailLimit=Instance.new("UITextSizeConstraint")
		detailLimit.MinTextSize,detailLimit.MaxTextSize,detailLimit.Parent=12,17,detail
		screen.Parent = playerGui
		return function(ready: boolean, nextTitle: string, phase: string)
			screen.Enabled = not ready
			if not ready then
				heading.Text,detail.Text=nextTitle,phase
				lamp.BackgroundColor3=cyan
			end
		end
	end

	function Instrument.vitals(parent: Frame): (TextLabel, Frame, TextLabel, Frame)
		parent.BackgroundTransparency=1
		local function gauge(name: string, glyph: string, y: number, color: Color3): (TextLabel, Frame)
			local pill=plate(parent,name.."Instrument",UDim2.new(1,0,0,23),UDim2.fromOffset(0,y),ink)
			pill.BackgroundTransparency=.09
			capsule(pill)
			Instrument.punch(pill,glyph,UDim2.new(0,13,.5,0),15,color)
			local value=lettering(pill,name,"—",UDim2.fromOffset(38,23),UDim2.fromOffset(26,0),15)
			value.Font,value.TextWrapped=Enum.Font.RobotoMono,false
			local rail=plate(pill,"Track",UDim2.new(1,-73,0,4),UDim2.new(0,63,.5,-2),steel)
			return value,plate(rail,"Fill",UDim2.fromScale(0,1),UDim2.fromOffset(0,0),color)
		end
		local health,healthFill=gauge("HP","health",0,cyan)
		local food,foodFill=gauge("Hunger","ration",26,brass)
		local warning=lettering(parent,"RationWarning","",UDim2.new(1,0,0,28),UDim2.fromOffset(0,51),13)
		warning.TextXAlignment,warning.TextColor3=Enum.TextXAlignment.Center,brass
		warning.BackgroundColor3,warning.BackgroundTransparency,warning.Visible=ink,.06,false
		capsule(warning)
		return health,healthFill,food,foodFill
	end

	function Instrument.dial(parent: Frame)
		capsule(parent)
		local sun=plate(parent,"Sun",UDim2.fromOffset(8,8),UDim2.new(0,16,.5,0),brass)
		sun.AnchorPoint=Vector2.new(.5,.5)
		capsule(sun)
		for index=0,7 do
			local angle=math.rad(index*45)
			local ray=plate(sun,"Ray",UDim2.fromOffset(1,3),UDim2.new(.5,math.cos(angle)*7,.5,math.sin(angle)*7),bone)
			ray.AnchorPoint,ray.Rotation=Vector2.new(.5,.5),index*45+90
		end
		local moon=plate(parent,"Moon",UDim2.fromOffset(13,13),UDim2.new(0,10,.5,-6),cyan)
		capsule(moon)
		local shadow=plate(moon,"Umbra",UDim2.fromOffset(11,11),UDim2.fromOffset(5,-2),ink)
		capsule(shadow)
		moon.Visible,sun.Visible=false,false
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
local hp,hpFill,hunger,hungerFill=Instrument.vitals(status)
local armorBand = Instrument.band(status, "Armor", UDim2.new(1,0,0,25), UDim2.fromOffset(0,51))
local reload = button(gui, "Reload", "", UDim2.fromOffset(103, 44), UDim2.new(1, -12, 0, 82))
reload.AnchorPoint, reload.Visible = Vector2.new(1, 0), false
local clock = box(gui, "Clock", UDim2.fromOffset(136, 67), UDim2.new(1, -12, 0, 8))
clock.AnchorPoint = Vector2.new(1, 0)
clock.BackgroundColor3,clock.BackgroundTransparency=palette.ink,.16
Instrument.dial(clock)
local day=label(clock,"Day","—",UDim2.new(.56,-28,1,0),UDim2.fromOffset(27,0))
local phase=label(clock,"Phase","—",UDim2.new(.44,-3,1,0),UDim2.fromScale(.56,0))
for _,readout in {day,phase} do
	readout.Font,readout.TextScaled,readout.TextWrapped=Enum.Font.RobotoMono,true,true
	local size=Instance.new("UITextSizeConstraint")
	size.MinTextSize,size.MaxTextSize,size.Parent=12,15,readout
end

local bar = box(gui, "Quickslots", UDim2.fromOffset(252, 56), UDim2.new(0.5, 0, 1, -12))
bar.AnchorPoint = Vector2.new(0.5, 1)
local weaponBand = Instrument.band(bar, "WeaponReadout", UDim2.fromOffset(139,24), UDim2.new(.5,0,0,-3))
weaponBand.AnchorPoint = Vector2.new(.5,1)
Instrument.weaponBand(weaponBand)
bar.BackgroundTransparency = 1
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
Instrument.navKey(reload,"reload","R")
local function arrangeHud()
	local width,height=gui.AbsoluteSize.X,gui.AbsoluteSize.Y
	local m=Dials.measure(width,height)
	local touch=Input.TouchEnabled
	local margin=if m.compact then 9 else 22
	local gutter=if m.compact then 3 else 4
	local diameter=if m.compact then 44 else 48
	local clockWidth=if m.compact then 128 else 150
	local vitalsWidth=if m.compact then math.clamp(math.floor((width-clockWidth)*.5-margin-6),105,128) else 168
	status.Size,status.AnchorPoint=UDim2.fromOffset(vitalsWidth,49),Vector2.zero
	status.Position=UDim2.fromOffset(margin,7)
	clock.AnchorPoint=Vector2.new(.5,0)
	clock.Size=UDim2.fromOffset(clockWidth,if m.compact then 26 else 32)
	local clockLine=if width*.5-clockWidth*.5<margin+vitalsWidth+2 then 60 else 7
	clock.Position=UDim2.new(.5,0,0,clockLine)

	local slot=if m.compact then 44 else 52
	local trayWidth=5*slot+4*gutter
	local centered=m.compact or touch
	bar.Size=UDim2.fromOffset(trayWidth,slot)
	bar.AnchorPoint=Vector2.new(if centered then .5 else 0,1)
	bar.Position=if centered then UDim2.new(.5,0,1,-m.bottom) else UDim2.new(0,margin,1,-m.bottom)
	for index,cell in slots do
		cell.Size,cell.Position=UDim2.fromOffset(slot,slot),UDim2.fromOffset((index-1)*(slot+gutter),0)
	end
	weaponBand.AnchorPoint,weaponBand.Position=Vector2.new(0,1),UDim2.fromOffset(0,-4)
	reload.Size,reload.AnchorPoint=UDim2.fromOffset(44,44),Vector2.new(1,1)
	reload.Position=if centered then UDim2.new(.5,math.floor(trayWidth/2),1,-m.bottom-slot-4) else UDim2.new(0,margin+trayWidth,1,-m.bottom-slot-4)

	local primary=if touch then 57 else 55
	local secondary=if touch then 47 else 46
	local floor=if width<565 then slot+42 else m.bottom+4
	if touch then
		local controls=playerGui:FindFirstChild("TouchGui")
		local jump=if controls then controls:FindFirstChild("JumpButton",true) else nil
		if jump and jump:IsA("GuiObject") and jump.Visible and jump.AbsoluteSize.Y>0 then
			local clearance=gui.AbsolutePosition.Y+height-jump.AbsolutePosition.Y+8
			if clearance>0 and clearance<height*.6 then floor=math.max(floor,clearance) end
		end
	end
	action.Size,action.Position=UDim2.fromOffset(primary,primary),UDim2.new(1,-margin,1,-floor)
	interact.Size,interact.Position=UDim2.fromOffset(secondary,secondary),UDim2.new(1,-margin-primary-8,1,-floor-12)
	local attackLegend=action:FindFirstChild("Legend") :: TextLabel
	local useLegend=interact:FindFirstChild("Legend") :: TextLabel
	for _,legend in {attackLegend,useLegend} do
		legend.AnchorPoint,legend.Position=Vector2.new(1,1),UDim2.new(1,0,0,-3)
	end
	attackLegend.Visible=preview~=nil
	useLegend.Visible=true

	-- Keep the three thumb targets clear of native jump even on a short landscape viewport.
	local horizontal=height-floor-primary<7+(diameter*3+2*gutter)+4
	local stackLength=diameter*3+gutter*2
	toolbar.Size=if horizontal then UDim2.fromOffset(stackLength,diameter) else UDim2.fromOffset(diameter,stackLength)
	toolbar.AnchorPoint=Vector2.new(1,0)
	local navY=if horizontal and width-margin-stackLength<width*.5+clockWidth*.5+3 then clockLine+33 else 7
	toolbar.Position=UDim2.new(1,-margin,0,navY)
	for index,key in {openBag,openFacilities,openMenu} do
		key.Size=UDim2.fromOffset(diameter,diameter)
		local offset=(index-1)*(diameter+gutter)
		key.Position=if horizontal then UDim2.fromOffset(offset,0) else UDim2.fromOffset(0,offset)
		local legend=key:FindFirstChild("Legend") :: TextLabel
		legend.AnchorPoint=if horizontal then Vector2.new(1,0) else Vector2.new(1,.5)
		legend.Position=if horizontal then UDim2.new(1,0,1,3) else UDim2.new(0,-5,.5,0)
	end
	notice.Size=UDim2.new(0,math.min(420,math.max(170,width-200)),0,34)
	notice.Position=UDim2.new(.5,0,1,-m.bottom-slot-53)
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(arrangeHud)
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
-- Route replies to the unused title area of an open sheet. Never shift its controls.
do
	local slip=label(panel,"ResultSlip","",title.Size,title.Position)
	slip.TextWrapped,slip.TextScaled,slip.TextColor3=true,true,palette.green
	slip.TextXAlignment,slip.Font=Enum.TextXAlignment.Left,Enum.Font.GothamBold
	local limit=Instance.new("UITextSizeConstraint")
	limit.MinTextSize,limit.MaxTextSize,limit.Parent=12,17,slip
	local function sync()
		local active=panel.Visible and notice.Text~=""
		slip.Visible,title.Visible,notice.Visible=active,not active,not panel.Visible
		slip.Size,slip.Position,slip.Text=title.Size,title.Position,notice.Text
	end
	for _,prop in {"Position","Size"} do title:GetPropertyChangedSignal(prop):Connect(sync) end
	notice:GetPropertyChangedSignal("Text"):Connect(sync)
	panel:GetPropertyChangedSignal("Visible"):Connect(sync)
	sync()
end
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

-- One local sheet of edge metal, weave and control stamps for the equipment screens.
-- It is loaded once on first entry. Text and original controls work without it.
local FieldShell = (function()
	local stock = require("./interface/FieldFinish")
	local attempted = false
	local texture: EditableImage? = nil
	local function prepare()
		if attempted then return end
		attempted = true
		local ok = pcall(function()
			local codec = game:GetService("EncodingService")
			local raw = codec:DecompressBuffer(codec:Base64Decode(buffer.fromstring(stock.rgbaZstd)), Enum.CompressionAlgorithm.Zstd)
			assert(buffer.len(raw) == stock.edge * stock.edge * 4)
			local size = Vector2.new(stock.edge, stock.edge)
			local img = game:GetService("AssetService"):CreateEditableImage({Size=size})
			if not img then return end
			texture = img
			img:WritePixelsBuffer(Vector2.zero, size, raw)
		end)
		if not ok and texture then
			texture:Destroy()
			texture = nil
		end
		panel:SetAttribute("FieldFinish", if texture then "LocalAtlas" else "Native")
	end
	gui.Destroying:Once(function()
		if texture then texture:Destroy() end
		texture = nil
	end)

	local function printTile(parent: GuiObject, name: string, x: number, y: number, size: number): ImageLabel
		local tile = Instance.new("ImageLabel")
		tile.Name, tile.BackgroundTransparency = name, 1
		tile.ImageRectOffset, tile.ImageRectSize = Vector2.new(x,y), Vector2.new(size,size)
		tile.ImageContent = Content.fromObject(assert(texture))
		tile.Size, tile.Parent = UDim2.fromScale(1,1), parent
		return tile
	end
	local function stamp(parent: GuiObject, name: string, centre: UDim2, edge: number, tint: Color3)
		local index = stock.glyphs[name]
		local mark = printTile(parent,"Stamp",index%8*32,192+math.floor(index/8)*32,32)
		mark.AnchorPoint, mark.Position = Vector2.new(.5,.5), centre
		mark.Size, mark.ImageColor3 = UDim2.fromOffset(edge,edge), tint
		mark.ZIndex = 2
		return mark
	end

	local casing: ImageLabel? = nil
	local emblem: ImageLabel? = nil
	local function seat()
		local rim = printTile(panel, "PressedRim", 0, 0, 192)
		rim.ScaleType, rim.SliceCenter = Enum.ScaleType.Slice, Rect.new(53,59,140,148)
		rim.ZIndex = 0
		local weave = printTile(rim,"Twill",192,0,64)
		weave.ScaleType, weave.TileSize = Enum.ScaleType.Tile, UDim2.fromOffset(64,64)
		weave.Size, weave.Position = UDim2.new(1,-22,1,-66), UDim2.fromOffset(11,54)
		weave.ImageTransparency = .45
		emblem = stamp(rim,"Bag",UDim2.fromOffset(32,28),28,palette.amber)
		casing = rim
	end
	local function edgeKey(key: TextButton, usePlate: boolean)
		local plate = key:FindFirstChild("Die") :: ImageLabel?
		local surface = key:FindFirstChildOfClass("UIStroke")
		if not usePlate then
			if plate then plate.Visible=false end
			key.BackgroundTransparency, key.TextTransparency = 0, 0
			if surface then surface.Enabled=true end
			return
		end
		if surface then surface.Enabled=false end
		key.BackgroundTransparency, key.TextTransparency = 1, 1
		local cap = plate or printTile(key, "Die", 192, 128, 64)
		if not plate then
			local symbol = stamp(cap,key.Name,UDim2.fromScale(.5,.5),24,palette.paper)
			key:GetPropertyChangedSignal("GuiState"):Connect(function()
				local pressed = key.GuiState == Enum.GuiState.Press
				symbol.ImageColor3 = if key.GuiState == Enum.GuiState.Idle then palette.paper else palette.amber
				cap.Position = UDim2.fromOffset(0,if pressed then 2 else 0)
			end)
		end
		cap.Visible = true
	end

	local function update(kind: string?)
		local active = kind ~= nil
		if active then
			prepare()
			if texture and not casing then seat() end
		end
		local usePlate = active and texture ~= nil
		if casing then casing.Visible = usePlate end
		if usePlate and kind and emblem then
			local ix = stock.glyphs[kind]
			emblem.ImageRectOffset = Vector2.new(ix%8*32,192+math.floor(ix/8)*32)
			emblem.ImageColor3 = if kind=="Death" then Color3.fromRGB(255,147,112) else palette.amber
		end
		local oldCase = panel:FindFirstChild("FieldCase")
		if oldCase and oldCase:IsA("ImageLabel") then oldCase.Visible = active and not usePlate end
		panel.BackgroundTransparency = if usePlate then 1 else 0
		outline.Enabled = not usePlate
		for _,name in {"BrassEdge","Seam"} do
			local seam = panel:FindFirstChild(name)
			if seam and seam:IsA("GuiObject") then seam.Visible = not usePlate end
		end
		local compact = gui.AbsoluteSize.Y<500 or gui.AbsoluteSize.X<780
		local width = if usePlate then 45 else 88
		for i,key in {close,back} do
			key.Size = UDim2.fromOffset(width,44)
			key.Position = UDim2.new(1,-i*(width+5)-(if usePlate then 10 else 1),0,if usePlate then 5 else 4)
			edgeKey(key,usePlate)
		end
		local left = if usePlate then 54 else 14
		local right = if kind=="Death" then 14 else 2*(width+5)+18
		title.Position, title.Size = UDim2.fromOffset(left,1), UDim2.new(1,-left-right,0,49)
		title.Font = if active then Enum.Font.RobotoCondensed else Enum.Font.GothamBold
		title.TextSize = if not active then 20 elseif compact then 23 else 28
		title.TextColor3 = if active then Color3.fromRGB(248,240,216) else palette.paper
		title.TextScaled = active
		local limit = title:FindFirstChildOfClass("UITextSizeConstraint")
		if not limit then
			limit = Instance.new("UITextSizeConstraint")
			limit.Parent = title
		end
		limit.MinTextSize,limit.MaxTextSize = 13,title.TextSize
	end

	local function section(control: TextButton, key: string, selected: boolean)
		control.AutoButtonColor = false
		local edge = control:FindFirstChildOfClass("UIStroke")
		if edge then edge.Enabled=false end
		local dark = Color3.fromRGB(32,33,26)
		local tint = if selected then dark else palette.paper
		local keyColour = if selected then Color3.fromRGB(255,200,113) else Color3.fromRGB(69,92,80)
		control.BackgroundColor3 = keyColour
		control.TextTransparency = 1
		local face: GuiObject = control
		if texture then
			local cap = printTile(control,"Selector",192,64,64)
			cap.ImageColor3 = keyColour
			cap.Size, cap.Position = UDim2.new(1,0,1,-1),UDim2.fromOffset(0,0)
			control.BackgroundTransparency = 1
			face = cap
			stamp(cap,key,UDim2.new(0,19,.5,0),23,if selected then dark else palette.amber)
		end
		local inset = if texture then 34 else 6
		local caption = label(control,"Caption",control.Text,UDim2.new(1,-inset-6,1,-5),UDim2.fromOffset(inset,2))
		caption.Font,caption.TextColor3 = Enum.Font.GothamBold,tint
		caption.TextScaled,caption.TextWrapped,caption.ZIndex = true,true,2
		local cap = Instance.new("UITextSizeConstraint")
		cap.MinTextSize,cap.MaxTextSize,cap.Parent = 11,15,caption
		if selected then
			local latch = box(control,"Latch",UDim2.new(.38,0,0,3),UDim2.new(.31,0,1,-3))
			latch.BackgroundColor3,latch.ZIndex = Color3.fromRGB(255,225,153),3
		end
		control:GetPropertyChangedSignal("GuiState"):Connect(function()
			local pressed = control.GuiState==Enum.GuiState.Press
			if face~=control then face.Position = UDim2.fromOffset(0,if pressed then 2 else 0) end
			caption.TextColor3 = if not selected and control.GuiState==Enum.GuiState.Hover then palette.amber else tint
		end)
	end
	return table.freeze({update=update, section=section})
end)()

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
	hp.Text=if full then formatNumber(math.ceil(full.hp)) else "—"
	hunger.Text=if full then formatNumber(math.ceil(full.hunger)) else "—"
	local warning=status:FindFirstChild("RationWarning") :: TextLabel
	warning.Visible=full~=nil and full.hunger<=30
	if warning.Visible and full then
		warning.Text=tx(if full.hunger<=0 then "ui.common.starving" elseif full.hunger<=10 then "ui.common.very.hungry" else "ui.common.hungry")
	end
	armorBand.Position=UDim2.fromOffset(0,if warning.Visible then 81 else 51)
	hpFill.Size = UDim2.fromScale(if full then math.clamp(full.hp / 100, 0, 1) else 0, 1)
	hungerFill.Size = UDim2.fromScale(if full then math.clamp(full.hunger / 100, 0, 1) else 0, 1)
	hungerFill.BackgroundColor3 = if full and full.hunger <= 10 then palette.red else palette.amber
	local currentDay, period = world:GetAttribute("Day"), world:GetAttribute("Period")
	local activeSeconds, statusPhase = world:GetAttribute("ActiveSeconds"), world:GetAttribute("Phase")
	local knownTime = full ~= nil and type(activeSeconds) == "number" and type(currentDay) == "number" and (period == "DAY" or period == "NIGHT")
	local sun=clock:FindFirstChild("Sun") :: Frame
	local moon=clock:FindFirstChild("Moon") :: Frame
	sun.Visible,moon.Visible=knownTime and period=="DAY",knownTime and period=="NIGHT"
	day.Visible=knownTime
	day.Text=if knownTime and type(currentDay)=="number" then tx("ui.hud.day.value",{value=currentDay}) else "—"
	local minutes=if knownTime and type(activeSeconds)=="number" then math.floor(PresentationMath.clockHours(activeSeconds)*60)%1440 else nil
	local running=statusPhase=="ACTIVE" and minutes~=nil
	phase.Position=if running then UDim2.fromScale(.56,0) else UDim2.fromOffset(4,0)
	phase.Size=if running then UDim2.new(.44,-3,1,0) else UDim2.new(1,-8,1,0)
	if not running then day.Visible,sun.Visible,moon.Visible=false,false,false end
	phase.Text=if running and minutes then string.format("%02d:%02d",math.floor(minutes/60),minutes%60) else tx(phaseLabels[tostring(statusPhase)] or "ui.common.connecting")
	entryDisplay(full ~= nil and (statusPhase == "ACTIVE" or statusPhase == "DEAD_PENDING"),
		tx("ui.start.survive.the.ruins"), if statusPhase == "ACTIVE" then tx("ui.load.checking.the.previous.run") else phase.Text)
	local weapon = if data then data.weapon else nil
	reload.Visible=weapon~=nil and page==nil
	weaponBand.Visible=weapon~=nil and page==nil
	if weapon then
		local detail=if data then data.weaponDetail else nil
		reload.Text=if detail and detail.reloading then tx("ui.common.reloading") else tx("ui.common.reload.loaded.capacity",{loaded=weapon.loaded,capacity=weapon.capacity})
		local reading=formatNumber(weapon.loaded).." / "..formatNumber(weapon.capacity)
		local condition: string?=nil
		if detail and detail.reserve~=nil then reading..="  +"..formatNumber(detail.reserve) end
		weaponBand.Text=if detail and detail.reserve~=nil then tx("ui.hud.ammunition",{loaded=weapon.loaded,capacity=weapon.capacity,reserve=detail.reserve}) else reload.Text
		if data then
			for _,item in data.items do
				if item.id~=weapon.id then continue end
				local cap=if data.durabilityCaps then data.durabilityCaps[item.id] else nil
				if item.durability~=nil and cap and cap>0 then condition=formatNumber(item.durability).." / "..formatNumber(cap) end
				break
			end
		end
		Instrument.weaponReading(weaponBand,true,reading,condition,if weapon.capacity>0 then weapon.loaded/weapon.capacity else nil)
		-- The reload request only exposes progress when the server reports it.
		local cap=reload:FindFirstChild("Glyph") :: Frame
		cap.Rotation=if detail and detail.reloading then -24 else 0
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
		cell.BackgroundColor3 = if selected then Color3.fromRGB(42,52,47) else Color3.fromRGB(21,32,29)
		cell.BackgroundTransparency = if selected then .05 else .29
		local bezel = cell:FindFirstChildOfClass("UIStroke")
		if bezel then
			bezel.Color = if selected then palette.paper else palette.muted
			bezel.Transparency = if selected then .05 else .48
		end
		cell.TextColor3 = if selected then palette.amber else palette.paper
		local selector=cell:FindFirstChild("Selector") :: Frame
		selector.Visible=selected
		local ref = if data then data.quickslots[index] else nil
		local item = if ref then hudItems[ref] else nil
		if selected and not weapon and item and data and item.durability~=nil and page==nil then
			local cap=if data.durabilityCaps then data.durabilityCaps[item.id] else nil
			weaponBand.Visible=true
			local reading=formatNumber(item.durability)..(if cap and cap>0 then " / "..formatNumber(cap) else "")
			weaponBand.Text=tx("ui.common.item.durability.value",{item=publicContentName(Projection.itemContentId(item) or tr(item.name),tr(item.name)),value=reading})
			Instrument.weaponReading(weaponBand,false,reading,nil,if cap and cap>0 then item.durability/cap else nil)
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
        if page == "Bag" or page == "Recipes" or page == "Facilities" or page=="Collect" or page=="Destination" then
            local kind = ({ApplyCollect="assign",ChooseStorage="bag",Repair="craft",CancelCraft="drop",BackToJob="bag",ReturnBench="workshop",Assign="assign", Equip="equip", Unequip="equip", Use="use", Drop="drop", RunRecipe="craft", Claim="claim"})[key]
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

-- Drafting paper and pressed metal are shared by the pack and the pattern bench.
-- All marks are passive GUI primitives. The selected model still uses the LOCAL detail cache.
local FieldKit = (function()
	local Kit = {
		paper = Color3.fromRGB(230,222,196), ink = Color3.fromRGB(30,43,39),
		sage = Color3.fromRGB(191,201,178), etched = Color3.fromRGB(78,97,85),
		rubber = Color3.fromRGB(25,36,35), rim = Color3.fromRGB(90,106,94),
		brass = Color3.fromRGB(248,190,98), mint = Color3.fromRGB(137,208,182),
	}
	local function mark(parent: GuiObject,name: string,size: UDim2,position: UDim2,color: Color3,alpha: number): Frame
		local frame=Instance.new("Frame")
		frame.Name,frame.Size,frame.Position=name,size,position
		frame.BackgroundColor3,frame.BackgroundTransparency,frame.BorderSizePixel=color,alpha,0
		frame.Parent=parent
		return frame
	end
	function Kit.socket(parent: GuiObject, selected: boolean)
		parent.BackgroundColor3 = Kit.rubber
		local edge = Instance.new("UIStroke")
		edge.ApplyStrokeMode,edge.Thickness=Enum.ApplyStrokeMode.Border,if selected then 2 else 1
		edge.Color,edge.Transparency,edge.Parent=if selected then Kit.brass else Kit.rim,if selected then 0 else .18,parent
		if selected then
			mark(parent,"SelectionLip",UDim2.new(1,-4,0,3),UDim2.new(0,2,1,-4),Kit.brass,0)
		end
	end
	function Kit.draft(parent: GuiObject, ring: boolean)
		parent.BackgroundColor3=if ring then Kit.sage else Kit.paper
		-- Absolute pixel spacing keeps horizontal and vertical ruling square at every aspect ratio.
		local ruling=mark(parent,"DraftGrid",UDim2.fromScale(1,1),UDim2.fromOffset(0,0),Kit.ink,1)
		ruling.ClipsDescendants=true
		for axis=1,2 do
			local count=if axis==1 then 16 else 10
			for i=1,count do
				local p=(i-1)*22+9
				mark(ruling,"Rule",if axis==1 then UDim2.new(0,1,1,0) else UDim2.new(1,0,0,1),
					if axis==1 then UDim2.fromOffset(p,0) else UDim2.fromOffset(0,p),Kit.etched,if i%4==1 then .80 else .91)
			end
		end
		if ring then
			local ringFace=mark(ruling,"Gauge",UDim2.fromScale(.76,.76),UDim2.fromScale(.5,.5),Kit.sage,1)
			ringFace.AnchorPoint=Vector2.new(.5,.5)
			local aspect=Instance.new("UIAspectRatioConstraint")
			aspect.AspectRatio,aspect.Parent=1,ringFace
			local corner=Instance.new("UICorner")
			corner.CornerRadius,corner.Parent=UDim.new(1,0),ringFace
			local stroke=Instance.new("UIStroke")
			stroke.Color,stroke.Transparency,stroke.Parent=Kit.etched,.65,ringFace
			mark(ruling,"DatumX",UDim2.new(.87,0,0,1),UDim2.fromScale(.065,.5),Kit.etched,.70)
			mark(ruling,"DatumY",UDim2.new(0,1,.87,0),UDim2.fromScale(.50,.065),Kit.etched,.70)
		end
	end
	function Kit.clips(parent: GuiObject)
		for _,x in {0,1} do
			mark(parent,"Binding",UDim2.fromOffset(22,3),UDim2.new(x,if x==0 then 9 else -31,0,1),Kit.etched,.16)
		end
	end
	return table.freeze(Kit)
end)()

local function itemCard(item: Projection.Item, expanded: boolean?, equipped: boolean?)
	local id = Projection.itemContentId(item)
	local name = publicContentName(id or tr(item.name),tr(item.name))
	local hero = expanded == true
	local camera = Workspace.CurrentCamera
	local sideBySide = hero and gui.AbsoluteSize.X > 0 and (gui.AbsoluteSize.X < 780 or gui.AbsoluteSize.Y < 440)
	local showcase = hero and page == "Bag"
	local plateHeight = if sideBySide then (if showcase then if list.AbsoluteSize.X>=520 then math.clamp(math.floor(list.AbsoluteSize.Y-16),150,268) else 118 else 122)
		elseif showcase and camera then math.clamp(math.floor(camera.ViewportSize.Y*.43),220,322)
		elseif hero then 158 else 66
	local height = if sideBySide then plateHeight+12 elseif hero then plateHeight+66 else 78
	local frame = box(list, "Item", UDim2.new(1,-8,0,height), UDim2.fromOffset(0,0))
	frame.LayoutOrder = #list:GetChildren()-1
	frame.BackgroundColor3 = palette.panel
	local photoHeight = plateHeight
	local photoWidth = if sideBySide then UDim.new(.42,-8) elseif hero then UDim.new(1,-12) else UDim.new(0,70)
	local photo = box(frame, "EquipmentPortrait", UDim2.new(photoWidth,UDim.new(0,photoHeight)), UDim2.fromOffset(6,6))
	photo.BackgroundColor3 = Color3.fromRGB(48,61,53)
	if showcase then
		frame.BackgroundColor3 = FieldKit.paper
		FieldKit.draft(photo,true)
		FieldKit.clips(frame)
	else
		local light = Instance.new("UIGradient")
		light.Color = ColorSequence.new(Color3.fromRGB(227,234,227),Color3.fromRGB(103,125,108))
		light.Rotation, light.Parent = 110, photo
	end
	if id then
		local edge = if hero then plateHeight-10 else 62
		local size=UDim2.fromOffset(edge,edge)
		local position=UDim2.new(.5,-math.floor(edge/2),.5,-math.floor(edge/2))
		if showcase then
			DetailPortrait.bind(photo,id,UDim2.new(1,-12,1,-12),UDim2.fromOffset(6,6),artIn)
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
		quantity.Visible=false -- The paper specification carries the full stack count.
	end
	local x, y = if sideBySide then 7 elseif hero then 10 else 84, if sideBySide then 10 elseif hero then plateHeight+13 else 4
	local details = Instance.new("Frame")
	details.Name,details.BackgroundTransparency = "EquipmentDetails",1
	details.Position = UDim2.new(if sideBySide then .42 else 0,x,0,y)
	details.Size = UDim2.new(if sideBySide then .58 else 1,-x-8,0,0)
	details.AutomaticSize,details.Parent = Enum.AutomaticSize.Y,frame
	local layout = Instance.new("UIListLayout")
	layout.SortOrder,layout.Padding,layout.Parent = Enum.SortOrder.LayoutOrder,UDim.new(0,3),details
	local function fitDetails()
		local well=frame:FindFirstChild("InspectorActionWell")
		local extra=if well and well:IsA("Frame") then well.Size.Y.Offset+8 else 0
		frame.Size = UDim2.new(1,-8,0,math.max(height,y+layout.AbsoluteContentSize.Y+8+extra))
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fitDetails)
	local title = label(details,"Name",name,UDim2.new(1,0,0,24),UDim2.fromOffset(0,0))
	title.AutomaticSize,title.TextSize,title.Font = Enum.AutomaticSize.Y,if showcase and not sideBySide then 24 elseif hero then 18 else 15,Enum.Font.GothamBold
	title.TextXAlignment,title.TextWrapped = Enum.TextXAlignment.Left,true
	if showcase then
		title.TextColor3,title.Font = FieldKit.ink,Enum.Font.RobotoCondensed
		title.TextSize=if sideBySide then 25 else 28
		if not sideBySide then
			-- The equipment name is the document title, with the proof and specification below.
			title.Parent,title.Position,title.Size=frame,UDim2.fromOffset(12,6),UDim2.new(1,-24,0,32)
			local function bindTitle()
				local top=math.max(32,title.AbsoluteSize.Y)+10
				photo.Position=UDim2.fromOffset(6,top)
				y=top+photoHeight+5
				details.Position=UDim2.fromOffset(10,y)
				fitDetails()
			end
			title:GetPropertyChangedSignal("AbsoluteSize"):Connect(bindTitle)
			bindTitle()
		end
		local prefix=if id then id:match("^([A-Z]+)") else nil
		local categories: {[string]:string}={ARMOR="ui.bag.armor",SHOE="ui.bag.footwear",BAG="ui.common.bag",TOOL="ui.common.tools",
			MELEE="ui.common.weapons.ammo",RANGED="ui.common.weapons.ammo",AMMO="ui.common.ammo",BOT="ui.common.robots",
			FAC="ui.common.construction",MAT="ui.common.components",PRC="ui.common.components",FOOD="ui.common.consumables",MED="ui.common.consumables"}
		local key = if equipped then "ui.bag.equipped" elseif prefix then categories[prefix] else nil
		if key then
			local stamp = label(details,"InspectionLabel",tx(key),UDim2.new(1,0,0,17),UDim2.fromOffset(0,0))
			stamp.LayoutOrder,stamp.TextXAlignment,stamp.Font=-1,Enum.TextXAlignment.Left,Enum.Font.GothamBold
			stamp.TextColor3,stamp.TextSize,stamp.TextWrapped=FieldKit.etched,13,true
			stamp.AutomaticSize=Enum.AutomaticSize.Y
		end
		local stock=label(details,"Stack",tx("ui.loot.quantity").."    "..formatNumber(item.quantity),UDim2.new(1,0,0,22),UDim2.fromOffset(0,0))
		stock.LayoutOrder,stock.TextColor3,stock.TextXAlignment=1,FieldKit.ink,Enum.TextXAlignment.Left
		stock.AutomaticSize,stock.TextWrapped=Enum.AutomaticSize.Y,true
	end
	if item.durability == nil then return end
	local cap = if projection and projection.durabilityCaps then projection.durabilityCaps[item.id] else nil
	local text = tx("ui.repair.durability") .. "   " .. formatNumber(item.durability)
	if cap then text ..= "/" .. formatNumber(cap) end
	if item.durability == 0 then text = "×  " .. text end
	local condition = label(details,"Condition",text,UDim2.new(1,0,0,20),UDim2.fromOffset(0,0))
	condition.AutomaticSize,condition.LayoutOrder = Enum.AutomaticSize.Y,2
	condition.TextSize, condition.TextXAlignment, condition.TextWrapped = 14,Enum.TextXAlignment.Left,true
	condition.TextColor3 = if showcase then (if item.durability == 0 then Color3.fromRGB(138,48,35) else Color3.fromRGB(56,69,58))
		else (if item.durability == 0 then palette.red else palette.muted)
	local ratio = EquipmentSheetModel.ratio(item.durability,cap)
	if ratio then
		local rail = box(details,"Durability",UDim2.new(1,0,0,4),UDim2.fromOffset(0,0))
		rail.LayoutOrder = 3
		rail.BackgroundColor3 = if showcase then Color3.fromRGB(186,184,159) else palette.ink
		local fill = box(rail,"Remaining",UDim2.fromScale(ratio,1),UDim2.fromOffset(0,0))
		fill.BackgroundColor3 = if ratio <= .2 then palette.red elseif showcase then Color3.fromRGB(71,126,102) else palette.green
	end
end

local function changeRow(key: string, caption: string, value: string, callback: () -> ()): TextButton
	local control = button(list,key,"",UDim2.new(1,-8,0,50),UDim2.fromOffset(0,0))
	control.LayoutOrder = #list:GetChildren()-1
	local well = box(control,"Readout",UDim2.new(.53,-8,1,-8),UDim2.new(.47,4,0,4))
	well.BackgroundColor3 = Color3.fromRGB(19,31,30)
	local left = label(control,"Caption",caption,UDim2.new(.47,-14,1,-6),UDim2.fromOffset(10,3))
	local right = label(well,"Value",value,UDim2.new(1,-30,1,-4),UDim2.fromOffset(6,2))
	for _,text in {left,right} do
		text.TextWrapped,text.TextScaled = true,true
		local cap = Instance.new("UITextSizeConstraint")
		cap.MinTextSize,cap.MaxTextSize,cap.Parent = 12,16,text
	end
	left.TextXAlignment,right.TextXAlignment = Enum.TextXAlignment.Left,Enum.TextXAlignment.Right
	right.Font,right.TextColor3 = Enum.Font.GothamBold,palette.green
	for _,side in {-1,1} do
		local tick = box(well,"Index",UDim2.fromOffset(8,2),UDim2.new(1,-15,.5,side*3-1))
		tick.BackgroundColor3,tick.Rotation = palette.amber,-side*45
	end
	control.Activated:Connect(callback)
	return control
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
	local legendWidth=width-base-20
	local sideLegend=legendWidth>=245 and base>=195 and (base>=286 or legendWidth>=354)
	local holder = box(list, "MapCanvas", UDim2.new(1, -8, 0, base + 8), UDim2.fromOffset(0, 0))
	holder.LayoutOrder = #list:GetChildren() - 1
	Instrument.chassis(holder)
	local chart = Instance.new("Frame")
	chart.Name, chart.Size = "Map", UDim2.fromOffset(base, base)
	chart.AnchorPoint = Vector2.new(if sideLegend then 0 else .5, .5)
	chart.Position = if sideLegend then UDim2.fromOffset(4, base/2+4) else UDim2.fromScale(.5, .5)
	local border = Instance.new("UIStroke")
	border.Thickness, border.Color, border.Parent = 1, Color3.fromRGB(129,149,135), chart
	chart.ClipsDescendants, chart.BorderSizePixel = true, 0
	chart.BackgroundColor3, chart.Parent = Color3.fromRGB(43, 66, 60), holder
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
				patch("Road", part.Position.X, part.Position.Z, w, d, Color3.fromRGB(123, 137, 115), 1)
			end
		end
	end
	if formal then
		-- Show the full territorial outline, with no streets or sites revealed inside a locked district.
		local dim = {Color3.fromRGB(38,52,52), Color3.fromRGB(47,55,51), Color3.fromRGB(32,43,42), Color3.fromRGB(38,47,46)}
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
		local mark = label(chart, name, text, UDim2.fromOffset(if name=="PlayerSpawn" then 32 else 20, 18), coord(at.X, at.Z))
		mark.AnchorPoint, mark.ZIndex = Vector2.new(.5,.5), 4
		mark.TextSize, mark.TextColor3, mark.Font = 13, color, Enum.Font.GothamBold
		mark.BackgroundTransparency, mark.BackgroundColor3 = .15, palette.ink
		if text=="" then
			mark.Size,mark.Rotation=UDim2.fromOffset(9,9),45
			mark.BackgroundColor3,mark.BackgroundTransparency=color,0
		else
			round(mark, 3)
		end
		Instrument.edge(mark,color,.62)
		return mark
	end
	local startArea = map:FindFirstChild("Start")
	local spawn = map:FindFirstChild("PlayerSpawn") or (if startArea then startArea:FindFirstChild("PlayerSpawn") else nil)
	if spawn and spawn:IsA("SpawnLocation") then
		local pin = tag("PlayerSpawn", spawn.Position, tx("ui.map.s"), palette.paper)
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
				tag("Arena" .. arena.Name, arena.Position, "", palette.red)
			end
		end
	else
		local trial = map:FindFirstChild("BossArena")
		local floor = if trial then trial:FindFirstChild("ArenaFloor") else nil
		if floor and floor:IsA("BasePart") and unlocked("A") then tag("ArenaA", floor.Position, "", palette.red) end
		local gate = if trial then trial:FindFirstChild("ExpansionBarrier") else nil
		if gate and gate:IsA("Model") then tag("GateA", gate:GetPivot().Position, "A", palette.amber) end
	end
	local marker = box(chart, "Player", UDim2.fromOffset(10, 10), UDim2.fromScale(.5, .5))
	marker.AnchorPoint, marker.ZIndex, marker.BackgroundColor3 = Vector2.new(.5,.5), 5, palette.green
	local cap=marker:FindFirstChildOfClass("UICorner")
	if cap then cap.CornerRadius=UDim.new(.5,0) end
	local line = Instance.new("UIStroke")
	line.Color, line.Thickness, line.Parent = palette.ink, 2, marker
	local ring = box(marker,"Locator",UDim2.fromOffset(20,20),UDim2.fromScale(.5,.5))
	ring.AnchorPoint,ring.BackgroundTransparency=Vector2.new(.5,.5),1
	local rim=ring:FindFirstChildOfClass("UICorner")
	if rim then rim.CornerRadius=UDim.new(.5,0) end
	Instrument.edge(ring,palette.paper,.05)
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
	local detail: Frame
	if sideLegend then
		detail = box(holder,"Legend",UDim2.new(1,-base-20,1,-10),UDim2.fromOffset(base+14,5))
	else
		detail = box(list,"Legend",UDim2.new(1,-8,0,300),UDim2.fromOffset(0,0))
		detail.LayoutOrder = #list:GetChildren()-1
		legendWidth=width
	end
	detail.BackgroundColor3=palette.ink
	local function fitText(node: TextLabel, fontSize: number)
		node.TextScaled,node.TextWrapped=true,true
		local limit=Instance.new("UITextSizeConstraint")
		limit.MinTextSize,limit.MaxTextSize,limit.Parent=11,fontSize,node
	end
	-- Zoom stays beside the chart, ahead of any scrollable district details.
	local toolbar=box(detail,"SurveyTools",UDim2.new(1,-8,0,44),UDim2.fromOffset(4,4))
	local toggle = button(toolbar,"MapZoom",tx(if mapZoom == 1 then "ui.common.zoom.in" else "ui.common.zoom.out") .. "    " .. mapZoom .. "×",UDim2.new(.5,-1,1,0),UDim2.fromScale(.5,0))
	toggle.BackgroundColor3,toggle.TextColor3=palette.amber,palette.ink
	toggle.TextScaled=true
	local zoomLimit=Instance.new("UITextSizeConstraint")
	zoomLimit.MinTextSize,zoomLimit.MaxTextSize,zoomLimit.Parent=11,16,toggle
	toggle.Activated:Connect(zoom)
	local districtTitle=label(toolbar,"Survey",tx("ui.map.district.access"),UDim2.new(.5,-10,1,-6),UDim2.fromOffset(3,3))
	districtTitle.TextXAlignment,districtTitle.Font=Enum.TextXAlignment.Left,Enum.Font.GothamBold
	fitText(districtTitle,17)
	local regions=if formal then {"A","B","C","D"} else {"A"}
	local tall=sideLegend and base>=335
	local perRow=if not tall and legendWidth>=354 then 3 else 2
	local badges=if legendWidth>=354 then 4 else 2
	local badgeHeight=if tall then 52 else 39
	local pitch=math.ceil(#regions/badges)*badgeHeight
	for i,key in regions do
		local access=regionState(key)
		local tint=if access==nil then palette.muted elseif access then palette.green else palette.amber
		local chip=box(detail,"Access"..key,UDim2.new(1/badges,-5,0,badgeHeight-3),
			UDim2.new(((i-1)%badges)/badges,3,0,53+math.floor((i-1)/badges)*badgeHeight))
		chip.BackgroundColor3=palette.control
		local letter=label(chip,"District",key,UDim2.fromOffset(21,badgeHeight-3),UDim2.fromOffset(0,0))
		letter.Font,letter.TextSize,letter.TextColor3=Enum.Font.RobotoMono,18,tint
		local accessLabel=label(chip,"State",if access==nil then "—" elseif access then tx("ui.common.open") else tx("ui.common.locked"),
			UDim2.new(1,-24,1,-4),UDim2.fromOffset(21,2))
		accessLabel.TextColor3=tint
		fitText(accessLabel,14)
	end
	local top=56+pitch
	local band=math.floor(((if sideLegend then base-2 else 300)-top-4)/math.ceil(9/perRow))
	local function keyLine(n: number, name: string, tint: Color3)
		local line=box(detail,"KeyCell",UDim2.new(1/perRow,-6,0,band-3),
			UDim2.new((n%perRow)/perRow,3,0,top+math.floor(n/perRow)*band))
		line.BackgroundColor3=Color3.fromRGB(34,49,45)
		local swatch=box(line,"Swatch",UDim2.fromOffset(9,9),UDim2.new(0,6,.5,-4))
		swatch.BackgroundColor3=tint
		if n==0 then Instrument.edge(swatch,palette.paper,.25)
		elseif n==2 then swatch.Rotation=45 end
		local text=label(line,"Key",tx(name),UDim2.new(1,-23,1,-2),UDim2.fromOffset(20,1))
		text.TextXAlignment=Enum.TextXAlignment.Left
		fitText(text,if tall then 15 else 13)
	end
	keyLine(0,"ui.common.your.position",palette.green)
	keyLine(1,"ui.common.gate",palette.amber)
	keyLine(2,"ui.common.arena",palette.red)
	for i,kind in {"HOUSE","GROCERY","REPAIR_SHOP","WAREHOUSE","MEDICAL","POLICE"} do
		keyLine(i+2,legendText[kind],colors[kind])
	end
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
		dossier(tx("ui.journal.field.archive"), tx("ui.journal.waiting.for.account.records"))
		return
	end
	local width = list.AbsoluteSize.X
	local columns = if width >= 600 then 3 elseif width >= 365 then 2 else 1
	local function entry(parent: Frame, name: string, value: string, size: UDim2, pos: UDim2, tint: Color3, limit: number)
		local caption = label(parent,name,value,size,pos)
		caption.TextColor3,caption.TextXAlignment = tint,Enum.TextXAlignment.Left
		caption.TextScaled,caption.TextWrapped = true,true
		local constraint = Instance.new("UITextSizeConstraint")
		constraint.MinTextSize,constraint.MaxTextSize,constraint.Parent = 12,limit,caption
		return caption
	end
	if achievements then
		local lastMetric = ""
		local strip: Frame? = nil
		local index = 0
		for _, milestone in Journal do
			if lastMetric ~= milestone.metric then
				heading(metricLabel[milestone.metric])
				lastMetric,index = milestone.metric,0
			end
			if index == 0 or not strip then
				strip = box(list,"MilestoneStrip",UDim2.new(1,-6,0,60),UDim2.fromOffset(0,0))
				strip.LayoutOrder,strip.BackgroundTransparency = #list:GetChildren()-1,1
			end
			local target = milestone.targetId
			local args: {[string]: string | number} = {count = milestone.threshold}
			if target then
				args.target = if string.sub(target, 1, 6) == "ENEMY-" then tx("enemy." .. target .. ".name")
					elseif target == "A" or target == "B" then target else contentName(target)
			end
			local attained = journal.milestones[milestone.id]
			local stamp = box(strip,"Milestone",UDim2.new(1/columns,-5,1,0),UDim2.fromScale(index/columns,0))
			index = (index+1)%columns
			-- Empty, punched and unreported seals are separate states. No progress is inferred from lifetime totals.
			local seal = box(stamp,"Seal",UDim2.fromOffset(18,18),UDim2.new(0,10,.5,-9))
			Instrument.edge(seal,if attained then palette.green else palette.muted,.24)
			if attained then
				Instrument.punch(seal,"explore",UDim2.fromScale(.5,.5),17,palette.green)
				stamp.BackgroundColor3 = palette.control
			elseif attained == nil then
				box(seal,"Unknown",UDim2.fromOffset(12,2),UDim2.fromOffset(3,8)).BackgroundColor3 = palette.amber
			end
			entry(stamp,"Condition",tx("achievement." .. milestone.metric,args),UDim2.new(1,-45,1,-6),UDim2.fromOffset(36,3),
				if attained then palette.green else palette.paper,15)
		end
		return
	end

	local short = list.AbsoluteSize.Y < 380
	local band = box(list,"FieldLog",UDim2.new(1,-8,0,if short then 78 else 100),UDim2.fromOffset(0,0))
	band.LayoutOrder = #list:GetChildren()-1
	local best = journal.records.bestCompletedDays
	local current = ClientState.read()
	local function reading(i: number, caption: string, value: string, primary: boolean)
		local card = box(band,"Record",UDim2.new(.5,-2,1,0),UDim2.fromScale(i*.5,0))
		card.BackgroundColor3 = if primary then FieldKit.paper else palette.ink
		if primary then FieldKit.clips(card) end
		local tint = if primary then FieldKit.ink else palette.green
		entry(card,"Subject",tx(caption),UDim2.new(1,-20,.43,-5),UDim2.fromOffset(12,5),tint,15)
		local score = entry(card,"Value",value,UDim2.new(1,-22,.57,-7),UDim2.new(0,11,.43,0),tint,if short then 26 else 34)
		score.Font = Enum.Font.RobotoCondensed
	end
	reading(0,"ui.journal.best.completed.run",if best ~= nil then tx("ui.journal.value.days",{value=best}) else "—",true)
	reading(1,"ui.common.current.run",if current then tx("ui.hud.day.value",{value=current.fullSnapshot.day}) else "—",false)
	local link = button(list,"Milestones",tx("ui.journal.view.milestones"),UDim2.new(1,-8,0,46),UDim2.fromOffset(0,0))
	link.LayoutOrder = #list:GetChildren()-1
	Instrument.keycap(link,"explore",false)
	link.Activated:Connect(function() setPage("Milestones") end)
	heading("ui.common.account.records")
	local fields = {"bestNoDeathDays","lifetimeEnemyKills","lifetimeHarvestUnits","lifetimeFacilitiesPlaced","lifetimeRobotsClaimed","lifetimeActiveSeconds","lifetimeCrafts","lifetimeDeaths","successfulRevives"}
	local motifs = {"explore","attack","harvest","workshop","claim","menu","craft","health","use"}
	local height = if short then 57 else 74
	local rack = box(list,"Totals",UDim2.new(1,-5,0,math.ceil(#fields/columns)*(height+5)-5),UDim2.fromOffset(0,0))
	rack.LayoutOrder,rack.BackgroundTransparency = #list:GetChildren()-1,1
	for i,field in fields do
		local count = journal.records[field]
		local value = if count == nil then "—" elseif field == "lifetimeActiveSeconds" then tx("ui.craft.value.s",{value=count}) else formatNumber(count)
		local cell = box(rack,"Counter",UDim2.new(1/columns,-5,0,height),UDim2.new(((i-1)%columns)/columns,0,0,math.floor((i-1)/columns)*(height+5)))
		Instrument.punch(cell,motifs[i],UDim2.new(0,20,.5,0),21,palette.amber)
		entry(cell,"Metric",tx(metricLabel[field]),UDim2.new(1,-44,.52,-3),UDim2.fromOffset(38,2),palette.muted,14)
		entry(cell,"Value",value,UDim2.new(1,-44,.48,-2),UDim2.new(0,38,.52,0),palette.paper,19).Font = Enum.Font.RobotoMono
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
	local function text(parent: GuiObject, name: string, value: string, size: UDim2, pos: UDim2, tint: Color3, limit: number)
		local caption = label(parent,name,value,size,pos)
		caption.TextColor3,caption.TextWrapped,caption.TextScaled = tint,true,true
		local bounds = Instance.new("UITextSizeConstraint")
		bounds.MinTextSize,bounds.MaxTextSize,bounds.Parent = 12,limit,caption
		return caption
	end
	local narrow = list.AbsoluteSize.X < 470
	local compact = list.AbsoluteSize.Y < 380
	local h = if compact then 213 else 289
	local card = box(list,"SkinPreview",UDim2.new(1,-8,0,if narrow then h+151 else h),UDim2.fromOffset(0,0))
	card.LayoutOrder = #list:GetChildren()-1
	local portrait = box(card,"WardrobePlate",if narrow then UDim2.new(1,0,0,146) else UDim2.new(.39,-4,1,0),UDim2.fromOffset(0,0))
	FieldKit.draft(portrait,true)
	DetailPortrait.bind(portrait,skin,UDim2.new(1,-8,1,-8),UDim2.fromOffset(4,4),artIn)
	local panelRight = box(card,"Fitting",if narrow then UDim2.new(1,0,0,h) else UDim2.new(.61,0,1,0),
		if narrow then UDim2.fromOffset(0,151) else UDim2.fromScale(.39,0))
	panelRight.BackgroundColor3 = FieldKit.paper
	FieldKit.clips(panelRight)
	local themeButton = button(panelRight,"Theme","",UDim2.new(1,-16,0,47),UDim2.fromOffset(8,6))
	themeButton.BackgroundColor3 = FieldKit.rubber
	text(themeButton,"SkinName",tx("skin."..theme..".name"),UDim2.new(1,-42,1,-4),UDim2.fromOffset(8,2),palette.paper,24).Font=Enum.Font.RobotoCondensed
	text(themeButton,"Next","›",UDim2.fromOffset(25,40),UDim2.new(1,-29,0,2),palette.amber,23)
	themeButton.Activated:Connect(function() themeIndex = themeIndex % 3 + 1 redraw() end)
	for i=1,3 do
		local id = string.format("THEME-%02d",i)
		local sample = button(panelRight,"PreviewTheme","",UDim2.new(1/3,-10,1,-165),UDim2.new((i-1)/3,7,0,58))
		sample:SetAttribute("ThemeIndex",i)
		sample.BackgroundColor3 = if i==themeIndex then FieldKit.rubber else palette.control
		if i==themeIndex then
			box(sample,"SelectionLip",UDim2.new(1,-4,0,3),UDim2.new(0,2,1,-4)).BackgroundColor3 = palette.amber
		end
		local previewId = if subject==0 then id else bot.."_"..id
		local art = box(sample,"Swatch",UDim2.fromOffset(44,42),UDim2.fromScale(.5,.46))
		art.AnchorPoint,art.BackgroundTransparency=Vector2.new(.5,.5),1
		if not artIn(art,previewId,UDim2.fromScale(1,1),UDim2.fromOffset(0,0),true) then
			text(art,"ModelStatus",formatNumber(i),UDim2.fromScale(1,1),UDim2.fromOffset(0,0),palette.paper,14)
		end
		sample.Activated:Connect(function() themeIndex = i redraw() end)
	end
	local subjectName = if subject == 0 then tx("ui.common.survivor") else contentName(bot)
	local choose = button(panelRight,"SkinSubject","",UDim2.new(1,-16,0,46),UDim2.new(0,8,1,-102))
	Instrument.punch(choose,"equip",UDim2.new(0,20,.5,0),21,palette.amber)
	text(choose,"Subject",subjectName,UDim2.new(1,-66,1,-4),UDim2.fromOffset(36,2),palette.paper,16)
	text(choose,"Next","›",UDim2.fromOffset(25,40),UDim2.new(1,-29,0,2),palette.amber,23)
	choose.Activated:Connect(function() subject = (subject + 1) % 7 redraw() end)
	local function status(key: string)
		text(panelRight,"Entitlement",tx(key),UDim2.new(1,-16,0,46),UDim2.new(0,8,1,-52),FieldKit.ink,16).Font=Enum.Font.GothamBold
	end
	local skinOffer = if offers then offers[string.format("PASS_SKIN_%02d", themeIndex)] else nil
	if not wardrobe or not skinOffer or skinOffer.owned == nil then status("ui.common.awaiting.entitlements")
	elseif not skinOffer.owned then status("ui.common.not.owned")
	elseif not wardrobe.owned[theme] then status("ui.common.awaiting.entitlements")
	elseif not target then status("ui.common.approach.a.robot.to.equip.its.skin")
	elseif wardrobe.equipped[target] == theme then status("ui.common.equipped")
	elseif wardrobe.canSelect then
		local equip = button(panelRight,"EquipSkin",tx("ui.common.wear.selected.skin"),UDim2.new(1,-16,0,46),UDim2.new(0,8,1,-52))
		equip.BackgroundColor3,equip.TextColor3 = palette.amber,FieldKit.ink
		equip.Activated:Connect(function()
			local live = projection
			if not live or not data or live.runId ~= data.runId or live.sessionNonce ~= data.sessionNonce or world:GetAttribute("Phase") ~= "ACTIVE" then return end
			local rights = live.wardrobe
			if not rights or not rights.canSelect or not rights.owned[theme] then return end
			if subject > 0 and (not live or not live.robot or live.robot.id ~= target or live.robot.definitionId ~= bot) then return end
			requests.send("Skin.Select", { targetKind = if subject == 0 then "PLAYER" else "ROBOT", targetId = if subject > 0 then target else nil, themeId = theme })
		end)
	else status("ui.common.owned") end
	heading("ui.common.capacity.upgrades")
	local offersRack = box(list,"SupplyPasses",UDim2.new(1,-8,0,if narrow then 136 else 66),UDim2.fromOffset(0,0))
	offersRack.LayoutOrder,offersRack.BackgroundTransparency = #list:GetChildren()-1,1
	for i,key in {"PASS_INV_06","PASS_STORAGE_12"} do
		local pass = box(offersRack,"Capacity",UDim2.new(if narrow then 1 else .5,-4,0,64),
			if narrow then UDim2.fromOffset(0,(i-1)*68) else UDim2.fromScale((i-1)*.5,0))
		artIn(pass,if i==1 then "BAG-01" else "FAC-14",UDim2.fromOffset(44,44),UDim2.fromOffset(5,10))
		text(pass,"Caption",tx(if i==1 then "ui.common.bag.slots.6" else "ui.common.storage.slots.12"),
			UDim2.new(1,-60,0,32),UDim2.fromOffset(54,1),palette.paper,15).TextXAlignment = Enum.TextXAlignment.Left
		text(pass,"Owned",offerText(key),UDim2.new(1,-60,0,27),UDim2.fromOffset(54,33),palette.green,14).TextXAlignment = Enum.TextXAlignment.Left
	end
	row(if offers then tx("ui.shop.sales.unavailable") else tx("ui.shop.waiting.for.offer.and.ownership"), nil, nil)
	row(tx("ui.common.view.revive.options.after.a.run.ends"), nil, nil)
end

local choosingLanguage = false
local function settingsPage(redraw: () -> ())
	local preference = playerGui:GetAttribute("Content05Language")
	local languageName = if type(preference) == "string" then Localization.names[preference] else nil
	local language = changeRow("Language",tx("ui.common.language"),languageName or tx("ui.settings.auto"),function()
		choosingLanguage = not choosingLanguage
		list.CanvasPosition = Vector2.zero
		redraw()
	end)
	local width = list.AbsoluteSize.X
	if choosingLanguage then
		local selected = if languageName then preference else "auto"
		local columns = math.clamp(math.floor((width-8)/136),1,5)
		for index = 1, #Localization.order, columns do
			local group = box(list,"Languages",UDim2.new(1,-8,0,46),UDim2.fromOffset(0,0))
			group.LayoutOrder,group.BackgroundTransparency = #list:GetChildren()-1,1
			for column = 0, columns-1 do
				local choice = Localization.order[index + column]
				if not choice then break end
				local name = Localization.names[choice] or tx("ui.settings.auto")
				local option = button(group,"Language_"..choice,name,UDim2.new(1/columns,-5,1,0),UDim2.fromScale(column/columns,0))
				option.TextWrapped,option.TextScaled = true,true
				local size = Instance.new("UITextSizeConstraint")
				size.MinTextSize,size.MaxTextSize,size.Parent = 12,15,option
				if choice == selected then
					option.BackgroundColor3,option.TextColor3 = palette.amber,palette.ink
					local latch = box(option,"SelectionLip",UDim2.new(1,-14,0,2),UDim2.new(0,7,1,-5))
					latch.BackgroundColor3 = palette.ink
				end
				option.Activated:Connect(function()
					choosingLanguage = false
					list.CanvasPosition = Vector2.zero
					if choice == preference then redraw() else playerGui:SetAttribute("Content05Language", choice) end
				end)
			end
		end
		return
	end
	local levels = {"Auto","Low","Medium","High"}
	local labels = { Auto = "ui.common.auto", Low = "ui.common.low", Medium = "ui.common.medium", High = "ui.common.high" }
	local quality = playerGui:GetAttribute("Content05Quality")
	local graphics = changeRow("Quality",tx("ui.common.graphics.quality"),tx(labels[quality] or "ui.common.auto"),function()
		playerGui:SetAttribute("Content05Quality", levels[(table.find(levels, quality) or 0) % #levels + 1])
		redraw()
	end)
	if width >= 585 then
		local pair = box(list,"Selectors",UDim2.new(1,-8,0,52),UDim2.fromOffset(0,0))
		pair.BackgroundTransparency,pair.LayoutOrder = 1,language.LayoutOrder
		for index,control in {language,graphics} do
			control.Size,control.Position = UDim2.new(.5,-4,1,0),UDim2.new((index-1)*.5,(index-1)*4,0,0)
			control.Parent = pair
		end
	end
	for _, preference in { {"MasterVolume","ui.common.master.volume"}, {"EffectsVolume","ui.common.effects"}, {"AmbientVolume","ui.common.ambience"} } do
		local attribute = "Content05" .. preference[1]
		local value = math.round((playerGui:GetAttribute(attribute) or 1) * 100)
		local card = box(list,preference[1],UDim2.new(1,-8,0,if list.AbsoluteSize.Y<300 then 52 else 66),UDim2.fromOffset(0,0))
		card.LayoutOrder = #list:GetChildren()-1
		Instrument.chassis(card)
		local text = label(card,"Caption",tx(preference[2]),UDim2.new(1,-175,1,-18),UDim2.fromOffset(14,3))
		text.TextXAlignment,text.TextWrapped,text.TextScaled = Enum.TextXAlignment.Left,true,true
		local size = Instance.new("UITextSizeConstraint")
		size.MinTextSize,size.MaxTextSize,size.Parent = 12,16,text
		local display = label(card,"Value",formatNumber(value).."%",UDim2.fromOffset(52,26),UDim2.new(1,-162,.5,-16))
		display.Font,display.TextColor3 = Enum.Font.RobotoMono,palette.green
		local track = box(card,"Level",UDim2.new(1,-124,0,5),UDim2.new(0,14,1,-13))
		local fill = box(track,"Fill",UDim2.fromScale(math.clamp(value/100,0,1),1),UDim2.fromOffset(0,0))
		fill.BackgroundColor3 = if preference[1]=="MasterVolume" then palette.amber else palette.green
		for i, delta in {-10, 10} do
			local adjust = button(card, if delta < 0 then "Lower" else "Raise", if delta < 0 then "−" else "+", UDim2.fromOffset(44,44), UDim2.new(1,-101+(i-1)*50,.5,-22))
			adjust.TextSize = 22
			adjust.TextColor3 = if value+delta<0 or value+delta>100 then palette.muted else palette.amber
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
	local Board = {circuits=Layout.circuits, chargeFraction=Layout.chargeFraction}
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
		mark.AnchorPoint, mark.Position = Vector2.new(.5,.5),UDim2.fromScale(.5,.5)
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

	-- Stamped chassis, recessed glass and mechanical links share one light direction.
	local steelTop = Color3.fromRGB(91,103,98)
	local steelBottom = Color3.fromRGB(39,48,48)
	local glass = Color3.fromRGB(16,27,29)
	local ivory = Color3.fromRGB(240,235,214)
	local copper = Color3.fromRGB(214,158,79)
	Board.glass,Board.ivory,Board.copper=glass,ivory,copper

	function Board.rail(parent: GuiObject, name: string, size: UDim2, pos: UDim2, color: Color3): Frame
		local rail=Instance.new("Frame")
		rail.Name,rail.BorderSizePixel=name,0
		rail.Size,rail.Position,rail.BackgroundColor3,rail.Parent=size,pos,color,parent
		return rail
	end
	function Board.finish(panel: GuiObject, upper: Color3?, lower: Color3?)
		panel.BackgroundColor3=Color3.new(1,1,1)
		local material=Instance.new("UIGradient")
		material.Color=ColorSequence.new(upper or steelTop,lower or steelBottom)
		material.Rotation,material.Parent=103,panel
	end
	function Board.socket(parent: GuiObject, color: Color3, kind: string): Frame
		local socket=Board.rail(parent,"Actuator",UDim2.fromOffset(28,28),UDim2.new(0,5,.5,-14),glass)
		round(socket,if kind=="stop" or kind=="cancel" then 3 else 14)
		Instrument.edge(socket,color,.3)
		-- Slight bevel makes the symbol remain visible against both brass and steel.
		Board.finish(socket,Color3.fromRGB(51,60,61),Color3.fromRGB(18,27,29))
		return socket
	end
	function Board.counter(parent: GuiObject, caption: string, reading: string, position: UDim2, size: UDim2, accent: Color3)
		local well=Board.readout(parent,"Register",glass,9)
		well.Size,well.Position=size,position
		Board.line(well,caption,13,palette.muted)
		local digits=Board.line(well,reading,20,accent,true)
		digits.Font=Enum.Font.RobotoMono
		return well
	end
	function Board.lamp(parent: GuiObject, name: string, color: Color3)
		local rim=Board.rail(parent,name,UDim2.fromOffset(10,10),UDim2.new(1,-16,0,5),glass)
		round(rim,5)
		local lamp=Board.rail(rim,"Signal",UDim2.fromOffset(6,6),UDim2.fromOffset(2,2),color)
		round(lamp,3)
	end
	function Board.chargeGauge(parent: GuiObject, fraction: number)
		local rail=Board.rail(parent,"CellLevel",UDim2.new(1,-14,0,5),UDim2.new(0,7,1,-8),glass)
		local fill=Board.rail(rail,"StoredEnergy",UDim2.fromScale(fraction,1),UDim2.fromOffset(0,0),palette.green)
		fill:SetAttribute("Fraction",fraction)
		for i=1,5 do
			Board.rail(rail,"Separator",UDim2.fromOffset(2,5),UDim2.fromScale(i/6,0),steelBottom)
		end
	end

	return table.freeze(Board)
end)()
local function instrument(parent: GuiObject, definitionId: string?, name: string, readings: {string}, selected: boolean?): Frame
	local portrait = if selected then (if gui.AbsoluteSize.Y<480 then 66 else 102) else 38
	local card = box(parent, "Instrument", UDim2.new(1,-8,0,portrait+12), UDim2.fromOffset(0,0))
	card.LayoutOrder, card.BackgroundColor3 = #parent:GetChildren()-1, FieldSwitchboard.glass
	card.AutomaticSize = Enum.AutomaticSize.Y
	local photo = box(card, "Portrait", UDim2.fromOffset(portrait,portrait), UDim2.fromOffset(5,5))
	FieldSwitchboard.finish(photo,Color3.fromRGB(108,121,113),Color3.fromRGB(43,57,54))
	FieldSwitchboard.rail(photo,"BedLip",UDim2.new(1,0,0,1),UDim2.new(0,0,1,-1),palette.muted)
	if definitionId then
		local size = UDim2.fromOffset(portrait-4,portrait-4)
		if selected then
			DetailPortrait.bind(photo,definitionId,size,UDim2.fromOffset(2,2),artIn)
		else
			artIn(photo,definitionId,size,UDim2.fromOffset(2,2))
		end
	else
		Instrument.punch(photo,"explore",UDim2.fromScale(.5,.5),18,palette.paper)
	end
	if selected then
		-- Fiducials stay on the inspection glass, outside the portrait's silhouette.
		for _,right in {false,true} do
			local x=if right then UDim.new(1,-13) else UDim.new(0,3)
			FieldSwitchboard.rail(photo,"Sight",UDim2.fromOffset(10,1),UDim2.new(x,UDim.new(0,3)),palette.paper)
			FieldSwitchboard.rail(photo,"Sight",UDim2.fromOffset(1,7),UDim2.new(if right then UDim.new(1,-4) else x,UDim.new(0,3)),palette.paper)
		end
	end
	local face = FieldSwitchboard.readout(card,"Telemetry",FieldSwitchboard.glass,5)
	face.Size = UDim2.new(1,-portrait-(if selected then 27 else 14),0,0)
	face.Position = UDim2.fromOffset(portrait+8,0)
	FieldSwitchboard.line(face,name,if selected then 21 else 15,palette.paper,true)
	for _, reading in readings do FieldSwitchboard.line(face,reading,14,FieldSwitchboard.ivory) end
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
		local control = button(list,key,caption,UDim2.fromOffset(152,46),UDim2.fromOffset(0,0))
		control.AutomaticSize,control.AutoButtonColor = Enum.AutomaticSize.Y,false
		-- Keep the native button's full accessible label. Its visible legend measures
		-- independently of the socket and the child's strokes, including wrapped scripts.
		control.TextTransparency=1
		local color = if primary then FieldSwitchboard.ivory else FieldSwitchboard.copper
		local upper = if primary then Color3.fromRGB(223,164,83) else Color3.fromRGB(83,97,95)
		local lower = if primary then Color3.fromRGB(153,105,56) else Color3.fromRGB(49,60,60)
		FieldSwitchboard.finish(control,upper,lower)
		local kind = glyph or "explore"
		local socket = FieldSwitchboard.socket(control,color,kind)
		if kind:match("^MAT%-") then
			artIn(socket,kind,UDim2.fromOffset(26,26),UDim2.fromOffset(1,1))
		elseif not FieldSwitchboard.mark(socket,kind,color) then
			Instrument.punch(socket,kind,UDim2.fromScale(.5,.5),19,color)
		end
		local tread = FieldSwitchboard.rail(control,"Travel",UDim2.new(1,-12,0,1),UDim2.new(0,6,1,-3),palette.ink)
		local text = label(control,"Legend",caption,UDim2.new(1,-44,0,36),UDim2.fromOffset(38,5))
		text.AutomaticSize,text.TextWrapped=Enum.AutomaticSize.Y,true
		text.TextColor3=if primary then palette.ink else FieldSwitchboard.ivory
		text.Font,text.TextSize,text.TextXAlignment=Enum.Font.GothamBold,14,Enum.TextXAlignment.Left
		if key=="Harvest" then
			-- The complete resource name can need a third line at phone width.
			text.Size=UDim2.new(1,-44,0,46)
		end
		control:GetPropertyChangedSignal("GuiState"):Connect(function()
			local pressed = control.GuiState==Enum.GuiState.Press
			text.Position=UDim2.fromOffset(38,if pressed then 6 else 5)
			tread.BackgroundColor3=if pressed then palette.amber else palette.ink
		end)
		control.Activated:Connect(callback)
		append(control)
	end
end

-- Public display labels are chosen independently from the IDs sent with commands.
local function storageLabel(s: Collection.Storage, options: {Collection.Storage}): string
	local name = if s.definitionId then contentName(s.definitionId) else tr(s.name)
	if #options==1 then return name end
	for index,entry in options do
		if entry.id==s.id then return name .. "  ·  " .. formatNumber(index) end
	end
	return name
end
local function chargerName(data: View, stationId: string): string
	local power=data.power
	if power then
		for _,meter in power.meters do
			if meter.facilityId==stationId then
				local index,count=0,0
				for _,other in power.meters do
					if other.definitionId==meter.definitionId then
						count+=1
						if other.facilityId<=stationId then index+=1 end
					end
				end
				local name=contentName(meter.definitionId)
				return if count>1 then name .. "  ·  " .. formatNumber(index) else name
			end
		end
	end
	return tx("ui.power.robot.charger")
end
local function powerReadings(data: View)
	local supply = data.power
	if not supply then
		inactiveTerminal("ui.power.notMetered","health")
		return
	end
	local function rateText(amount: number): string
		local rate = WorkshopTelemetry.perMinute(amount, supply.windowStartMs, supply.windowEndMs)
		return if rate then tx("ui.power.value.e.min", {value=rate}) else tx("ui.power.notMetered")
	end
	local subtotals: {[string]: WorkshopTelemetry.Grid} = {}
	for _, total in WorkshopTelemetry.subtotals(supply.meters) do subtotals[total.id] = total end
	local circuits = FieldSwitchboard.circuits(supply.meters)
	local gridCount=0
	for _,circuit in circuits do
		if circuit.id then gridCount+=1 end
	end
	for index, circuit in circuits do
		-- Only endpoints with the same published battery share a conductor.
		local id = circuit.id
		if id then
			local subtotal = subtotals[id]
			local header = box(list,"CircuitBus",UDim2.new(1,-8,0,56),UDim2.fromOffset(0,0))
			header.LayoutOrder,header.AutomaticSize=#list:GetChildren()-1,Enum.AutomaticSize.Y
			FieldSwitchboard.finish(header)
			local plaque=FieldSwitchboard.readout(header,"BusIdentity",FieldSwitchboard.glass,10)
			plaque.Size,plaque.Position=UDim2.new(.35,-8,0,48),UDim2.fromOffset(4,4)
			FieldSwitchboard.line(plaque,tx("ui.power.battery") .. "  ·  " .. formatNumber(index) .. (if gridCount>1 then " / "..formatNumber(gridCount) else ""),15,FieldSwitchboard.ivory,true)
			FieldSwitchboard.line(plaque,tx("ui.power.partial"),13,palette.muted)
			local function rateWindow(x: number, key: string, value: number?, accent: Color3)
				local reading=if value~=nil then rateText(value) else tx("ui.power.notMetered")
				FieldSwitchboard.counter(header,tx(key),reading,UDim2.new(x,1,0,4),UDim2.new(.325,-6,0,48),accent)
			end
			rateWindow(.35,"ui.power.actual.output",if subtotal then subtotal.generatedE else nil,palette.green)
			rateWindow(.675,"ui.power.actual.draw",if subtotal then subtotal.consumedE else nil,FieldSwitchboard.copper)
		end
		local add = FieldSwitchboard.rack(list,if id then "CircuitEndpoints" else "UnlinkedMeter",202,3)
		local names: {[string]: number} = {}
		local duplicates: {[string]: number} = {}
		for _,meter in circuit.meters do duplicates[meter.definitionId]=(duplicates[meter.definitionId] or 0)+1 end
		for _, meter in circuit.meters do
			local values = {}
			if meter.generatedE ~= nil then table.insert(values, tx("ui.power.actual.output") .. "  " .. rateText(meter.generatedE)) end
			if meter.storedE ~= nil then
				table.insert(values, if meter.capacityE then tx("ui.power.value.value2.e", {value=meter.storedE, value2=meter.capacityE})
					else tx("ui.power.value.e", {value=meter.storedE}))
			end
			if meter.consumedE ~= nil then table.insert(values, tx("ui.power.actual.draw") .. "  " .. rateText(meter.consumedE)) end
			local state = meter.generationStatus or meter.chargerSupply
			if state and WorkshopTelemetry.meterKey[state] then table.insert(values,tx(WorkshopTelemetry.meterKey[state])) end
			if #values == 0 then table.insert(values,tx("ui.power.notMetered")) end
			local key=meter.definitionId
			names[key]=(names[key] or 0)+1
			local title=contentName(key)
			if duplicates[key]>1 then title ..= "  ·  " .. formatNumber(names[key]) end
			local card = instrument(list,key,title,values)
			if id then
				local conductor=FieldSwitchboard.rail(card,"BusTap",UDim2.new(1,0,0,2),UDim2.fromOffset(0,0),FieldSwitchboard.copper)
				FieldSwitchboard.rail(conductor,"Terminal",UDim2.fromOffset(3,7),UDim2.fromOffset(22,0),FieldSwitchboard.copper)
			end
			local fraction=FieldSwitchboard.chargeFraction(meter.storedE,meter.capacityE)
			if fraction then
				card.Size=UDim2.new(1,-8,0,66)
				FieldSwitchboard.chargeGauge(card,fraction)
			end
			add(card)
		end
	end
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
		local append = FieldSwitchboard.rack(list,"Destinations",224,3)
		for _, destination in options.storages do
			local selected = destination.id == collectSelection.storage
			local key = button(list,"ChooseStorage","",UDim2.fromOffset(224,60),UDim2.fromOffset(0,0))
			local accent = if selected then palette.amber else palette.muted
			FieldSwitchboard.finish(key)
			FieldSwitchboard.rail(key,"Selection",UDim2.new(0,4,1,-8),UDim2.fromOffset(2,4),accent)
			local well = box(key,"Bin",UDim2.fromOffset(45,45),UDim2.new(0,10,.5,-22))
			if not destination.definitionId or not artIn(well,destination.definitionId,UDim2.fromScale(1,1),UDim2.fromOffset(0,0)) then
				Instrument.punch(well,"claim",UDim2.fromScale(.5,.5),22,accent)
			end
			local caption = label(key,"Caption",storageLabel(destination,options.storages),UDim2.new(1,-70,1,-8),UDim2.fromOffset(61,4))
			caption.TextWrapped,caption.TextScaled,caption.TextXAlignment = true,true,Enum.TextXAlignment.Left
			caption.Font,caption.TextColor3 = Enum.Font.GothamBold,if selected then palette.amber else palette.paper
			local limit = Instance.new("UITextSizeConstraint")
			limit.MinTextSize,limit.MaxTextSize,limit.Parent = 12,17,caption
			append(key)
			key.Activated:Connect(function()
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
	local producerKey = changeRow("Producer", tx("ui.common.producer.type"), if producer then contentName(producer.definitionId) else "—", function()
		local nextEntry = nextChoice(options.producers, function(p) return p.definitionId == collectSelection.producer end)
		collectSelection.producer = if nextEntry then nextEntry.definitionId else nil
		Collection.normalize(options, collectSelection)
		redraw()
	end)
	local outputKey = changeRow("Output", tx("ui.common.output.item"), if collectSelection.output then contentName(collectSelection.output) else "—", function()
		if producer then collectSelection.output = nextChoice(producer.outputs, function(id) return id == collectSelection.output end) end
		redraw()
	end)
	local storageName = "—"
	local storageArt: string? = nil
	for _, s in options.storages do
		if s.id == collectSelection.storage then storageName,storageArt = storageLabel(s,options.storages),s.definitionId end
	end
	local storageKey = changeRow("Storage", tx("ui.robot.storage"), storageName, function() setPage("Destination") end)
	if list.AbsoluteSize.X>=540 then
		local route = box(list,"Route",UDim2.new(1,-8,0,if list.AbsoluteSize.Y<300 then 104 else 128),UDim2.fromOffset(0,0))
		route.BackgroundTransparency,route.LayoutOrder = 1,producerKey.LayoutOrder
		local images: {string?} = {if producer then producer.definitionId else nil,collectSelection.output,storageArt}
		for i,key in {producerKey,outputKey,storageKey} do
			local channel = (i-1)/3
			key.Size,key.Position = UDim2.new(1/3,-8,1,0),UDim2.fromScale(channel,0)
			key.Parent = route
			FieldSwitchboard.finish(key)
			local caption = key:FindFirstChild("Caption") :: TextLabel
			local well = key:FindFirstChild("Readout") :: Frame
			caption.Size,caption.Position = UDim2.new(1,-65,0,47),UDim2.fromOffset(54,3)
			well.Size,well.Position = UDim2.new(1,-10,1,-57),UDim2.fromOffset(5,52)
			local id = images[i]
			if not id or not artIn(key,id,UDim2.fromOffset(43,43),UDim2.fromOffset(5,5)) then
				Instrument.punch(key,if i==1 then "workshop" elseif i==2 then "assign" else "claim",UDim2.fromOffset(26,26),23,palette.amber)
			end
			if i<3 then
				FieldSwitchboard.rail(route,"Bus",UDim2.fromOffset(8,3),UDim2.new(i/3,-8,.5,-1),palette.amber)
			end
		end
	end
	if Collection.payload(authority, collectSelection, robotId) then
		local apply = switchKeys("RouteControl",1)
		apply(tx("ui.common.apply.collection.route"), "ApplyCollect", function()
			local live = projection
			if not live or not live.robot or live.robot.id ~= robotId then return end
			local payload = Collection.payload(live.collectOptions, collectSelection, robotId)
			if payload then requests.send("Robot.Configure", table.clone(payload) :: ClientCommands.Payload) end
		end,"run",true)
	elseif options.enabled then row(tx(if robotId then "ui.common.awaiting.storage" else "ui.common.no.eligible.worker.nearby"), nil, nil) end
	if authority and authority.enabled and robotId and collectSelection.storage then
		local destination = collectSelection.storage
		local harvest = switchKeys("HarvestRoutes",4)
		for _, resource in {"MAT-01", "MAT-02", "MAT-03", "MAT-04"} do
			harvest(tx("ui.common.harvest.deliver.target", {target=contentName(resource)}), "Harvest", function()
				requests.send("Robot.Configure", {robotId=robotId, mode="HARVEST", resourceId=resource, storageId=destination})
			end,resource)
		end
	end
end
local function menuButton(key: Sheet, caption: string, motif: string?)
	local tile = button(list, key, "", UDim2.fromOffset(0,0), UDim2.fromOffset(0,0))
	tile.LayoutOrder = #list:GetChildren() - 1
	FieldSwitchboard.finish(tile,Color3.fromRGB(69,84,77),Color3.fromRGB(34,46,43))
	local bed = box(tile,"Recess",UDim2.fromOffset(43,43),UDim2.new(0,6,.5,-21))
	local lip = FieldSwitchboard.rail(tile,"Latch",UDim2.fromOffset(23,2),UDim2.new(0,16,1,-3),palette.muted)
	local decorated = motif ~= nil and artIn(bed, motif, UDim2.fromScale(1,1), UDim2.fromOffset(0,0))
	if not decorated then
		local icon = Instance.new("Frame")
		icon.Name, icon.BackgroundTransparency = "Symbol", 1
		icon.Size, icon.Position, icon.Parent = UDim2.fromOffset(34,34), UDim2.fromOffset(4,4), bed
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
	local name = label(tile,"Caption",tx(caption),UDim2.new(1,-78,1,-7),UDim2.fromOffset(56,3))
	name.TextWrapped,name.TextScaled,name.TextXAlignment = true,true,Enum.TextXAlignment.Left
	name.Font = Enum.Font.GothamBold
	local size = Instance.new("UITextSizeConstraint")
	size.MinTextSize,size.MaxTextSize,size.Parent = 12,17,name
	for _,side in {-1,1} do
		local arrow=FieldSwitchboard.rail(tile,"Open",UDim2.fromOffset(9,2),UDim2.new(1,-17,.5,side*3-1),palette.amber)
		arrow.Rotation=-side*45
	end
	tile:GetPropertyChangedSignal("GuiState"):Connect(function()
		local pressed = tile.GuiState == Enum.GuiState.Press
		bed.Position = UDim2.new(0,6,.5,if pressed then -20 else -21)
		lip.BackgroundColor3 = if pressed or tile.GuiState == Enum.GuiState.Hover then palette.amber else palette.muted
	end)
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
		local frame=box(parent,"PackCapacity",UDim2.new(1,-5,0,32),UDim2.fromOffset(0,0))
		frame.LayoutOrder,frame.BackgroundColor3=#parent:GetChildren()-1,FieldKit.rubber
		artIn(frame,"BAG-01",UDim2.fromOffset(25,25),UDim2.fromOffset(4,2))
		local caption=label(frame,"PackLoad",tx("ui.common.carried.items"),UDim2.new(.69,-36,1,-5),UDim2.fromOffset(32,1))
		caption.TextWrapped,caption.TextXAlignment,caption.Font=true,Enum.TextXAlignment.Left,Enum.Font.RobotoCondensed
		caption.TextSize=18
		local count=label(frame,"Count",formatNumber(used).." / "..formatNumber(capacity),
			UDim2.new(.31,-7,1,-5),UDim2.fromScale(.69,0))
		count.Font,count.TextSize,count.TextXAlignment=Enum.Font.RobotoMono,15,Enum.TextXAlignment.Right
		count.TextColor3=if used>=capacity then FieldKit.brass else FieldKit.mint
		local ratio=EquipmentSheetModel.ratio(used,capacity)
		if ratio then
			local rail=box(frame,"SlotCapacity",UDim2.new(1,-8,0,2),UDim2.new(0,4,1,-3))
			rail.BackgroundColor3=FieldKit.rim
			local fill=box(rail,"Occupied",UDim2.fromScale(ratio,1),UDim2.fromOffset(0,0))
			fill.BackgroundColor3=count.TextColor3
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
			Instrument.keycap(key,glyph,not compact)
			key.Activated:Connect(onPress)
			fit()
		end
	end

	function FieldSheets.worn(parent: ScrollingFrame, data: View, selected: string?, selectItem: (string)->(), nameOf: (Projection.Item)->string)
		local docked=parent.AbsoluteSize.X>=440
		local rowHeight=if docked and gui.AbsoluteSize.Y<440 then 44 elseif gui.AbsoluteSize.Y>=520 then 64 else 52
		local rack=box(parent,"WornSlots",UDim2.new(1,-5,0,if docked then rowHeight*3+4 else 78),UDim2.fromOffset(0,0))
		rack.LayoutOrder,rack.BackgroundColor3=#parent:GetChildren()-1,FieldKit.rubber
		local specs={{"ARMOR","ui.bag.armor"},{"SHOE","ui.bag.footwear"},{"BAG","ui.common.bag"}}
		for i,spec in specs do
			local worn: Projection.Item?=nil
			for _,item in data.equipped do if item.equipSlot==spec[1] then worn=item break end end
			local socket=Instance.new("TextButton")
			socket.Name,socket.Text,socket.AutoButtonColor="Worn"..spec[1],"",worn~=nil
			socket:SetAttribute("EquipSlot",spec[1])
			socket:SetAttribute("Occupied",worn~=nil)
			socket.BackgroundTransparency,socket.BorderSizePixel=1,0
			socket.Size=if docked then UDim2.new(1,0,0,rowHeight) else UDim2.new(1/3,-3,1,0)
			socket.Position=if docked then UDim2.fromOffset(0,(i-1)*(rowHeight+2)) else UDim2.fromScale((i-1)/3,0)
			socket.Parent=rack
			local aperture=box(socket,"EquipmentSocket",if docked then UDim2.fromOffset(36,36) else UDim2.new(1,-9,0,37),
				if docked then UDim2.new(0,4,.5,-18) else UDim2.fromOffset(4,3))
			FieldKit.socket(aperture,worn~=nil and worn.id==selected)
			local id=if worn then Projection.itemContentId(worn) else nil
			if id then
				artIn(aperture,id,UDim2.new(1,-2,1,-2),UDim2.fromOffset(1,1))
			else
				local dash=label(aperture,"Vacancy","–",UDim2.fromScale(1,1),UDim2.fromOffset(0,0))
				dash.TextColor3=FieldKit.rim
			end
			local tag=label(socket,"SlotLabel",if worn then nameOf(worn) else tx(spec[2]),
				if docked then UDim2.new(1,-48,1,-2) else UDim2.new(1,-5,0,36),
				if docked then UDim2.fromOffset(45,1) else UDim2.fromOffset(3,42))
			tag.TextWrapped,tag.TextScaled,tag.TextXAlignment=true,true,Enum.TextXAlignment.Left
			tag.TextColor3=if worn then palette.paper else palette.muted
			local bounds=Instance.new("UITextSizeConstraint")
			bounds.MinTextSize,bounds.MaxTextSize,bounds.Parent=12,15,tag
			if worn then
				local itemId=worn.id
				socket:SetAttribute("ItemId",itemId)
				socket.Activated:Connect(function() selectItem(itemId) end)
			else
				socket.Selectable=false
			end
		end
	end

	function FieldSheets.belt(parent: ScrollingFrame,data: View)
		local stacked=gui.AbsoluteSize.X>=780 and gui.AbsoluteSize.Y>=480
		local belt=box(parent,"QuickslotBelt",UDim2.new(1,-6,0,if stacked then 115 else 37),UDim2.fromOffset(0,0))
		belt.LayoutOrder,belt.BackgroundTransparency=#parent:GetChildren()-1,1
		local current=ClientState.read()
		local selected=if current and current.runId==data.runId and current.sessionNonce==data.sessionNonce then current.fullSnapshot.selectedSlot else nil
		local byId: {[string]: Projection.Item}={}
		for _,item in data.items do byId[item.id]=item end
		for _,item in data.equipped do byId[item.id]=item end
		for i=1,5 do
			local size=if stacked then UDim2.new(1/3,-5,0,54) else UDim2.new(.2,-3,1,0)
			local pos=if stacked then UDim2.new(((i-1)%3)/3,0,0,if i>3 then 60 else 0) else UDim2.fromScale((i-1)*.2,0)
			local socket=box(belt,"AssignedSlot",size,pos)
			socket:SetAttribute("SlotIndex",i)
			FieldKit.socket(socket,i==selected)
			local instanceId=data.quickslots[i]
			local item=if instanceId then byId[instanceId] else nil
			local id=if item then Projection.itemContentId(item) else nil
			if id then artIn(socket,id,UDim2.new(1,-4,1,-7),UDim2.fromOffset(2,4)) end
			local tag=label(socket,"Number",formatNumber(i),UDim2.fromOffset(12,14),UDim2.fromOffset(0,0))
			tag.Font,tag.TextSize,tag.ZIndex=Enum.Font.RobotoMono,11,socket.ZIndex+2
		end
	end

	function FieldSheets.summary(parent: ScrollingFrame,item: Projection.Item,inspect: ()->())
		local strip=button(parent,"InspectItem","",UDim2.new(1,-5,0,48),UDim2.fromOffset(0,0))
		strip.LayoutOrder,strip.BackgroundColor3=#parent:GetChildren()-1,FieldKit.rubber
		local id=Projection.itemContentId(item)
		if id then artIn(strip,id,UDim2.fromOffset(40,40),UDim2.fromOffset(5,4)) end
		local title=label(strip,"SelectedName",publicContentName(id or tr(item.name),tr(item.name)),
			UDim2.new(.66,-50,1,-4),UDim2.fromOffset(49,2))
		title.Font,title.TextWrapped,title.TextSize,title.TextXAlignment=Enum.Font.RobotoCondensed,true,18,Enum.TextXAlignment.Left
		local open=label(strip,"Inspect",tx("ui.hud.inspect").."  ›",UDim2.new(.34,-5,1,-4),UDim2.new(.66,0,0,2))
		open.TextWrapped,open.TextColor3,open.Font=true,FieldKit.brass,Enum.Font.GothamBold
		strip.Activated:Connect(inspect)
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
			if page~="Bag" then
				local columns=math.clamp(math.floor((width+5)/65),1,8)
				grid.CellSize=UDim2.new(1/columns,-5,0,math.clamp(math.floor((width+5)/columns)-5,48,76))
				return
			end
			local wide=gui.AbsoluteSize.X>=780 and gui.AbsoluteSize.Y>=440
			local columns=math.clamp(math.floor((width+5)/58),1,if wide then 4 else 6)
			grid.FillDirectionMaxCells=columns
			local cellWidth=math.floor((width-5*(columns-1))/columns)
			local side=math.clamp(cellWidth,48,if gui.AbsoluteSize.Y<440 then 69 else 84)
			grid.CellSize=UDim2.fromOffset(cellWidth,side)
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
				if page=="Bag" then
					empty.BackgroundTransparency=.15
					FieldKit.socket(empty,false)
					local dash=label(empty,"Vacancy","–",UDim2.fromScale(1,1),UDim2.fromOffset(0,0))
					dash.TextColor3,dash.TextSize=FieldKit.rim,16
				end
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
			if page=="Bag" then
				tile.BackgroundColor3=FieldKit.rubber
				if selected==item.id then
					local toe=box(tile,"SelectionLip",UDim2.new(1,-3,0,3),UDim2.new(0,2,1,-3))
					toe.BackgroundColor3=FieldKit.brass
				end
			end
			local id = Projection.itemContentId(item)
			if not id or not artIn(tile,id,UDim2.new(1,-8,1,-8),UDim2.fromOffset(4,1)) then
				tile.Text, tile.TextSize, tile.TextWrapped = nameOf(item), 14, true
				tile.TextColor3 = Color3.fromRGB(239,237,218)
			end
			if selected == item.id then
				-- A corner registration mark stays legible even when font fallback lacks arrow glyphs.
				local tab=box(tile,"Selected",UDim2.fromOffset(12,3),UDim2.fromOffset(3,3))
				local edge=box(tab,"Notch",UDim2.fromOffset(3,12),UDim2.fromOffset(0,0))
				tab.BackgroundColor3,edge.BackgroundColor3=amber,amber
				tab.ZIndex,edge.ZIndex=tile.ZIndex+2,tile.ZIndex+2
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
			count.Visible = item.quantity~=1 or page~="Bag"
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
		local dockWidth = if inspect then math.clamp(math.floor(parent.AbsoluteSize.X*.20),136,182)
			else math.clamp(math.floor(parent.AbsoluteSize.X*.26),126,192)
		local function section(name: string, width: UDim, x: UDim): Frame
			local pane = box(spread,name,UDim2.new(width,UDim.new()),UDim2.new(x,UDim.new()))
			pane.AutomaticSize,pane.BackgroundTransparency = Enum.AutomaticSize.Y,1
			column(pane,5)
			return pane
		end
		local dock = section("LoadoutDock",UDim.new(0,dockWidth),UDim.new())
		local fraction = if inspect then .57 else 1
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
			if rail and rail:IsA("Frame") and rail:GetAttribute("Compact") and parent.AbsoluteSize.X>=520 then
				local card=parent:FindFirstChild("Item")
				local notes=if card then card:FindFirstChild("EquipmentDetails") else nil
				if card and card:IsA("Frame") and notes and notes:IsA("Frame") then
					local well=box(card,"InspectorActionWell",UDim2.new(.58,-14,0,rail.Size.Y.Offset),UDim2.fromOffset(0,0))
					well.BackgroundTransparency=1
					rail.Parent=well
					local function align()
						local y=notes.Position.Y.Offset+notes.AbsoluteSize.Y+8
						well.Position,well.Size=UDim2.new(.42,7,0,y),UDim2.new(.58,-14,0,rail.Size.Y.Offset)
						local photo=card:FindFirstChild("EquipmentPortrait")
						local h=if photo and photo:IsA("GuiObject") then photo.Size.Y.Offset+12 else 100
						card.Size=UDim2.new(1,-8,0,math.max(h,y+rail.Size.Y.Offset+6))
					end
					notes:GetPropertyChangedSignal("AbsoluteSize"):Connect(align)
					rail:GetPropertyChangedSignal("AbsoluteSize"):Connect(align)
					align()
				end
			end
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
local workSelection = { service = false, bag = "", inspecting = false, loot = "", source = "", run = "", nonce = "", cancelJob = "", quantity = 1 }

local function selectContext(data: View)
	if workSelection.run ~= data.runId or workSelection.nonce ~= data.sessionNonce then
		workSelection.run, workSelection.nonce = data.runId, data.sessionNonce
		workSelection.service=false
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
		FieldSheets.worn(list,data,if chosen then chosen.id else nil,selectItem,itemTitle)
		FieldSheets.belt(list,data)
		FieldSheets.capacity(list,#data.items,data.bagCapacity)
		if #data.items == 0 then row(tx("ui.common.your.bag.is.empty"),nil,nil) end
		FieldSheets.tray(list,data.items,data.bagCapacity,if chosen then chosen.id else nil,artIn,itemTitle,formatNumber,selectItem)
		if compact and chosen then
			local chosenId=chosen.id
			FieldSheets.summary(list,chosen,function() selectItem(chosenId) end)
			return
		end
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
	local source = if not loot or loot.kind == "SITE" then tx("ui.loot.salvage")
		elseif loot.kind == "BOSS" then tx("ui.common.boss.reward")
		else tx("ui.common.dropped.items")
	local function fit(node: TextLabel, maximum: number)
		node.TextScaled, node.TextWrapped = true, true
		local bounds = Instance.new("UITextSizeConstraint")
		bounds.MinTextSize, bounds.MaxTextSize, bounds.Parent = 12, maximum, node
	end
	-- Scrolling the source should never move the receiver or either transfer control.
	local spread = box(list,"SalvageSpread",UDim2.new(1,-6,1,-5),UDim2.fromOffset(0,0))
	spread.BackgroundTransparency = 1
	local bin = box(spread,"SourceBin",UDim2.new(.43,-4,1,0),UDim2.fromOffset(0,0))
	bin.BackgroundColor3 = FieldKit.rubber
	local header = box(bin,"Source",UDim2.new(1,-8,0,38),UDim2.fromOffset(4,4))
	Instrument.chassis(header)
	Instrument.punch(header,"claim",UDim2.new(0,20,.5,0),21,FieldKit.brass)
	local caption = label(header,"SourceName",source,UDim2.new(1,-46,1,-4),UDim2.fromOffset(38,2))
	caption.TextXAlignment, caption.Font = Enum.TextXAlignment.Left, Enum.Font.GothamBold
	fit(caption,17)
	local bag = box(bin,"Destination",UDim2.new(1,-8,0,46),UDim2.new(0,4,1,-50))
	local used = #data.items
	local signal = if used >= data.bagCapacity then palette.red else FieldKit.mint
	Instrument.punch(bag,"bag",UDim2.new(0,20,.5,-2),21,signal)
	local stock = label(bag,"BagCapacity",tx("ui.common.bag.used.capacity",{used=used,capacity=data.bagCapacity}),
		UDim2.new(1,-46,1,-9),UDim2.fromOffset(38,1))
	stock.TextColor3, stock.TextXAlignment = signal, Enum.TextXAlignment.Left
	fit(stock,16)
	local gauge = box(bag,"Capacity",UDim2.new(1,-16,0,4),UDim2.new(0,8,1,-7))
	gauge.BackgroundColor3 = FieldKit.rim
	if data.bagCapacity>0 then
		local fill = box(gauge,"Used",UDim2.fromScale(math.clamp(used/data.bagCapacity,0,1),1),UDim2.fromOffset(0,0))
		fill.BackgroundColor3 = signal
	end
	local ticket = box(spread,"TransferSlip",UDim2.new(.57,-4,1,0),UDim2.new(.43,4,0,0))
	ticket.BackgroundColor3 = FieldKit.paper
	FieldKit.clips(ticket)
	if not loot or #loot.items==0 then
		local empty = label(ticket,"Empty",tx(if loot then "ui.common.no.items.remain" else "ui.common.no.open.loot.source"),
			UDim2.new(1,-24,1,-24),UDim2.fromOffset(12,12))
		empty.TextColor3, empty.Font = FieldKit.ink, Enum.Font.GothamBold
		fit(empty,17)
		return
	end
	if workSelection.source ~= loot.id then
		workSelection.source, workSelection.loot, workSelection.quantity = loot.id, "", 1
	end
	local selected = loot.items[1]
	for _,item in loot.items do if item.id == workSelection.loot then selected = item break end end
	if workSelection.loot ~= selected.id then workSelection.loot, workSelection.quantity = selected.id, selected.quantity end
	local quantity = math.clamp(workSelection.quantity, 1, selected.quantity)
	local slots = Instance.new("ScrollingFrame")
	slots.Name, slots.BackgroundTransparency, slots.BorderSizePixel = "SalvageSlots",1,0
	slots.Size, slots.Position = UDim2.new(1,-12,1,-104),UDim2.fromOffset(7,48)
	slots.CanvasSize, slots.AutomaticCanvasSize = UDim2.fromOffset(0,0),Enum.AutomaticSize.Y
	slots.ScrollingDirection, slots.ScrollBarThickness, slots.ScrollBarImageColor3 = Enum.ScrollingDirection.Y,4,FieldKit.mint
	slots.Parent = bin
	local function refresh()
		local at=slots.CanvasPosition
		redraw()
		local nextSlots=list:FindFirstChild("SalvageSlots",true)
		if nextSlots and nextSlots:IsA("ScrollingFrame") then nextSlots.CanvasPosition=at end
	end
	FieldSheets.tray(slots,loot.items,#loot.items,selected.id,artIn,itemTitle,formatNumber,function(id)
		workSelection.loot, workSelection.quantity = id, 1
		refresh()
	end)
	local mount = box(ticket,"ProofMount",UDim2.new(.41,-6,1,-115),UDim2.fromOffset(6,6))
	FieldKit.draft(mount,true)
	local contentId=Projection.itemContentId(selected)
	if contentId then DetailPortrait.bind(mount,contentId,UDim2.new(1,-6,1,-6),UDim2.fromOffset(3,3),artIn) end
	local name = label(ticket,"SelectedName",itemTitle(selected),UDim2.new(.59,-14,.58,-68),UDim2.new(.41,8,0,7))
	name.TextColor3, name.Font, name.TextXAlignment = FieldKit.ink,Enum.Font.RobotoCondensed,Enum.TextXAlignment.Left
	fit(name,25)
	local description = tx("ui.loot.quantity") .. "  ×" .. formatNumber(selected.quantity)
	if selected.durability ~= nil then
		local cap=if data.durabilityCaps then data.durabilityCaps[selected.id] else nil
		description ..= "\n" .. tx("ui.repair.durability") .. "  " .. formatNumber(selected.durability)
		if cap then description ..= "/" .. formatNumber(cap) end
	end
	local detail=label(ticket,"Stack",description,UDim2.new(.59,-14,.42,-50),UDim2.new(.41,8,.58,-60))
	detail.TextColor3, detail.TextXAlignment = FieldKit.ink,Enum.TextXAlignment.Left
	fit(detail,15)
	local adjust = box(ticket,"LootQuantity",UDim2.new(1,-12,0,44),UDim2.new(0,6,1,-103))
	local count=label(adjust,"Quantity",formatNumber(quantity).." / "..formatNumber(selected.quantity),
		UDim2.new(1,-96,1,0),UDim2.fromOffset(48,0))
	count.Font=Enum.Font.RobotoMono
	fit(count,18)
	for _,delta in {-1,1} do
		local key=button(adjust,if delta==1 then "More" else "Less",if delta==1 then "+" else "−",
			UDim2.fromOffset(44,44),if delta==1 then UDim2.new(1,-44,0,0) else UDim2.fromOffset(0,0))
		local enabled=quantity+delta>=1 and quantity+delta<=selected.quantity
		key.TextColor3,key.TextSize=if enabled then FieldKit.brass else FieldKit.rim,22
		key.AutoButtonColor,key.Selectable=enabled,enabled
		if enabled then
			key.Activated:Connect(function()
				workSelection.quantity=quantity+delta
				refresh()
			end)
		end
	end
	-- Occupied slots do not rule out merging stacks. Only the server can refuse a transfer.
	local take=button(ticket,"Take",tx("ui.loot.take").."  ×"..formatNumber(quantity),
		UDim2.new(.5,-9,0,48),UDim2.new(0,6,1,-54))
	local all=button(ticket,"TakeAll",tx("ui.loot.take.all"),
		UDim2.new(.5,-9,0,48),UDim2.new(.5,3,1,-54))
	Instrument.keycap(take,"claim",false)
	Instrument.keycap(all,"bag",false)
	take.Activated:Connect(function()
		requests.send("Loot.Take",{sourceContainerId=loot.id,itemId=selected.id,quantity=quantity})
	end)
	all.Activated:Connect(function()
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
	type Job = { repairId: string?, status: string, remainingSeconds: number, totalSeconds: number?, receipt: string?, partial: boolean, claim: (() -> ())? }
	type Input = {
		categories: {string}, category: number, choices: {Recipe}, current: Recipe?, page: number, pages: number, columns: number,
		selectCategory: (number) -> (), selectRecipe: (string) -> (), turn: (number) -> (), act: (() -> ())?, verb: string, reason: string?,
		instant: boolean, job: Job?, offerState: {[string]: string}, inset: number, scroll: { x: number, y: number, detail: number },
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
		gridPane.ScrollingEnabled=gridPane.AbsoluteSize.Y<44
		local grid = Instance.new("UIGridLayout")
		grid.FillDirectionMaxCells, grid.SortOrder = m.columns, Enum.SortOrder.LayoutOrder
		local function fit()
			local rows=math.clamp(math.floor((gridPane.AbsoluteSize.Y+5)/49),1,if compact then 2 else 3)
			gridPane.ScrollingEnabled=#m.choices>rows*m.columns or gridPane.AbsoluteSize.Y<44
			local height=math.clamp(math.floor((gridPane.AbsoluteSize.Y-5*(rows-1))/rows),44,if compact then 78 else 128)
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
			FieldKit.socket(tile,on)
			if m.art(tile,entry.outputId,UDim2.new(1,-10,1,-9),UDim2.fromOffset(5,3)) then tile.TextTransparency=1 end
			local offer=m.offerState[entry.id]
			if offer then
				local symbol=if offer=="AVAILABLE" then "+" elseif offer=="SHORT" then "!" else "–"
				local mark=FieldPrint.text(tile,"OfferState",symbol,UDim2.fromOffset(15,16),UDim2.new(1,-16,0,1),13,
					if offer=="AVAILABLE" then FieldKit.mint elseif offer=="SHORT" then FieldKit.brass else FieldKit.rim)
				mark.Font,mark.TextXAlignment=Enum.Font.RobotoMono,Enum.TextXAlignment.Center
				mark:SetAttribute("Offer",offer)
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
		local height = if compact then (if m.job then 46 else 64) else math.clamp(math.floor(parent.AbsoluteSize.Y*.46),120,220)
		local plate=FieldPrint.block(parent,"RecipeDetail",UDim2.new(1,-3,0,height),UDim2.fromOffset(0,0),Color3.fromRGB(53,68,58))
		plate.LayoutOrder=1
		local mount=FieldPrint.block(plate,"ProofMount",UDim2.new(.38,0,1,0),UDim2.fromOffset(0,0),FieldPrint.steel)
		FieldKit.draft(mount,true)
		DetailPortrait.bind(mount,recipe.outputId,UDim2.new(1,-6,1,-8),UDim2.fromOffset(3,4),artIn)
		local slip=FieldPrint.block(plate,"OutputTicket",UDim2.new(.62,-2,1,0),UDim2.new(.38,2,0,0),FieldPrint.paper)
		FieldKit.clips(slip)
		local text=FieldPrint.text(slip,"OutputName",m.content(recipe.outputId),UDim2.new(1,-14,.59,0),UDim2.fromOffset(8,1),
			if compact then 17 else 22,FieldPrint.ink)
		text.Font=Enum.Font.RobotoCondensed
		text.TextSize=if compact then 22 else 28
		local spec = {}
		if recipe.stationTypeId then table.insert(spec,m.content(recipe.stationTypeId)) end
		if recipe.durationSeconds then table.insert(spec,m.time(recipe.durationSeconds)) end
		FieldPrint.text(slip,"Specification",table.concat(spec,"  ·  "),UDim2.new(1,-14,.41,-1),UDim2.new(0,8,.59,0),13,FieldPrint.ink)
		local costs=recipe.ingredients
		if not costs then
			local pending=FieldPrint.text(parent,"Pending",m.tx("ui.common.awaiting.ingredient.and.timing.details"),UDim2.new(1,-8,0,48),UDim2.fromOffset(0,0),14,FieldPrint.ink)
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
			local iconSize=if compact then 26 else 40
			m.art(row,cost.contentId,UDim2.fromOffset(iconSize,iconSize),UDim2.fromOffset(3,3))
			local left=iconSize+7
			local held=if m.instant or stock=="IN_BAG" and cost.storage==nil then m.num(cost.bag)
				elseif cost.storage~=nil then m.num(cost.bag+cost.storage) else "—"
			local qty=FieldPrint.text(row,"AvailableRequired",held.." / "..m.num(cost.required),UDim2.new(.31,-5,0,28),
				UDim2.new(.69,0,0,0),if compact then 13 else 15,if stock=="SHORT" then FieldPrint.rust else FieldPrint.ink)
			qty.TextXAlignment,qty.Font,qty.AutomaticSize=Enum.TextXAlignment.Right,Enum.Font.RobotoMono,Enum.AutomaticSize.Y
			local name=FieldPrint.text(row,"Material",m.content(cost.contentId),UDim2.new(.69,-left-2,0,28),
				UDim2.fromOffset(left,0),if compact then 14 else 16,FieldPrint.ink)
			name.Font,name.AutomaticSize=Enum.Font.GothamBold,Enum.AutomaticSize.Y
			local origin=m.tx("ui.common.bag").." "..m.num(cost.bag)
			if not m.instant then
				origin..="  ·  "..m.tx("ui.common.storage").." "..(if cost.storage~=nil then m.num(cost.storage) else "—")
			end
			local source=FieldPrint.text(row,"StockSources",origin,UDim2.new(1,-9,0,18),UDim2.fromOffset(5,29),13,FieldKit.etched)
			source.AutomaticSize=Enum.AutomaticSize.Y
			local function typeset()
				local top=math.max(iconSize+3,name.AbsoluteSize.Y,qty.AbsoluteSize.Y)+1
				source.Position=UDim2.fromOffset(5,top)
				local required=top+source.AbsoluteSize.Y+6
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
			local line=FieldPrint.block(rack,"MaterialLine",UDim2.new(1,0,0,if compact then 54 else 69),UDim2.fromOffset(0,0),FieldPrint.ink)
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
			FieldPrint.block(footer,"Interlock",UDim2.fromOffset(4,22),UDim2.new(0,3,.5,-11),if job then FieldKit.mint else FieldKit.brass)
			local note=FieldPrint.text(footer,"StartCondition",condition,UDim2.new(1,-12,1,0),UDim2.fromOffset(6,0),14,FieldPrint.paper)
			note.TextXAlignment=Enum.TextXAlignment.Center
		end
	end
	local function draw(parent: ScrollingFrame, m: Input)
		local compact=parent.AbsoluteSize.Y<380 or parent.AbsoluteSize.X<630
		local board=FieldPrint.block(parent,"FabricationBench",UDim2.new(1,-5,1,-m.inset-4),UDim2.fromOffset(0,0),FieldPrint.ink)
		board.LayoutOrder=#parent:GetChildren()
		local indexWidth=if compact then 50 else 60
		local spine=FieldPrint.block(board,"ToolIndex",UDim2.new(0,indexWidth,1,0),UDim2.fromOffset(0,0),FieldPrint.ink)
		categories(spine,m,compact)
		local split=if compact then .40 else .44
		local rack=FieldPrint.block(board,"Patterns",UDim2.new(split,-indexWidth-5,1,0),UDim2.fromOffset(indexWidth+3,0),FieldPrint.ink)
		gallery(rack,m,compact)
		local sheet=FieldPrint.block(board,"WorkOrder",UDim2.new(1-split,-4,1,0),UDim2.new(split,3,0,0),FieldPrint.ink)
		FieldKit.draft(sheet,false)
		local content=FieldPrint.scroll(sheet,"Blueprint",UDim2.new(1,-8,1,-53),UDim2.fromOffset(4,4))
		FieldPrint.flow(content,3)
		if m.job and m.job.repairId and not m.current then
			local id=m.job.repairId
			local work=FieldPrint.block(content,"RepairOrder",UDim2.new(1,-4,0,if compact then 76 else 146),UDim2.fromOffset(0,0),FieldPrint.paper)
			work.LayoutOrder=1
			DetailPortrait.bind(work,id,UDim2.new(.36,-6,1,-8),UDim2.fromOffset(3,4),artIn)
			FieldPrint.text(work,"Service",m.tx(if m.job.status=="READY" then "ui.repair.repaired" else "ui.bag.repair.order"),UDim2.new(.64,-8,.4,0),UDim2.fromScale(.36,0),14,FieldPrint.ink)
			local target=FieldPrint.text(work,"ServiceItem",m.content(id),UDim2.new(.64,-8,.6,0),UDim2.fromScale(.36,.4),if compact then 17 else 22,FieldPrint.ink)
			target.Font=Enum.Font.GothamBold
		elseif m.current then preview(content,m.current,m,compact) else
			FieldPrint.text(content,"Empty",m.tx("ui.common.no.recipes.available.in.this.category"),UDim2.new(1,-5,0,62),UDim2.fromOffset(0,0),15,FieldPrint.ink)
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

	local function incident(parent: Frame, m: Model, width: number)
		local narrow=width<440
		local small=width<725
		local height=if narrow then 104 elseif small then 84 else 106
		local strip=FieldPrint.block(parent,"IncidentTag",UDim2.new(1,0,0,height),UDim2.fromOffset(0,0),Color3.fromRGB(99,69,54))
		strip.LayoutOrder,strip.ClipsDescendants=1,true
		local shade=Instance.new("UIGradient")
		shade.Color=ColorSequence.new(Color3.fromRGB(246,184,137),Color3.fromRGB(74,92,86))
		shade.Rotation,shade.Parent=12,strip
		local emblemWidth=if narrow then 60 elseif small then 78 else 97
		local emblem=FieldPrint.block(strip,"RecoveredTags",UDim2.fromOffset(emblemWidth,height),UDim2.fromOffset(0,0),FieldPrint.ink)
		emblem.BackgroundTransparency=.3
		-- Two stamped tags share one broken tether. Entirely native geometry stays readable without an image allocation.
		local function tag(name: string, x: number, rotation: number, color: Color3): Frame
			local size=if small then 28 else 35
			local tag=FieldPrint.block(emblem,name,UDim2.fromOffset(size,math.floor(size*1.48)),UDim2.new(.5,x,.5,-2),color)
			tag.AnchorPoint,tag.Rotation=Vector2.new(.5,.5),rotation
			round(tag,5)
			local eye=FieldPrint.block(tag,"Eyelet",UDim2.fromOffset(5,5),UDim2.new(.5,-2,0,4),FieldPrint.ink)
			round(eye,3)
			return tag
		end
		tag("UnderTag",-8,13,FieldPrint.steel)
		local metal=tag("StampedTag",4,-14,FieldPrint.paper)
		for index,length in {14,12,8} do
			FieldPrint.block(metal,"Die"..index,UDim2.fromOffset(length,2),UDim2.new(.5,-8,.44,5*(index-1)),FieldPrint.rust)
		end
		local knot=FieldPrint.block(emblem,"BrokenTether",UDim2.fromOffset(2,23),UDim2.new(.5,-6,.5,-32),FieldPrint.brass)
		knot.Rotation=22
		local stampWidth=if narrow then 1 else .55
		local left=emblemWidth+13
		local heading=FieldPrint.text(strip,"Run",m.tx("ui.death.run.ended"),UDim2.new(stampWidth,-left-5,0,20),UDim2.fromOffset(left,4),14,FieldPrint.brass)
		heading.Font=Enum.Font.GothamBold
		local day=FieldPrint.text(strip,"SurvivedTo",m.day,UDim2.new(stampWidth,-left-5,0,if narrow then 46 else height-33),UDim2.fromOffset(left-1,22),if small then 39 else 53,FieldPrint.white)
		day.Font,day.TextScaled=Enum.Font.GothamBlack,true
		local scale=Instance.new("UITextSizeConstraint")
		scale.MinTextSize,scale.MaxTextSize,scale.Parent=19,if small then 39 else 53,day
		local time=FieldPrint.text(strip,"ActiveTime",m.survivalTime,if narrow then UDim2.new(1,-left-8,0,26) else UDim2.new(.45,-28,1,-20),if narrow then UDim2.fromOffset(left,70) else UDim2.new(.55,14,0,10),15,FieldPrint.paper)
		time.Font,time.TextScaled,time.TextWrapped=Enum.Font.RobotoMono,true,true
		local size=Instance.new("UITextSizeConstraint")
		size.MinTextSize,size.MaxTextSize,size.Parent=12,17,time
		if not narrow then FieldPrint.block(strip,"StampFold",UDim2.new(0,1,1,-29),UDim2.new(.55,0,0,14),FieldPrint.brass).BackgroundTransparency=.55 end
		FieldPrint.block(strip,"CutEdge",UDim2.new(1,0,0,2),UDim2.new(0,0,1,-2),FieldPrint.rust)
	end

	local function draw(parent: ScrollingFrame, m: Model)
		local field=FieldPrint.block(parent,"RecoveryRecord",UDim2.new(1,-6,0,0),UDim2.fromOffset(0,0),FieldPrint.ink)
		field.AutomaticSize,field.BackgroundTransparency=Enum.AutomaticSize.Y,1
		FieldPrint.flow(field,8)
		incident(field,m,parent.AbsoluteSize.X)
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
			copy(form,"ConfirmationTitle",m.tx("ui.death.start.a.new.run"),22,FieldPrint.brass,1).Font=Enum.Font.GothamBold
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
		local pass=column(route,"ReviveTicket",size,UDim2.fromOffset(0,0),FieldPrint.ink,1)
		FieldPrint.line(pass,if m.state=="CONFIRMED" then FieldPrint.steel else FieldPrint.brass,1)
		local rightsColor=if m.revive then FieldPrint.mint elseif m.state=="CONFIRMED" then FieldPrint.paper else FieldPrint.brass
		copy(pass,"Rights",m.rights,16,rightsColor,1).Font=Enum.Font.GothamBold
		if m.note then copy(pass,"Terms",m.note,14,FieldPrint.paper,2) end
		if m.revive and m.reviveText then
			local use=FieldPrint.button(pass,"Revive",m.reviveText,UDim2.new(1,0,0,49),UDim2.fromOffset(0,0),FieldPrint.mint,FieldPrint.ink,m.revive)
			use.LayoutOrder=3
		end
		local reset=column(route,"RestartSlip",size,if split then UDim2.new(.5,4,0,0) else UDim2.fromOffset(0,0),Color3.fromRGB(58,49,41),2)
		FieldPrint.line(reset,FieldPrint.rust,1)
		copy(reset,"ResetMeaning",m.tx("ui.death.resetConsequences"),15,FieldPrint.paper,1)
		local begin=FieldPrint.button(reset,"NewRun",m.tx("ui.death.free.new.game"),UDim2.new(1,0,0,49),UDim2.fromOffset(0,0),FieldPrint.paper,FieldPrint.ink,m.reset)
		begin.LayoutOrder=2
	end
	return table.freeze({draw=draw})
end)()
local recipeScroll = { x=0, y=0, detail=0 }
local jobReceipts: {[string]: {id: string, seconds: number?, repairId: string?}} = {}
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
	local perSheet = columns * math.clamp(math.floor((list.AbsoluteSize.Y-inset-78)/49),1,if compact then 2 else 3)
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
	elseif current and (instant[current.id] or (station and actions[current.id] and not placements[current.id])) then
		for _,cost in current.ingredients or {} do
			if EquipmentSheetModel.stock(cost,instant[current.id]==true)=="SHORT" then reason=tx("error.INSUFFICIENT_ITEMS") break end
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
		-- A repair target is known only for an acknowledged job in this session.
		local repairId=if receipt and receipt.id==id then receipt.repairId else nil
		if repairId and not selectedRecipe then current,reason=nil,nil end
		job={
			repairId=repairId,receipt=claimText,partial=partial,
			status=progress.status,remainingSeconds=progress.remainingSeconds,
			totalSeconds=if receipt and receipt.id==id then receipt.seconds else nil,
			claim=if station.ready==true then function() requests.send("Craft.Claim",{stationId=station.id,jobId=id}) end else nil,
		}
	end
	-- A bench can offer execution separately from reporting a stock shortfall. A missing
	-- reading never turns into an affirmative mark; all executions still go to the server.
	local offerState: {[string]: string}={}
	for _,entry in choices do
		if entry.canStart==false then
			offerState[entry.id]=if entry.reason=="INSUFFICIENT_ITEMS" then "SHORT" else "UNAVAILABLE"
		elseif not actions[entry.id] then
			offerState[entry.id]="UNAVAILABLE"
		elseif entry.canStart==true then
			offerState[entry.id]="AVAILABLE"
		else
			for _,cost in entry.ingredients or {} do
				if EquipmentSheetModel.stock(cost,instant[entry.id]==true)=="SHORT" then offerState[entry.id]="SHORT" break end
			end
		end
	end
	Fabrication.draw(list,{
		offerState=offerState,categories=categories, category=recipeCategory, choices=choices, current=current, page=recipeSheet, pages=pages, columns=columns,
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
		menuGrid.CellSize = if list.AbsoluteSize.X >= 840 then UDim2.new(1/3,-7,0,68) elseif list.AbsoluteSize.X >= 380 then UDim2.new(.5,-7,0,if list.AbsoluteSize.Y<270 then 55 else 60) else UDim2.new(1,-8,0,54)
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
	local panelKind = if page == "Bag" or page == "Death" then page
		elseif page == "Recipes" then "Craft"
		elseif page == "Facilities" then workshopFilter
		else nil
	local face = ({Loot="Bag", Map="All", Settings="Power", Menu="All", Shop="Bag",
		Records="All", Milestones="All", Collect="Robot", Destination="Bag"})[page or ""]
	FieldShell.update(panelKind or face or (if page=="Facilities" then workshopFilter else nil))
	close.Visible = page ~= "Death"
	back.Visible = page ~= "Death" and page ~= "Menu"
	toolbar.Visible = page == nil
	if not page then
		showHud()
		return
	end
	local data = projection
	local sheetName = ({
		Bag = tx("ui.inventory.title"),
		Loot = tx("ui.common.loot.salvage"),
		Facilities = tx("ui.common.workshop"),
		Death = tx("ui.death.run.recovery"), Menu = tx("ui.common.menu"), Map = tx("ui.common.district.map"), Records = tx("ui.common.run.records"),
		Milestones = tx("ui.common.milestones"), Shop = tx("ui.common.store.wardrobe"), Settings = tx("ui.settings.title"), Collect = tx("ui.common.collection.route"), Destination = tx("ui.settings.storagePicker"), Recipes = tx("ui.common.recipe.book"),
	})[page]
	if panelKind=="Craft" then sheetName=tx("ui.crafting.title")
	elseif panelKind=="Robot" then sheetName=tx("ui.common.robots")
	elseif panelKind=="Power" then sheetName=tx("ui.common.facilities.power") end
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
			survivalTime=tx("ui.common.survival").."  ·  "..string.format("%02d:%02d:%02d",
				math.floor(current.fullSnapshot.activeTimeMs/3600000),math.floor(current.fullSnapshot.activeTimeMs/60000)%60,math.floor(current.fullSnapshot.activeTimeMs/1000)%60),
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
	elseif page == "Facilities" then
		local station, robot = data.station, data.robot
		local filters = {"All", "Craft", "Build", "Power", "Robot"}
		local labels = { All="ui.common.all", Craft="ui.common.craft.repair", Build="ui.common.construction", Power="ui.common.facilities.power", Robot="ui.common.robots" }
		local tabs = box(list, "WorkshopSections", UDim2.new(1,-8,0,47), UDim2.fromOffset(0,0))
		tabs.LayoutOrder, tabs.BackgroundTransparency = #list:GetChildren() - 1, 1
		for i, key in filters do
			local control = button(tabs, key, tx(labels[key]), UDim2.new(.2,-3,1,0), UDim2.fromScale((i-1)*.2,0))
			control.TextSize = 13
			if panelKind then
				FieldShell.section(control,key,workshopFilter==key)
			elseif workshopFilter == key then
				control.BackgroundColor3,control.TextColor3 = palette.green,palette.ink
			end
			control.Activated:Connect(function() workshopFilter = key workSelection.service=false workSelection.cancelJob="" list.CanvasPosition = Vector2.zero renderPanel() end)
		end
		local all = workshopFilter == "All"
		local craft, buildTab, power, robotTab = all or workshopFilter == "Craft", all or workshopFilter == "Build", all or workshopFilter == "Power", all or workshopFilter == "Robot"
		if craft then
			selectContext(data)
			local canReview=station and station.jobId and station.ready==false
			local canRepair=station and not station.jobId and station.repairItems and #station.repairItems>0
			local needsClaim=station and station.jobId and station.ready and (not data.jobProgress or data.jobProgress.jobId~=station.jobId or data.jobProgress.stationId~=station.id)
			if not (canReview or canRepair) then workSelection.service=false end
			if not all and station and workSelection.service and ((canReview and workSelection.cancelJob==station.jobId) or (canRepair and workSelection.cancelJob=="")) then
				if not canReview then
					row(tx("ui.common.crafting"),"ReturnBench",function()
					workSelection.service=false
					workSelection.cancelJob=""
					list.CanvasPosition=Vector2.zero
					renderPanel()
				end)
				end
			else
				recipePage(data, renderPanel, 53)
				if not all and not preview and not needsClaim then
					-- The main action and access to service stay above the bottom edge even on short screens.
					local footer=list:FindFirstChild("WorkbenchControl",true)
					if footer and footer:IsA("Frame") and (canReview or canRepair) then
						for _,child in footer:GetChildren() do
							if child:IsA("GuiObject") and child.Name~="Interlock" then
								child.Size=UDim2.new(.61,child.Size.X.Offset-1,1,0)
							end
						end
						local service=button(footer,"Service",tx(if canReview then "ui.common.cancel.job" else "ui.common.repair"),
							UDim2.new(.39,-4,1,0),UDim2.new(.61,3,0,0))
						Instrument.keycap(service,"workshop",false)
						service.Activated:Connect(function()
							workSelection.service=true
							if station and canReview and station.jobId then workSelection.cancelJob=station.jobId end
							list.CanvasPosition=Vector2.zero
							renderPanel()
						end)
					end
					return
				end
			end
		end
		if buildTab then heading("ui.common.construction") end
		for _, build in if buildTab then data.builds or (if data.build then { data.build } else {}) else {} do
			local card=button(list,"Preview","",UDim2.new(1,-7,0,58),UDim2.fromOffset(0,0))
			card.LayoutOrder=#list:GetChildren()-1
			card.BackgroundColor3=FieldKit.rubber
			local well=box(card,"Part",UDim2.fromOffset(50,50),UDim2.fromOffset(4,4))
			FieldKit.socket(well,false)
			if build.contentId then artIn(well,build.contentId,UDim2.fromOffset(46,46),UDim2.fromOffset(2,2)) end
			local caption=label(card,"Plan",if build.contentId then contentName(build.contentId) else tr(build.name),UDim2.new(.66,-66,1,-6),UDim2.fromOffset(62,3))
			caption.TextXAlignment,caption.TextWrapped=Enum.TextXAlignment.Left,true
			local stamp=label(card,"PreviewLabel",tx("ui.common.preview"),UDim2.new(.34,-6,1,-10),UDim2.new(.66,0,0,5))
			stamp.TextWrapped,stamp.TextColor3,stamp.BackgroundColor3,stamp.BackgroundTransparency=true,FieldKit.ink,FieldKit.brass,0
			card.Activated:Connect(function()
				clearPreview()
				placement, rotation = build, 0
				setPage(nil)
				message(tx("ui.common.select.ground.rotate.then.place"))
			end)
		end
		if craft and not station then row(tx("ui.common.no.station.in.range"), nil, nil) end
		if craft and station then
			selectContext(data)
			if all or preview then row(if station.definitionId then contentName(station.definitionId) else tr(station.name), nil, nil) end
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
						local refundsPanel = list
						if not all and not preview then
							refundsPanel=FieldPrint.scroll(list,"CancellationTerms",UDim2.new(1,-7,0,math.max(65,list.AbsoluteSize.Y-112)),UDim2.fromOffset(0,0))
							refundsPanel.LayoutOrder=#list:GetChildren()
							FieldPrint.flow(refundsPanel,4)
						end
						if progress and progress.cancelReturn then
							local refunds = {}
							for _, refund in progress.cancelReturn do
								local destination = if refund.destination == "bag" then tx("ui.common.bag") else tx("ui.common.awaiting.server.details")
								table.insert(refunds,{caption=contentName(refund.contentId),value=formatNumber(refund.quantity) .. "  →  " .. destination})
							end
							FieldSheets.manifest(refundsPanel,tx("ui.craft.return.consumed.inputs"),refunds)
							local warning=label(refundsPanel,"RefundHint",tx("ui.craft.returns.to.bag.cancellation.may.fail.if.full"),UDim2.new(1,-6,0,44),UDim2.fromOffset(0,0))
							warning.TextWrapped,warning.AutomaticSize,warning.LayoutOrder=true,Enum.AutomaticSize.Y,#refundsPanel:GetChildren()
						end
						local keys=box(list,"JobDecision",UDim2.new(1,-6,0,48),UDim2.fromOffset(0,0))
						keys.LayoutOrder=#list:GetChildren()+1
						local confirm=button(keys,"CancelCraft",tx("ui.craft.confirm.cancel"),UDim2.new(.6,-3,1,0),UDim2.fromOffset(0,0))
						confirm.TextWrapped,confirm.BackgroundColor3=true,Color3.fromRGB(117,54,41)
						confirm.Activated:Connect(function()
							workSelection.cancelJob = ""
							requests.send("Craft.Cancel",{stationId=station.id,jobId=jobId})
							renderPanel()
						end)
						local resume=button(keys,"BackToJob",tx("ui.action.cancel"),UDim2.new(.4,-3,1,0),UDim2.new(.6,3,0,0))
						resume.TextWrapped=true
						resume.Activated:Connect(function()
							workSelection.cancelJob,workSelection.service = "",false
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
					local repair=button(list,"Repair","",UDim2.new(1,-7,0,62),UDim2.fromOffset(0,0))
					repair.LayoutOrder=#list:GetChildren()-1
					repair.BackgroundColor3=FieldKit.rubber
					local id=Projection.itemContentId(item)
					if id then artIn(repair,id,UDim2.fromOffset(48,48),UDim2.fromOffset(5,5)) end
					local caption=label(repair,"ServiceItem",itemTitle(item),UDim2.new(.65,-61,0,39),UDim2.fromOffset(60,1))
					caption.TextXAlignment,caption.TextWrapped=Enum.TextXAlignment.Left,true
					local cap=if data.durabilityCaps then data.durabilityCaps[item.id] else nil
					local ratio=EquipmentSheetModel.ratio(item.durability,cap)
					if ratio and item.durability and cap then
						local readout=label(repair,"Condition",formatNumber(item.durability).." / "..formatNumber(cap),UDim2.fromOffset(96,18),UDim2.fromOffset(60,38))
						readout.TextColor3,readout.TextSize,readout.TextXAlignment=FieldKit.mint,13,Enum.TextXAlignment.Left
						local track=box(repair,"Track",UDim2.new(.65,-160,0,4),UDim2.fromOffset(154,45))
						box(track,"Remaining",UDim2.fromScale(ratio,1),UDim2.fromOffset(0,0)).BackgroundColor3=FieldKit.mint
					end
					local pressLabel=label(repair,"ServiceAction",tx("ui.common.repair"),UDim2.new(.34,-4,1,-10),UDim2.new(.66,0,0,5))
					pressLabel.BackgroundColor3,pressLabel.BackgroundTransparency,pressLabel.TextColor3,pressLabel.TextWrapped=FieldKit.brass,0,FieldKit.ink,true
					repair.Activated:Connect(function()
						requests.send("Craft.StartRepair", { stationId = station.id, itemId = item.id },function(reply)
							if not id or not reply or not reply.ok or not reply.result or not reply.result.jobId then return end
							jobReceipts[station.id]={id=reply.result.jobId,repairId=id}
							if page=="Facilities" and workSelection.service and projection and projection.station and projection.station.id==station.id then
								selectedRecipe=nil
								recipeScroll.detail=0
								if next(panelPointers) then deferredPage=page else renderPanel() end
							end
						end)
					end)
				end
			end
		end
		local storage = data.storage
		if power then
			if all then heading("ui.common.facilities.power") end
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
			local readings = {tx("status." .. robot.status) .. "    /    " .. tx("status." .. modeLabel)}
			local reason = robot.storageWaitReason
			if robot.status == "WAIT_STORAGE" and reason and WorkshopTelemetry.waitKey[reason] then
				table.insert(readings,tx(WorkshopTelemetry.waitKey[reason]))
			end
			local stage = robot.chargeStage
			if stage and WorkshopTelemetry.stageKey[stage] then
				local draw = ViewChanges.chargeReading(data)
				table.insert(readings,tx(WorkshopTelemetry.stageKey[stage]) .. (if robot.chargeStationId then "   ·   " .. chargerName(data,robot.chargeStationId) else ""))
				table.insert(readings,tx("ui.power.actual.draw") .. "  " .. (if draw ~= nil then tx("ui.power.value.e",{value=draw}) else tx("ui.power.notMetered")))
			end
			local bridge=FieldSwitchboard.rack(list,"RobotBridge",230,2)
			local identity=instrument(list,robot.definitionId,robotName,readings,not all)
			bridge(identity)
			local gauges=box(list,"ServiceRegisters",UDim2.fromOffset(230,62),UDim2.fromOffset(0,0))
			gauges.AutomaticSize=Enum.AutomaticSize.Y
			FieldSwitchboard.finish(gauges)
			FieldSwitchboard.counter(gauges,tx("ui.common.hp"),formatNumber(robot.hp),UDim2.fromOffset(4,4),UDim2.new(.5,-6,0,50),palette.paper)
			FieldSwitchboard.counter(gauges,tx("ui.robot.energy"),tx("ui.power.value.e",{value=robot.energy}),UDim2.new(.5,2,0,4),UDim2.new(.5,-6,0,50),
				if robot.energy<=0 then palette.red else palette.green)
			if robot.enabled~=nil then FieldSwitchboard.lamp(identity,"DriveEnable",if robot.enabled then palette.green else palette.muted) end
			bridge(gauges)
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
						if destination.id == robot.storageId then name,definitionId=storageLabel(destination,data.collectOptions.storages),destination.definitionId break end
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
	workSelection.cancelJob,workSelection.service = "",false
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
placementCard.TextScaled=true
do
	local limit=Instance.new("UITextSizeConstraint")
	limit.MinTextSize,limit.MaxTextSize,limit.Parent=12,17,placementCard
	Instrument.edge(placementCard,palette.amber,.15)
end
local rotate = button(gui, "Rotate", tx("ui.common.rotate"), UDim2.fromOffset(86, 46), UDim2.new(1, -14, 1, -171))
local cancel = button(gui, "CancelBuild", tx("ui.common.cancel"), UDim2.fromOffset(86, 46), UDim2.new(1, -14, 1, -222))
rotate.AnchorPoint, cancel.AnchorPoint = Vector2.new(1, 1), Vector2.new(1, 1)
rotate.Visible, cancel.Visible = false, false
do
	local function placeRail()
		local tight=gui.AbsoluteSize.Y<440
		local side=gui.AbsoluteSize.X>=660
		local offset=if side then -12 else 0
		local anchor=if side then 1 else .5
		local top=if side then 7 elseif tight then 60 else 76
		placementCard.AnchorPoint=Vector2.new(anchor,0)
		placementCard.Position=UDim2.new(anchor,offset,0,top)
		placementCard.Size=UDim2.fromOffset(218,50)
		for i,key in {rotate,cancel} do
			key.AnchorPoint=Vector2.new(anchor,0)
			key.Position=UDim2.new(anchor,offset+(if i==1 then -112 else 0)+(if side then 0 else 56),0,top+54)
			key.Size=UDim2.fromOffset(106,44)
			key.TextWrapped,key.TextScaled=true,true
		end
	end
	for _,key in {rotate,cancel} do
		local cap=Instance.new("UITextSizeConstraint")
		cap.MinTextSize,cap.MaxTextSize,cap.Parent=12,16,key
	end
	placeRail()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeRail)
end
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

type Interaction = { kind: "LOOT" | "HARVEST" | "EXPLORE" | "DROP" | "REPAIR", id: string, at: Vector3 }
local function targetCallout()
	local pin=box(gui,"ContextPin",UDim2.fromOffset(9,9),UDim2.fromOffset(0,0))
	pin.Visible,pin.AnchorPoint=false,Vector2.new(.5,.5)
	round(pin,5)
	Instrument.edge(pin,palette.green,0)
	local leader=box(pin,"Leader",UDim2.fromOffset(14,1),UDim2.fromOffset(8,1))
	leader.Rotation,leader.BackgroundColor3=-25,palette.green
	local caption=label(pin,"ContextName","",UDim2.fromOffset(128,32),UDim2.fromOffset(20,-19))
	caption.TextWrapped,caption.TextColor3,caption.TextSize=true,palette.paper,13
	caption.BackgroundColor3,caption.BackgroundTransparency=palette.ink,.02
	caption.TextScaled=true
	local font=Instance.new("UITextSizeConstraint")
	font.MinTextSize,font.MaxTextSize,font.Parent=12,15,caption
	Instrument.edge(caption,palette.green,.28)
	round(caption,13)
	return function(target: Interaction?, text: string): boolean
		local camera=Workspace.CurrentCamera
		if not target or not camera or page then pin.Visible=false return false end
		local pos,onScreen=camera:WorldToScreenPoint(target.at+Vector3.new(0,1,0))
		local x,y=pos.X-gui.AbsolutePosition.X,pos.Y-gui.AbsolutePosition.Y
		local left=x>gui.AbsoluteSize.X-174
		local usable=onScreen and x>6 and y>63 and x<gui.AbsoluteSize.X-8 and y<gui.AbsoluteSize.Y-92
		if usable then
			caption.Position=UDim2.fromOffset(if left then -139 else 20,-19)
			leader.Position=UDim2.fromOffset(if left then -13 else 8,1)
			leader.Rotation=if left then 25 else -25
		end
		pin.Visible=usable
		if usable then pin.Position,caption.Text=UDim2.fromOffset(x,y),text end
		return usable
	end
end
local markTarget=targetCallout()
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
			elseif facility or robotId then "REPAIR" else "EXPLORE", id=id, at=origin+offset }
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
	local worldLabel=markTarget(if not build and not useItem then nextInteraction else nil,contextual)
	local keyLegend=interact:FindFirstChild("Legend") :: TextLabel
	keyLegend.Visible=not worldLabel
	local glyph=if build then "assign" elseif useItem then "use" elseif not nextInteraction then "attack"
		elseif nextInteraction.kind=="LOOT" then "bag" elseif nextInteraction.kind=="DROP" then "claim"
		elseif nextInteraction.kind=="HARVEST" then "harvest" elseif nextInteraction.kind=="REPAIR" then "craft" else "explore"
	if preview then
		Instrument.thumbGlyph(action,glyph)
		action.Visible = page == nil
		action.Text = contextual
	else
		action.Visible = page == nil and build == nil
		toolbar.Visible = page==nil and build==nil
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
