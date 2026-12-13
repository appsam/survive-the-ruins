-- Isolated copy of A03's actual page with injected denial of the initial allocation.
assert(game.GameId==0 and game.PlaceId==0 and game.RunService:IsStudio())
local art=game.Players.LocalPlayer.PlayerScripts.Client.art
local root=Instance.new("Folder")
local script=Instance.new("Folder",root)
local copy=Instance.new("Folder",root);copy.Name="FieldPlates"
local page=art.FieldPlates.Page3:Clone()
local check=page:FindFirstChildWhichIsA("ImageLabel")
local source=check.ImageRectOffset*128/math.max(1,(page:GetAttribute("TilePixels") or 128))
for _,i in page:GetChildren() do
 if i:IsA("ImageLabel") then
  i.ImageRectOffset*=128/math.max(1,(page:GetAttribute("TilePixels") or 128))
  i.ImageRectSize=Vector2.new(128,128)
 end
end
for _,key in {"Ready","UpgradePending","TilePixels","DisplayMode","AtlasRecovered"} do page:SetAttribute(key,nil) end
page:SetAttribute("Wanted",true)
page.Parent=copy
local native=game:GetService("AssetService")
local calls={}
local assets={CreateEditableImage=function(_,req)
 table.insert(calls,req.Size.X)
 if #calls<=3 then return nil end
 return native:CreateEditableImage(req)
end}

local encoding = game:GetService("EncodingService")
local function load(icons: Instance)
	local pixels = icons:WaitForChild("Pixels") :: StringValue
	local ok, image = pcall(function()
		local encoded = encoding:Base64Decode(buffer.fromstring(pixels.Value))
		local w, h = buffer.readu16(encoded, 0), buffer.readu16(encoded, 2)
		local data = buffer.create(w * h * 4)
		local offset = 0
		for pos = 4, buffer.len(encoded) - 1, 6 do
			local count = buffer.readu16(encoded, pos)
			local color = buffer.readu32(encoded, pos + 2)
			for i = 0, count - 1 do
				buffer.writeu32(data, offset + i * 4, color)
			end
			offset += count * 4
		end
		assert(offset == buffer.len(data))
		local img = assert(assets:CreateEditableImage({ Size = Vector2.new(w, h) }))
		img:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), data)
		return img
	end)
	if ok then
		for _, label in icons:GetChildren() do
			if label:IsA("ImageLabel") then
				label.ImageContent = Content.fromObject(image)
			end
		end
		icons:SetAttribute("Ready", true)
		script.Destroying:Connect(function()
			image:Destroy()
		end)
	else
		icons:SetAttribute("Ready", false)
	end
end

local family = script.Parent:FindFirstChild("FieldPlates")
if family then
	local Pixels=require(art.FieldPlatePixels)
	local input=game:GetService("UserInputService")
	local scales=if input.TouchEnabled and not input.KeyboardEnabled then {2,4,8} else {1,2,4,8}
	local upgrading=false
	for _,page in family:GetChildren() do
		local started=false
		local function decode():buffer
			local chunks={}
			for _,value in page:GetChildren() do
				if value:IsA("StringValue") then table.insert(chunks,value) end
			end
			table.sort(chunks,function(a,b) return a.Name<b.Name end)
			local parts={}
			for _,chunk in chunks do
				table.insert(parts,buffer.tostring(encoding:Base64Decode(buffer.fromstring(chunk.Value))))
			end
			return encoding:DecompressBuffer(buffer.fromstring(table.concat(parts)),Enum.CompressionAlgorithm.Zstd)
		end
		-- One chain per page. Only a successful full target replaces a usable image.
		local alive=true
		local active: EditableImage?=nil
		local pending: EditableImage?=nil
		local retired: EditableImage?=nil
		local function retire()
			if retired then retired:Destroy();retired=nil end
		end
		local function stop()
			alive=false
			retire()
			if pending then pending:Destroy();pending=nil end
			if active then active:Destroy();active=nil end
		end
		page.Destroying:Once(stop)
		script.Destroying:Once(stop)
		local function valid():boolean
			return alive and page.Parent==family and family.Parent==script.Parent
		end
		local function recover(width:number,height:number,previousStep:number)
			local target=scales[1]
			local dimensions=Vector2.new(width/target,height/target)
			local function retry(attempt:number)
				task.delay(2^attempt,function()
					if not valid() then return end
					-- Only one additional page allocation can be in flight, even across yields.
					while upgrading and valid() do task.wait() end
					if not valid() then return end
					if not page:GetAttribute("Wanted") then
						page:SetAttribute("UpgradePending",nil)
						page:SetAttribute("AtlasRecovered",false)
						return
					end
					upgrading=true
					local ok,content=pcall(function()
						local candidate=assets:CreateEditableImage({Size=dimensions})
						if not candidate then return nil end
						pending=candidate
						local raw=decode()
						assert(buffer.readu16(raw,0)==width and buffer.readu16(raw,2)==height)
						local slice=os.clock()
						local rgba=Pixels.resize(raw,width,0,0,width,height,target,function()
							if os.clock()-slice>.005 then task.wait();slice=os.clock() end
							assert(valid())
						end)
						candidate:WritePixelsBuffer(Vector2.zero,dimensions,rgba)
						return Content.fromObject(candidate)
					end)
					if not ok or not content or not valid() or not page:GetAttribute("Wanted") then
						if pending then pending:Destroy();pending=nil end
						upgrading=false
						if valid() then
							if attempt<3 then retry(attempt+1) else
								page:SetAttribute("UpgradePending",nil)
								page:SetAttribute("AtlasRecovered",false)
							end
						end
						return
					end
					retired,active,pending=active,pending,nil
					for _,label in page:GetChildren() do
						if label:IsA("ImageLabel") then
							label.ImageRectOffset/=target/previousStep
							label.ImageRectSize/=target/previousStep
							label.ImageContent=content
							label:SetAttribute("FieldMarkup",nil)
						end
					end
					page:SetAttribute("TilePixels",128/target)
					page:SetAttribute("DisplayMode","EditableImage")
					page:SetAttribute("UpgradePending",nil)
					page:SetAttribute("AtlasRecovered",true)
					-- Deferred attribute listeners must finish before the old image is released.
					task.delay(.25,function()
						retire()
						upgrading=false
					end)
				end)
			end
			retry(1)
		end
		local function prepare()
			if started or page:GetAttribute("Wanted")~=true then return end
			started=true
			local image: EditableImage? = nil
			local w,h,used=0,0,1
			local ok, failure=pcall(function()
				local raw=decode()
				local width,height=buffer.readu16(raw,0),buffer.readu16(raw,2)
				w,h=width,height
				assert(width<=1024 and height<=1024 and buffer.len(raw)==4+width*height*4)
				local slice=os.clock()
				local function checkpoint()
					if os.clock()-slice>.005 then task.wait();slice=os.clock() end
				end
				for _,step in scales do
					local dimensions=Vector2.new(width/step,height/step)
					local allocated,candidate=pcall(function() return assets:CreateEditableImage({Size=dimensions}) end)
					if allocated and candidate then
						image=candidate
						used=step
						local rgba=Pixels.resize(raw,width,0,0,width,height,step,checkpoint)
						candidate:WritePixelsBuffer(Vector2.zero,dimensions,rgba)
						local content=Content.fromObject(candidate)
						for _,label in page:GetChildren() do
							if label:IsA("ImageLabel") then
								label.ImageRectOffset/=step
								label.ImageRectSize/=step
								label.ImageContent=content
							end
						end
						page:SetAttribute("TilePixels",128/step)
						page:SetAttribute("DisplayMode","EditableImage")
						return
					end
				end
				for _,label in page:GetChildren() do
					if label:IsA("ImageLabel") then
						local at=label.ImageRectOffset
						local rgba=Pixels.resize(raw,width,at.X,at.Y,128,128,4,checkpoint)
						label:SetAttribute("FieldMarkup",Pixels.markup(rgba,32))
					end
				end
				page:SetAttribute("TilePixels",32)
				page:SetAttribute("DisplayMode","NativeRaster")
			end)
			if not ok or not valid() then
				if image then image:Destroy() end
				if valid() then
					page:SetAttribute("Failure",tostring(failure))
					page:SetAttribute("Ready",false)
				end
				return
			end
			active=image
			local low=task.delay~=nil and (not image or used>scales[1])
			if low then page:SetAttribute("UpgradePending",true) end
			page:SetAttribute("Ready",true)
			if low then recover(w,h,used) end
		end
		page:GetAttributeChangedSignal("Wanted"):Connect(prepare)
		prepare()
	end
else
	local products = script.Parent:FindFirstChild("ProductIcons")
	if products then load(products) end
	load(script.Parent:WaitForChild("Icons"))
end
local console = script.Parent:FindFirstChild("ConsoleFrame")
if console then load(console) end

local prior=page:GetAttribute("TilePixels");local m=page:GetAttribute("DisplayMode")
local t=os.clock()
repeat task.wait(.1) until page:GetAttribute("AtlasRecovered")~=nil or os.clock()-t>18
local r={id=check.Name,mode=m,initial=prior,calls=calls,final=page:GetAttribute("TilePixels"),recovered=page:GetAttribute("AtlasRecovered"),rect=check.ImageRectOffset==source,elapsed=os.clock()-t}
root:Destroy()
return game.HttpService:JSONEncode(r)
