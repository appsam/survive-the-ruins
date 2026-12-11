--!strict
local Detail=require("./DetailPortrait")
local Pixels=require("./FieldPlatePixels")
local art=script.Parent
local library=art:WaitForChild("DetailPlates")
local encoding=game:GetService("EncodingService")
local assets=game:GetService("AssetService")
local function read(id:string):buffer?
	local folder=library:FindFirstChild(id)
	if not folder or folder:GetAttribute("InvalidDetail")==true then return nil end
	local ok,result=pcall(function()
		local chunks={}
		for _,child in folder:GetChildren() do
			if child:IsA("StringValue") then table.insert(chunks,child) end
		end
		table.sort(chunks,function(a,b) return a.Name<b.Name end)
		local pieces={}
		for _,chunk in chunks do
			table.insert(pieces,buffer.tostring(encoding:Base64Decode(buffer.fromstring(chunk.Value))))
		end
		local raw=encoding:DecompressBuffer(buffer.fromstring(table.concat(pieces)),Enum.CompressionAlgorithm.Zstd)
		assert(buffer.len(raw)==4+512*512*4 and buffer.readu16(raw,0)==512 and buffer.readu16(raw,2)==512)
		return raw
	end)
	if ok then return result end
	folder:SetAttribute("InvalidDetail",true)
	return nil
end
local function upload(raw:buffer,edge:number):EditableImage?
	local image:EditableImage?=nil
	local ok=pcall(function()
		local dims=Vector2.new(edge,edge)
		local candidate=assets:CreateEditableImage({Size=dims})
		if not candidate then return end
		image=candidate
		candidate:WritePixelsBuffer(Vector2.zero,dims,Pixels.resize(raw,512,0,0,512,512,512/edge))
	end)
	if not ok and image then image:Destroy();return nil end
	return image
end
local cache=Detail.cache({
	now=os.clock,
	later=function(delay,fn)
		local t=task.delay(delay,fn)
		return function() task.cancel(t) end
	end,
	read=read,upload=upload,drop=function(img) img:Destroy() end,
	report=function(key,value) library:SetAttribute(key,value) end,
})
script.Destroying:Once(cache.destroy)

Detail.install(function(parent:GuiObject,id:string,size:UDim2,position:UDim2,artIn:any?)
	local holder=Instance.new("Frame")
	holder.Name,holder.Size,holder.Position="DetailSurface",size,position
	holder.BackgroundTransparency,holder.ClipsDescendants=1,true
	holder:SetAttribute("ContentId",id)
	holder.Parent=parent
	local image=Instance.new("ImageLabel")
	image.Name,image.BackgroundTransparency,image.ScaleType="SelectedPortrait",1,Enum.ScaleType.Fit
	image.AnchorPoint,image.Position=Vector2.new(.5,.5),UDim2.fromScale(.5,.5)
	image.Visible,image.Parent=false,holder
	local compact=Instance.new("Frame")
	compact.Name,compact.BackgroundTransparency,compact.ClipsDescendants="CompactPortrait",1,true
	compact.AnchorPoint,compact.Position=image.AnchorPoint,image.Position
	compact.Parent=holder
	if artIn then artIn(compact,id,UDim2.fromScale(1,1),UDim2.fromOffset(0,0)) end
	local edge=0
	local function fit()
		local icon=compact:FindFirstChild("Art")
		local px=if icon then icon:GetAttribute("TilePixels") else nil
		local display,mini=Detail.displayEdges(holder.AbsoluteSize.X,holder.AbsoluteSize.Y,edge,if type(px)=="number" then px else nil)
		image.Size=UDim2.fromOffset(display,display)
		compact.Size=UDim2.fromOffset(mini,mini)
	end
	holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	local icon=compact:FindFirstChild("Art")
	if icon then icon:GetAttributeChangedSignal("TilePixels"):Connect(fit) end
	fit()
	local gone=false
	local function paint(texture:EditableImage?,pixels:number)
		if gone then return end
		edge=pixels
		image.ImageContent=if texture then Content.fromObject(texture) else Content.none
		image.Visible,compact.Visible=texture~=nil,texture==nil
		holder:SetAttribute("SourcePixels",pixels)
		fit()
	end
	local detach:(()->())?=nil
	local watchers:{RBXScriptConnection}={}
	local function clear()
		for _,watcher in watchers do watcher:Disconnect() end
		table.clear(watchers)
	end
	local ancestors:{Instance}={}
	local function refresh()
		if gone then return end
		local pos,area=holder.AbsolutePosition,holder.AbsoluteSize
		local left,top,right,bottom=pos.X,pos.Y,pos.X+area.X,pos.Y+area.Y
		local visible=holder:IsDescendantOf(game) and area.X>0 and area.Y>0
		for _,node in ancestors do
			if not visible then break end
			if node:IsA("GuiObject") then
				visible=node.Visible
				if visible and node.ClipsDescendants then
					local origin=node.AbsolutePosition
					local size=if node:IsA("ScrollingFrame") then node.AbsoluteWindowSize else node.AbsoluteSize
					visible=Detail.intersects(left,top,right,bottom,origin.X,origin.Y,size.X,size.Y)
					left,top=math.max(left,origin.X),math.max(top,origin.Y)
					right,bottom=math.min(right,origin.X+size.X),math.min(bottom,origin.Y+size.Y)
				end
			elseif node:IsA("LayerCollector") then visible=node.Enabled end
		end
		if visible and not detach then detach=cache.attach(id,paint)
		elseif not visible and detach then detach();detach=nil end
	end
	local queued=false
	local function changed()
		if queued or gone then return end
		queued=true
		task.defer(function() queued=false;refresh() end)
	end
	local function observe()
		if gone then return end
		clear()
		table.clear(ancestors)
		local node:Instance?=holder
		while node do
			table.insert(ancestors,node)
			if node:IsA("GuiObject") then
				for _,property in {"Visible","ClipsDescendants","AbsolutePosition","AbsoluteSize"} do
					table.insert(watchers,node:GetPropertyChangedSignal(property):Connect(changed))
				end
				if node:IsA("ScrollingFrame") then
					for _,property in {"AbsoluteWindowSize","CanvasPosition"} do
						table.insert(watchers,node:GetPropertyChangedSignal(property):Connect(changed))
					end
				end
			elseif node:IsA("LayerCollector") then
				table.insert(watchers,node:GetPropertyChangedSignal("Enabled"):Connect(changed))
			end
			node=node.Parent
		end
		refresh()
	end
	holder.AncestryChanged:Connect(observe)
	holder.Destroying:Once(function()
		gone=true
		clear()
		if detach then detach();detach=nil end
	end)
	observe()
end)
