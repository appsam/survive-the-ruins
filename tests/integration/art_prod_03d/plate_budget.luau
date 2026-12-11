-- This file is assembled with the actual product functions by plate_budget_check.py.
local pixels=require("./FieldPlatePixels")
local rgba=buffer.create(4+16)
-- One opaque blue pixel on transparent red must remain blue at quarter alpha.
for j=0,3 do buffer.writeu32(rgba,4+j*4,if j==0 then 0xffff0000 else 0x000000ff) end
assert(buffer.readu32(pixels.resize(rgba,2,0,0,2,2,2,nil),0)==0x40ff0000)
assert(buffer.tostring(pixels.resize(rgba,2,0,0,2,2,1,nil))==buffer.tostring(rgba):sub(5))

local function signal()
	local listeners={}
	local s={}
	function s:Connect(fn)
		local key={}
		listeners[key]=fn
		return {Disconnect=function()listeners[key]=nil end}
	end
	function s:Once(fn)
		local link
		link=self:Connect(function(...)link:Disconnect();fn(...)end)
		return link
	end
	function s:fire(...)
		for _,fn in table.clone(listeners) do fn(...) end
	end
	return s
end
local mt={}
mt.__index=mt
mt.__div=function(v,n)return setmetatable({X=v.X/n,Y=v.Y/n},mt) end
local Vector2={new=function(x,y)return setmetatable({X=x,Y=y},mt) end}
Vector2.zero=Vector2.new(0,0)
local UDim2={fromScale=function(x,y)return{x=x,y=y}end,fromOffset=function(x,y)return{x=x,y=y}end}
local Enum={CompressionAlgorithm={Zstd=1},ScaleType={Fit=1},Font={Code=1},
	TextXAlignment={Center=1},TextYAlignment={Center=1},AspectType={FitWithinMaxSize=1}}
local nativeLabels=0
local layouts={}
local function node(kind,name)
	local n={ClassName=kind,Name=name,AbsoluteSize=Vector2.new(58,58),children={},attrs={},signals={},Destroying=signal()}
	function n:GetChildren()return self.children end
	function n:IsA(x)return self.ClassName==x end
	function n:FindFirstChild(x,recursive)
		for _,child in self.children do
			if child.Name==x then return child end
			if recursive then local named=child:FindFirstChild(x,true);if named then return named end end
		end
		return nil
	end
	function n:WaitForChild(x)return assert(self:FindFirstChild(x))end
	function n:GetAttribute(x)return self.attrs[x] end
	function n:GetAttributeChangedSignal(x)
		if not self.signals[x] then self.signals[x]=signal() end
		return self.signals[x]
	end
	n.GetPropertyChangedSignal=n.GetAttributeChangedSignal
	function n:SetAttribute(x,val)
		if self.attrs[x]==val then return end
		self.attrs[x]=val;self:GetAttributeChangedSignal(x):fire()
	end
	function n:Clone()
		local clone=node(self.ClassName,self.Name)
		clone.ImageRectOffset=self.ImageRectOffset;clone.ImageRectSize=self.ImageRectSize
		clone.ImageContent=self.ImageContent;clone.attrs=table.clone(self.attrs)
		return clone
	end
	function n:Destroy()self.Destroying:fire();self.Parent=nil end
	return n
end
local function append(p,v)v.Parent=p;table.insert(p.children,v);return v end
local Instance={new=function(class)
	if class=="TextLabel" then nativeLabels+=1 end
	local n=node(class,class)
	if class=="UIScale" then table.insert(layouts,n) end
	return n
end}
local script=node("LocalScript","Atlas")
local art=node("Folder","art")
local client=node("Folder","client")
append(client,art)
local bootstrap=node("LocalScript","Bootstrap");bootstrap.Parent=client
script.Parent=art
local family=append(art,node("Folder","FieldPlates"))
local page=append(family,node("Folder","Page1"))
local encoded=append(page,node("StringValue","Pixels01"))
encoded.Value="packet"
local plate=append(page,node("ImageLabel","MAT-01"))
plate.ImageRectOffset=Vector2.new(128,0);plate.ImageRectSize=Vector2.new(128,128)
local raw=buffer.create(4+1024*128*4)
buffer.writeu16(raw,0,1024);buffer.writeu16(raw,2,128)
for y=0,127 do for x=128,255 do buffer.writeu32(raw,4+(y*1024+x)*4,0xff563412) end end
local decodes=0
local enc={Base64Decode=function(_,value)return value end,DecompressBuffer=function()decodes+=1;return raw end}
local allocated={}
local assets={}
function assets:CreateEditableImage(options)
	local size=options.Size
	table.insert(allocated,size.X)
	if size.X>budget then return nil end
	local image={Destroy=function()end}
	function image:WritePixelsBuffer(_,dim,data)
		assert(dim.X==size.X and dim.Y==size.Y and buffer.len(data)==dim.X*dim.Y*4)
		assert(buffer.readu32(data,(128/step)*4)==0xff563412)
		self.written=true
	end
	return image
end
local Content={fromObject=function(x)assert(x.written);return x end}
local game={GetService=function(_,key)
	return if key=="AssetService" then assets elseif key=="EncodingService" then enc else {TouchEnabled=touch,KeyboardEnabled=not touch} end}
local task={wait=function()end}

local function bind(parent)
	local script=bootstrap
	--@ARTIN
	assert(artIn(parent,"MAT-01",UDim2.fromScale(1,1),UDim2.fromScale(0,0)))
end
-- Capture the actual ImageLabel clone, before and after the loader publishes Ready.
local clones={}
local original=plate.Clone
function plate:Clone()
	local c=original(self);table.insert(clones,c);return c
end
local parent=node("Frame","Parent");parent.Parent=client
bind(parent)
assert(not page:GetAttribute("Ready") and page:GetAttribute("Wanted"))
do
--@ATLAS
end
bind(parent)
assert(page:GetAttribute("Ready")==true and decodes==1)
assert(clones[1]~=clones[2])
for _,tile in clones do
	assert(tile:GetAttribute("IconFamily")=="FieldPlate03")
	if step~=0 then
		assert(tile.ImageRectSize.X==128/step and tile.ImageRectSize.Y==128/step)
		assert(tile.ImageRectOffset.X==128/step and tile.ImageRectOffset.Y==0)
		assert(tile.ImageContent==plate.ImageContent and tile.ImageContent==clones[1].ImageContent)
		assert(page:GetAttribute("TilePixels")==128/step)
	else
		local markup=plate:GetAttribute("FieldMarkup")
		assert(type(markup)=="string" and string.find(markup,"█",1,true))
		assert(string.find(markup,'<font color="#133353">',1,true))
		assert(tile:GetAttribute("DisplayMode")=="NativeRaster")
	end
end
assert(nativeLabels==(if step==0 then 2 else 0),"only one native fallback label per visible copy")
if step==0 then
	for i,tile in clones do
		local scale=layouts[i]
		local label=scale.Parent
		assert(label.Parent==tile and tile.ClipsDescendants and label.ClipsDescendants)
		assert(label.TextSize==24 and label.TextWrapped==false and not label.TextScaled)
		assert(math.abs(label.Size.x*scale.Scale-58)<.001 and label.Size.y*scale.Scale<=58)
		tile.AbsoluteSize=Vector2.new(200,128)
		tile:GetPropertyChangedSignal("AbsoluteSize"):fire()
		assert(math.abs(label.Size.x*scale.Scale-128)<.001 and label.Size.y*scale.Scale<=128)
	end
end
assert(allocated[1]==(if touch then 512 else 1024))
print("PASS",budget,"touch",touch,"attempts",table.concat(allocated,","),"mode",page:GetAttribute("DisplayMode"),"tile",page:GetAttribute("TilePixels"))
