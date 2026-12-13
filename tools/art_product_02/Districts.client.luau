-- Client-only district streaming for the unpublished review Place.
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
local pool=pack:WaitForChild("DistrictPool")
local index=http:JSONDecode(pool.Index.Value)
local mobile=game:GetService("UserInputService").TouchEnabled
local resident,geometry,textures,retry={},{},{},{}
local running=true
local map
local pending
local generation=0
local function retain(store,key,owned,create)
 if not owned[key] then
  local ref=store[key]
  if not ref then
   local instance=create()
   if not running then instance:Destroy();error("renderer retired") end
   ref={instance=instance,count=0}
   store[key]=ref
  end
  ref.count+=1
  owned[key]=true
 end
 return store[key].instance
end

local function release(store,owned)
 for key in owned do
  local ref=store[key]
  ref.count-=1
  if ref.count==0 then ref.instance:Destroy();store[key]=nil end
 end
end

local function retire(state)
 for _,c in state.connections do c:Disconnect() end
 for p,t in state.hidden do if p.Parent then p.Transparency=t end end
 state.model:Destroy()
 for _,s in state.styles do s:Destroy() end
 release(geometry,state.shapes)
 release(textures,state.textures)
end

local function texture(key,role)
 local im=index.images[key]
 local data=decode(if im.id then pack.Images[im.id] else pool.Images[key])
 local maximum=if role=="ColorMap" then 512 elseif role=="NormalMap" then 256 else 128
 if mobile then maximum/=2 end
 for _=1,4 do
  local step=math.max(1,math.ceil(math.max(im.w,im.h)/maximum))
  local w,h=math.max(1,math.floor(im.w/step)),math.max(1,math.floor(im.h/step))
  local image=assets:CreateEditableImage({Size=Vector2.new(w,h)})
  if image then
   local ok,err=pcall(function()
    local pixels=buffer.create(w*h*4)
    for y=0,h-1 do for x=0,w-1 do
     buffer.writeu32(pixels,(y*w+x)*4,buffer.readu32(data,(y*im.w+x)*step*4))
    end end
    image:WritePixelsBuffer(Vector2.zero,image.Size,pixels)
   end)
   if not ok then image:Destroy();error(err) end
   return image
  end
  maximum/=2
 end
 error("texture budget "..role)
end

local function style(state,material)
 if state.styles[material] then return state.styles[material] end
 local inputs={}
 for role,key in index.blocks[state.key].materials[material] do
  local image=retain(textures,key,state.textures,function() return texture(key,role) end)
  inputs[role]=Content.fromObject(image)
 end
 local look=assets:CreateSurfaceAppearanceAsync(inputs)
 if not running then look:Destroy();error("retired") end
 state.styles[material]=look
 return look
end

local function meshPart(r,data)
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
 return part
end

local function visible(state)
 local key=state.key
 local buildings=map:FindFirstChild("Buildings")
 local nodes=map:FindFirstChild("ResourceNodes")
 local function hide(p)
  if not p:IsA("BasePart") or state.hidden[p]~=nil then return end
  state.hidden[p]=p.Transparency
  p.Transparency=1
 end
 for _,group in {buildings,nodes} do
  for _,owner in group:GetChildren() do
   if owner.Name:sub(1,4)==key.."-" then
    for _,p in owner:GetDescendants() do hide(p) end
   end
  end
 end
 -- WornLine is decoration. Leave roads, floors, gates and collision properties intact.
 local terrain=map:FindFirstChild("Terrain")
 if terrain then
  for _,mark in terrain:GetChildren() do
   if mark.Name~="WornLine" or not mark:IsA("BasePart") then continue end
   for _,rect in index.blocks[key].roads do
    if math.abs(mark.Position.X-rect[1])<rect[3]/2 and math.abs(mark.Position.Z-rect[2])<rect[4]/2 then
     hide(mark);break
    end
   end
  end
 end
 for _,part in state.model:GetChildren() do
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
    table.insert(state.connections,wall:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(sync));sync()
   end
  end
 end
 state.model.Parent=workspace
end

local function targets()
 local camera=workspace.CurrentCamera
 local want={}
 if not camera then return want end
 local p=camera.CFrame.Position
 for key,zone in index.blocks do
  local x,z=zone.bounds[1],zone.bounds[3]
  local dx,dz=p.X-math.clamp(p.X,x[1],x[2]),p.Z-math.clamp(p.Z,z[1],z[2])
  local distance=math.sqrt(dx*dx+dz*dz)
  local old=resident[key]
  if distance<(if old then 220 else 180) then
   table.insert(want,{key=key,d=distance,score=distance-(if old then 8 else 0)})
  end
 end
 table.sort(want,function(a,b) return a.score<b.score or (a.score==b.score and a.key<b.key) end)
 while #want>2 do table.remove(want) end
 for rank,v in want do
  local old=resident[v.key]
  local high=rank==1 and not mobile and v.d<(if old and old.mode=="Optimized" then 100 else 80)
  v.mode=if high then "Optimized" else "Distant"
 end
 return want
end

local function wanted(state)
 if not running or generation~=state.generation then return false end
 for _,goal in targets() do
  if state.key==goal.key and state.mode==goal.mode then return true end
 end
 return false
end

local function build(state)
 local key,mode=state.key,state.mode
 local primary=key=="S01"
 local rows=http:JSONDecode(if primary then pack[mode].Manifest.Value else pool[key..mode].Value)
 local bytes=if primary then decode(pack[mode]) else nil
 local model=state.model
 model.Name="Art02"..key
 local total=0
 for i,r in rows do
  if i%6==1 then
   task.wait()
   if not wanted(state) then return false end
  end
  local look=style(state,r.mat)
  local part
  if primary then
   part=meshPart(r,bytes)
  else
   local template=retain(geometry,r.asset,state.shapes,function()
    return meshPart(r,decode(pool.Shapes[r.asset]))
   end)
   part=template:Clone()
  end
  part.Name=r.owner
  if r.owner=="S01-BL04" and r.layer=="FrontWall" and r.mat=="HERO • Market Street" then
   part:SetAttribute("RegisteredFrontSource",true)
  end
  part:SetAttribute("Layer",r.layer)
  part.CFrame=CFrame.new(table.unpack(r.center))
  look:Clone().Parent=part
  part.Parent=model
  total+=r.nf
 end
 if not wanted(state) then return false end
 model:SetAttribute("Triangles",total)
 model:SetAttribute("Mode",mode)
 return true
end

local function update()
 local goals=targets()
 local nextSet={}
 for _,goal in goals do nextSet[goal.key]=true end
 for key,state in resident do
  if not nextSet[key] then retire(state);resident[key]=nil end
 end
 for _,goal in goals do
  local key,mode=goal.key,goal.mode
  local old=resident[key]
  if old and old.mode==mode or os.clock()<(retry[key] or 0) then continue end
  local state={model=Instance.new("Model"),key=key,mode=mode,styles={},hidden={},connections={},
   textures={},shapes={},generation=generation}
  local started=os.clock()
  pending=state
  local ok,result=pcall(build,state)
  pending=nil
  if ok and result then
   -- No yield while swapping. Retain the existing visible LOD until all new parts exist.
   if old then retire(old);resident[key]=nil end
   ok,result=pcall(visible,state)
   if ok then
    resident[key]=state
    script:SetAttribute("Load_"..key,os.clock()-started)
    script:SetAttribute("Error_"..key,nil)
    retry[key]=nil
   end
  end
  if not ok or not resident[key] or resident[key]~=state then retire(state) end
  if not ok then
   retry[key]=os.clock()+6
   script:SetAttribute("Error_"..key,tostring(result))
   warn("[District]",key,result)
  end
  break
 end
 local ids={}
 for k,s in resident do table.insert(ids,k.."/"..s.mode) end
 table.sort(ids)
 script:SetAttribute("Resident",table.concat(ids,","))
 script:SetAttribute("Ready",#ids>0)
 script:SetAttribute("Mode",if resident.S01 then resident.S01.mode else "Original")
end

script.Destroying:Connect(function()
 running=false
 generation+=1
 for k,s in resident do retire(s);resident[k]=nil end
end)
workspace.ChildAdded:Connect(function(child)
 if child.Name=="RuinsDistrict" and child~=map then generation+=1 end
end)
while running do
 local world=workspace:FindFirstChild("RuinsDistrict")
 if world~=map then
  for k,state in resident do retire(state);resident[k]=nil end
  map=world
  table.clear(retry)
 end
 if map and map:FindFirstChild("Buildings") and map:FindFirstChild("ResourceNodes") then update() end
 task.wait(.3)
end
