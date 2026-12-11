-- Local presentation adapter for C's fitted survivor geometry.
local A=game:GetService("AssetService")
local E=game:GetService("EncodingService")
local H=game:GetService("HttpService")
local R=game:GetService("RunService")
if not R:IsStudio() or game.PlaceId~=0 then return end
local rep=script
local index=H:JSONDecode(rep.Index.Value)
local sizes=H:JSONDecode(rep.Fit.Value)
local player=game.Players.LocalPlayer
local stage=Instance.new("Folder")
local parts,looks={},{}
local proof={actualSegments=0,sourceTriangles=0}
local function decode(folder)
    local chunks={}
    for _,v in folder:GetChildren() do chunks[tonumber(v.Name)+1]=v.Value end
    return E:Base64Decode(buffer.fromstring(table.concat(chunks)))
end
local function meshPart(name)
    local m=assert(A:CreateEditableMesh(),"avatar editable mesh budget")
    local ok,result=pcall(function()
    local buf=decode(rep.Geometry[name])
    local n,ni=buffer.readu32(buf,0),buffer.readu32(buf,4)
    local v,no,uv={},{},{}
    local posIDs,nIDs,uIDs={},{},{}
    for i=1,n do
        local o=8+(i-1)*32
        local function f(j) return buffer.readf32(buf,o+j*4) end
        local p=Vector3.new(f(0),f(1),f(2));local normal=Vector3.new(f(3),f(4),f(5));local st=Vector2.new(f(6),f(7))
        posIDs[p]=posIDs[p] or m:AddVertex(p);nIDs[normal]=nIDs[normal] or m:AddNormal(normal);uIDs[st]=uIDs[st] or m:AddUV(st)
        v[i]=posIDs[p];no[i]=nIDs[normal];uv[i]=uIDs[st]
    end
    local off=8+n*32
    for i=1,ni,3 do
        local a,b,c=buffer.readu16(buf,off)+1,buffer.readu16(buf,off+2)+1,buffer.readu16(buf,off+4)+1;off+=6
        local face=m:AddTriangle(v[a],v[b],v[c]);m:SetFaceUVs(face,{uv[a],uv[b],uv[c]});m:SetFaceNormals(face,{no[a],no[b],no[c]})
    end
    assert(#m:GetFaces()==index[name].tris)
    local status,baked=A:CreateDataModelContentAsync(Content.fromObject(m));assert(status==Enum.CreateContentResult.Success)
    return A:CreateMeshPartAsync(baked)
    end)
    m:Destroy()
    if not ok then error(result) end
    local ob=result
    ob.Name=name;ob.Anchored=true;ob.CanCollide=false;ob.CanTouch=false;ob.CanQuery=false;ob.Massless=true;ob.Color=Color3.new(1,1,1)
    looks[index[name].surface]:Clone().Parent=ob
    ob.Parent=stage;parts[name]=ob
    proof.actualSegments+=1;proof.sourceTriangles+=index[name].tris
end

local maps={}
local images={}
local function material()
 if looks.Workwear then return end
 local made={}
 local ok,surface=pcall(function()
  local maps={}
  for _,f in rep.Maps:GetChildren() do
   local channel=f.Name:match("%.(%w+)$")
   local buf=decode(f);local edge=math.sqrt(buffer.len(buf)/4)
   local side=math.min(edge, if channel=="ColorMap" then 512 else 256)
   local im
   while side>=64 and not im do
    im=A:CreateEditableImage({Size=Vector2.new(side,side)})
    if not im then side=math.floor(side/2) end
   end
   assert(im,"avatar editable image budget")
   local sample=buf
   if side~=edge then
    sample=buffer.create(side*side*4)
    for y=0,side-1 do for x=0,side-1 do
     local i=(math.floor(y*edge/side)*edge+math.floor(x*edge/side))*4
     buffer.writeu32(sample,(y*side+x)*4,buffer.readu32(buf,i))
    end end
   end
   im:WritePixelsBuffer(Vector2.zero,im.Size,sample)
   maps[channel]=Content.fromObject(im);table.insert(made,im)
  end
  return A:CreateSurfaceAppearanceAsync(maps)
 end)
 if not ok then for _,im in made do im:Destroy() end;error(surface) end
 looks.Workwear=surface;images=made
end
local themed=false
local bound,originals,links=nil,{},{}
local built={}
local function release()
 if bound then bound:Destroy();bound=nil end
 for part,previous in originals do if part.Parent then part.LocalTransparencyModifier=previous end end
 table.clear(originals);table.clear(links)
end
game:GetService("ReplicatedStorage"):WaitForChild("CoreRemotes"):WaitForChild("GameplayView").OnClientEvent:Connect(function(v)
 local w=v.wardrobe
 themed=w and w.equipped and w.owned and w.owned[w.equipped.PLAYER or ""]==true or false
end)
local function prepare(c,kind)
 material()
 if not built[kind] then
  for name in sizes[kind] do
   if name~="HumanoidRootPart" and not parts[kind.."."..name] then meshPart(kind.."."..name) end
  end
  built[kind]=true
 end
 local bind={}
 for name,sz in sizes[kind] do
  if name=="HumanoidRootPart" then continue end
  local body=c:FindFirstChild(name)
  if not body or not body:IsA("BasePart") then return false end
  local id=kind.."."..name
  table.insert(bind,{body=body,shape=parts[id],size=Vector3.new(table.unpack(sz)),center=Vector3.new(table.unpack(index[id].center))})
 end
 release()
 bound=Instance.new("Model");bound.Name="HeroSurvivor"
 for _,v in bind do
  local shell=v.shape:Clone();local scale=v.body.Size/v.size
  if v.body.Name=="Head" then scale=Vector3.one*math.min(scale.Y,scale.Z) end
  shell.Size*=scale
  local offset=CFrame.Angles(0,math.pi,0)*CFrame.new(v.center*scale)
  shell.CFrame=v.body.CFrame*offset;shell.Parent=bound
  table.insert(links,{source=v.body,shell=shell,offset=offset})
 end
 for _,object in c:GetDescendants() do
  if object:IsA("BasePart") or object:IsA("Decal") then originals[object]=object.LocalTransparencyModifier;object.LocalTransparencyModifier=1 end
 end
 bound:SetAttribute("Rig",kind);bound:SetAttribute("Segments",#bind);bound.Parent=workspace
 return true
end
local last=nil
task.spawn(function()
 while script.Parent do
  local c=player.Character
  local hum=c and c:FindFirstChildOfClass("Humanoid")
  if not hum or themed then release();last=nil
  elseif last~=c or not bound then
   local ok,ready=pcall(prepare,c,hum.RigType.Name)
   if ok and ready then last=c;script:SetAttribute("Failure",nil)
   elseif not ok then script:SetAttribute("Failure",tostring(ready));task.wait(4) end
  end
  task.wait(.2)
 end
end)
local draw=R.PreRender:Connect(function()
 for _,v in links do if v.source.Parent then v.shell.CFrame=v.source.CFrame*v.offset end end
end)
script.Destroying:Connect(function()draw:Disconnect();release();stage:Destroy();if looks.Workwear then looks.Workwear:Destroy() end;for _,im in images do im:Destroy() end end)
