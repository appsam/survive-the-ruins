-- In-memory QA only. No selection, entitlement, inventory or other game command.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService('RunService'):IsStudio())
local user=game.Players.LocalPlayer
local art=user.PlayerScripts.Client.art
local gui=user.PlayerGui
local renderer=require(art.DetailPortrait:Clone())
local ids={"AMMO-01","AMMO-02","AMMO-03","AMMO-04","AMMO-05","AMMO-06","ARMOR-01","ARMOR-02","ARMOR-03","ARMOR-04","ARMOR-05","ARMOR-06","ARMOR-07","ARMOR-08","BAG-01","BAG-02","BAG-03","BOSS-01","BOSS-02","BOSS-03","BOSS-04","BOT-01","BOT-01_THEME-01","BOT-01_THEME-02","BOT-01_THEME-03","BOT-02","BOT-02_THEME-01","BOT-02_THEME-02","BOT-02_THEME-03","BOT-03","BOT-03_THEME-01","BOT-03_THEME-02","BOT-03_THEME-03","BOT-04","BOT-04_THEME-01","BOT-04_THEME-02","BOT-04_THEME-03","BOT-05","BOT-05_THEME-01","BOT-05_THEME-02","BOT-05_THEME-03","BOT-06","BOT-06_THEME-01","BOT-06_THEME-02","BOT-06_THEME-03","ELE-01","ELE-02","ELE-03","ELE-04","ELE-05","ELE-06","ELE-09","ENEMY-BOSS-A","ENEMY-BOSS-B","ENEMY-BREAKER","ENEMY-BRUTE","ENEMY-RUNNER","ENEMY-SPITTER","ENEMY-WALKER","FAC-01","FAC-02","FAC-03","FAC-04","FAC-05","FAC-06","FAC-07","FAC-08","FAC-09","FAC-10","FAC-11","FAC-12","FAC-13","FAC-14","FAC-15","FAC-16","FAC-17","FAC-18","FAC-19","FAC-20","FAC-21","FOOD-01","FOOD-02","FOOD-03","FOOD-04","FOOD-05","FOOD-06","FOOD-07","FOOD-08","FOOD-09","FOOD-10","FOOD-11","FOOD-12","FOOD-13","FOOD-14","FOOD-15","FOOD-16","FUEL-01","MAT-01","MAT-02","MAT-03","MAT-04","MAT-05","MAT-06","MAT-07","MAT-08","MAT-09","MAT-10","MAT-12","MEC-01","MEC-03","MEC-05","MEC-06","MEC-07","MEC-08","MEC-09","MEC-11","MED-01","MED-02","MED-03","MED-04","MED-05","MED-06","MELEE-01","MELEE-02","MELEE-03","MELEE-04","MELEE-05","MELEE-06","MELEE-07","MELEE-08","MELEE-09","MELEE-10","PRC-01","PRC-02","PRC-04","PRC-05","PRC-06","PRC-08","PRC-10","RANGED-01","RANGED-02","RANGED-03","RANGED-04","RANGED-05","RANGED-06","RANGED-07","RANGED-08","RANGED-09","SHOE-01","SHOE-02","SHOE-03","SHOE-04","SHOE-05","SHOE-06","THEME-01","THEME-02","THEME-03","TOOL-01","TOOL-02","TOOL-03","TOOL-04","TOOL-05","TOOL-06","TOOL-07","TOOL-08"}
local screen=Instance.new("ScreenGui")
screen.Name="ImageProbe02"
screen.DisplayOrder=9100
screen.Parent=gui
local frame=Instance.new("Frame")
frame.BackgroundColor3=Color3.fromRGB(38,47,48)
frame.BorderSizePixel=0
frame.Size=UDim2.fromOffset(730,276)
frame.Position=UDim2.new(.5,-365,.5,-138)
frame.Parent=screen
task.delay(140,function() if screen.Parent then screen:Destroy() end end)
do
--!strict
local registered:any = require(art.Pilot02.Entry)
local Detail=renderer
local Pixels=require(art.FieldPlatePixels)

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
screen.Destroying:Once(cache.destroy)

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
		if visible and not detach then
            if registered.enabled then
                detach=registered.detail(id,function() return cache.attach(id,paint) end,function(uri:string)
                    if gone or not holder.Parent or holder:GetAttribute("ContentId")~=id then return end
                    edge=512
                    image.Image=uri
                    image.Visible,compact.Visible=true,false
                    holder:SetAttribute("SourcePixels",edge)
                    fit()
                end)
            else detach=cache.attach(id,paint) end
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

end
task.spawn(function()
 local records={}
 for i,id in ids do
  local original=assert(art.FieldPlates:FindFirstChild(id,true))
  local page=original.Parent
  page:SetAttribute("Wanted",true)
  local limit=os.clock()+5
  repeat task.wait(.05) until page:GetAttribute("Ready") or os.clock()>limit
  if (i-1)%50==0 then
   for _,old in frame:GetChildren() do if old:IsA("ImageLabel") then old:Destroy() end end
  end
  local icon=original:Clone()
  icon.Parent=frame
  icon.Visible=true
  icon.AnchorPoint=Vector2.zero
  icon.Position=UDim2.fromOffset(9+49*((i-1)%10),12+50*math.floor(((i-1)%50)/10))
  icon.Size=UDim2.fromOffset(45,45)
  local old=frame:FindFirstChild("DetailSurface")
  if old then old:Destroy() end
  renderer.bind(frame,id,UDim2.fromOffset(206,206),UDim2.fromOffset(509,28),nil)
  local holder=frame:WaitForChild("DetailSurface",2)
  limit=os.clock()+2
  repeat task.wait(.05) until (holder and holder:GetAttribute("SourcePixels")) or os.clock()>limit
  table.insert(records,{id=id,page=page.Name,slot=page:GetAttribute("TilePixels"),mode=page:GetAttribute("DisplayMode"),
   source=holder and holder:GetAttribute("SourcePixels"),visible=holder and holder.SelectedPortrait.Visible})
  gui:SetAttribute("AP03Detail",game.HttpService:JSONEncode(records)); if i%50==0 then task.wait(1.5) end
 end
end)
return #ids
