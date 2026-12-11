--!strict
-- The fallback in the inventory uses the same 3D model when the device's editable-image budget is exhausted.
local assets = game:GetService("AssetService")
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
	-- Packed pages reserve device image memory only when their first item is shown.
	for _, page in family:GetChildren() do
		local started = false
		local function prepare()
			if started or page:GetAttribute("Wanted") ~= true then return end
			started = true
			local ok, result = pcall(function()
				local chunks = {}
				for _, value in page:GetChildren() do
					if value:IsA("StringValue") then table.insert(chunks, value) end
				end
				table.sort(chunks, function(a,b) return a.Name < b.Name end)
				local parts = {}
				for _, chunk in chunks do
					table.insert(parts, buffer.tostring(encoding:Base64Decode(buffer.fromstring(chunk.Value))))
				end
				local raw = encoding:DecompressBuffer(buffer.fromstring(table.concat(parts)), Enum.CompressionAlgorithm.Zstd)
				local width, height = buffer.readu16(raw,0), buffer.readu16(raw,2)
				assert(width <= 1024 and height <= 1024 and buffer.len(raw) == 4 + width*height*4)
				local rgba = buffer.create(width*height*4)
				buffer.copy(rgba,0,raw,4)
				local image = assert(assets:CreateEditableImage({Size=Vector2.new(width,height)}))
				image:WritePixelsBuffer(Vector2.zero,Vector2.new(width,height),rgba)
				return image
			end)
			if ok then
				local content = Content.fromObject(result)
				for _, label in page:GetChildren() do
					if label:IsA("ImageLabel") then label.ImageContent = content end
				end
				script.Destroying:Once(function() result:Destroy() end)
			else
				page:SetAttribute("Failure",tostring(result))
			end
			page:SetAttribute("Ready",ok)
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
