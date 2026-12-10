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

local products = script.Parent:FindFirstChild("ProductIcons")
if products then load(products) end
load(script.Parent:WaitForChild("Icons"))
local console = script.Parent:FindFirstChild("ConsoleFrame")
if console then load(console) end
