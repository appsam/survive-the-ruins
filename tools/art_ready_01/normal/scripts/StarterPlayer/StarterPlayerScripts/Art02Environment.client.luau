-- Client-only S01 presentation for the unpublished review Place.
local Run=game:GetService("RunService")
if not Run:IsStudio() or game.PlaceId~=0 or game.GameId~=0 then return end
local assets=game:GetService("AssetService")
local encoding=game:GetService("EncodingService")
local http=game:GetService("HttpService")
local pack=script:WaitForChild("Art02Geometry")
local function decode(folder)
 local chunks={}
 for _,c in folder:GetChildren() do
  local n=tonumber(c.Name)
  if n then chunks[n]=c.Value end
 end
 return encoding:DecompressBuffer(encoding:Base64Decode(buffer.fromstring(table.concat(chunks))),Enum.CompressionAlgorithm.Zstd)
end
local appearances={}
local textures={}
local liveImages={}
local active
local originals={}
local connections={}
local map
local current="Original"
local setMode
local function restore()
 for _,c in connections do c:Disconnect() end
 table.clear(connections)
 for p,t in originals do if p.Parent then p.Transparency=t end end
 table.clear(originals)
 if active then active:Destroy();active=nil end
 current="Original"
end
local function surfaces()
 local files=http:JSONDecode(pack.MaterialManifest.Value)
 local ms,sizes={},{}
 local started=os.clock()
 for _,role in {"ColorMap","NormalMap","RoughnessMap","MetalnessMap"} do
  for _,channels in files.materials do
   local id=channels[role]
   if not id or sizes[id] then continue end
   local im=files.images[id]
   local t=os.clock()
   local data=decode(pack.Images[id])
   local reduced=game:GetService("UserInputService").TouchEnabled
   local divisors=if role=="ColorMap" and not reduced then {1,2,4,8} elseif role=="NormalMap" and not reduced then {2,4,8} else {4,8}
   for _,factor in divisors do
    local w,h=math.max(1,math.floor(im.w/factor)),math.max(1,math.floor(im.h/factor))
    local image=assets:CreateEditableImage({Size=Vector2.new(w,h)})
    if image then
     local pixels=data
     if factor>1 then
      pixels=buffer.create(w*h*4)
      for y=0,h-1 do for x=0,w-1 do
       buffer.writeu32(pixels,(y*w+x)*4,buffer.readu32(data,((y*factor)*im.w+x*factor)*4))
      end end
     end
     image:WritePixelsBuffer(Vector2.zero,image.Size,pixels)
     textures[id]=Content.fromObject(image);table.insert(liveImages,image)
     sizes[id]={w,h};break
    end
   end
   sizes[id]=sizes[id] or {0,0}
   ms[id]=(os.clock()-t)*1000
  end
 end
 for name,channels in files.materials do
  local inputs={}
  for channel,id in channels do if textures[id] then inputs[channel]=textures[id] end end
  assert(inputs.ColorMap,"missing color map: "..name)
  appearances[name]=assets:CreateSurfaceAppearanceAsync(inputs)
 end
 script:SetAttribute("TextureSizes",http:JSONEncode(sizes))
 script:SetAttribute("TextureMs",http:JSONEncode(ms))
 script:SetAttribute("TextureSeconds",os.clock()-started)
end
local function build(mode)
 local f=pack[mode];local rows=http:JSONDecode(f.Manifest.Value);local data=decode(f)
 local model=Instance.new("Model");model.Name="Art02S01"
 local total=0
 local ok,err=pcall(function()
  for index,r in rows do
   local mesh=assert(assets:CreateEditableMesh(),"editable mesh budget")
   local good,part=pcall(function()
    local vs,ns,us,vi,ni,ui={},{},{},{},{},{}
    local off=r.offset
    local function vec(at)return Vector3.new(buffer.readf32(data,at),buffer.readf32(data,at+4),buffer.readf32(data,at+8)) end
    for i=1,r.nv do
     local pos=vec(off);local n=vec(off+12);local uv=Vector2.new(buffer.readf32(data,off+24),buffer.readf32(data,off+28))
     vi[pos]=vi[pos] or mesh:AddVertex(pos);ni[n]=ni[n] or mesh:AddNormal(n);ui[uv]=ui[uv] or mesh:AddUV(uv)
     vs[i],ns[i],us[i]=vi[pos],ni[n],ui[uv];off+=32
    end
    for _=1,r.nf do
     local a,b,c=buffer.readu32(data,off)+1,buffer.readu32(data,off+4)+1,buffer.readu32(data,off+8)+1
     local face=mesh:AddTriangle(vs[a],vs[b],vs[c]);mesh:SetFaceNormals(face,{ns[a],ns[b],ns[c]});mesh:SetFaceUVs(face,{us[a],us[b],us[c]});off+=12
    end
    local status,baked=assets:CreateDataModelContentAsync(Content.fromObject(mesh))
    assert(status==Enum.CreateContentResult.Success,tostring(status))
    return assets:CreateMeshPartAsync(baked)
   end)
   mesh:Destroy()
   if not good then error(part) end
   part.Anchored=true;part.CanCollide=false;part.CanTouch=false;part.CanQuery=false
   part.DoubleSided=true;part.Color=Color3.new(1,1,1);part.Name=r.owner
   part:SetAttribute("Layer",r.layer);part.CFrame=CFrame.new(table.unpack(r.center));appearances[r.mat]:Clone().Parent=part
   part.Parent=model; total+=r.nf
   if index%12==0 then task.wait() end
  end
 end)
 if not ok then model:Destroy();error(err) end
 model:SetAttribute("Triangles",total);model:SetAttribute("Mode",mode)
 return model
end
local function show(model)
 local buildings=map:WaitForChild("Buildings");local nodes=map:WaitForChild("ResourceNodes")
 for _,group in {buildings,nodes} do
  for _,owner in group:GetChildren() do
   if owner.Name:match("^S01%-") then
    for _,p in owner:GetDescendants() do
     if p:IsA("BasePart") then originals[p]=p.Transparency;p.Transparency=1 end
    end
   end
  end
 end
 for _,part in model:GetChildren() do
  local layer=part:GetAttribute("Layer")
  local house=buildings:FindFirstChild(part.Name)
  if house and (layer=="roof" or layer:find("Wall")) then
   local wall,distance=nil,math.huge
   for _,src in house:GetChildren() do
    if not src:IsA("BasePart") then continue end
    local eligible=(layer=="roof" and src.Name:find("Roof",1,true)) or
     (layer=="RearWall" and src.Name=="RearWall") or
     (layer=="FrontWall" and (src.Name=="FrontPier" or src.Name=="Lintel")) or
     ((layer=="EastWall" or layer=="WestWall") and src.Name=="SideWall")
    if eligible then
     local d=(src.Position-part.Position).Magnitude
     if d<distance then distance=d;wall=src end
    end
   end
   if wall then
    local function sync() part.LocalTransparencyModifier=wall.LocalTransparencyModifier end
    table.insert(connections,wall:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(sync));sync()
   end
  end
 end
 model.Parent=workspace;active=model
end
local busy=false
setMode=function(mode)
 assert(mode=="Original" or pack:FindFirstChild(mode),"unavailable review mode")
 assert(not busy,"switch already in progress")
 busy=true
 local t=os.clock()
 local ok,result=pcall(function()
  local nextModel=if mode~="Original" then build(mode) else nil
  restore()
  if nextModel then show(nextModel) end
  current=mode
  script:SetAttribute("Mode",mode);script:SetAttribute("BuildSeconds",os.clock()-t)
  return if active then {triangles=active:GetAttribute("Triangles"),parts=#active:GetChildren()} else {parts=0,triangles=0}
 end)
 busy=false
 if not ok then script:SetAttribute("SwitchFailure",tostring(result));error(result) end
 return result
end
local ok,err=pcall(function()
 map=workspace:WaitForChild("RuinsDistrict")
 surfaces()
 local bounds=http:JSONDecode(pack.Bounds.Value)
 local function desired()
  local cam=workspace.CurrentCamera
  if not cam then return "Distant" end
  local p=cam.CFrame.Position
  local nearest=Vector3.new(math.clamp(p.X,bounds[1][1],bounds[1][2]), math.clamp(p.Y,bounds[2][1],bounds[2][2]),math.clamp(p.Z,bounds[3][1],bounds[3][2]))
  return if (p-nearest).Magnitude > (if current=="Optimized" then 100 else 80) or game:GetService("UserInputService").TouchEnabled then "Distant" else "Optimized"
 end
 local first=pcall(setMode,desired())
 script:SetAttribute("Ready",first)
 local nextCheck=0
 Run.Heartbeat:Connect(function()
  if busy or os.clock()<nextCheck then return end
  nextCheck=os.clock()+1
  local mode=desired()
  if mode~=current then
   local success=pcall(setMode,mode)
   if success then script:SetAttribute("Ready",true);script:SetAttribute("SwitchFailure",nil) else nextCheck=os.clock()+5 end
  end
 end)
 workspace.ChildAdded:Connect(function(child)
  if child.Name=="RuinsDistrict" and child~=map then
   local last=current;map=child;task.defer(setMode,last)
  end
 end)
 script:SetAttribute("Ready",active~=nil)
end)
if not ok then restore();script:SetAttribute("Failure",tostring(err));warn("[ART02-ENV]",err) end
script.Destroying:Connect(function()
 restore()
 for _,s in appearances do s:Destroy() end
 for _,img in liveImages do img:Destroy() end
end)
