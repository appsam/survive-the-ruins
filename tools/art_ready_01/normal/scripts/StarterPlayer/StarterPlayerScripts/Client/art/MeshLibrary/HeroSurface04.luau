--!strict
-- Offline Studio renderer for six frozen C assets. All returned objects are presentation only.
local Assets=game:GetService("AssetService")
local Encoding=game:GetService("EncodingService")
local names={"Body","Head","Left","Right","ArmL","ArmR"}
local function unpackFolder(folder:Instance):buffer
    local chunks={}
    for _,v in folder:GetChildren() do
        chunks[assert(tonumber(v.Name))+1]=(v :: StringValue).Value
    end
    return Encoding:Base64Decode(buffer.fromstring(table.concat(chunks)))
end
local images:{EditableImage}={}
local surface:SurfaceAppearance?=nil
local loading=false
local function style():SurfaceAppearance
    while loading do task.wait() end
    if surface then return surface end
    loading=true
    local ok,look=pcall(function()
        local maps={}
        for _,v in script.Maps:GetChildren() do
            local im=assert(Assets:CreateEditableImage({Size=Vector2.new(512,512)}),"editable image budget")
            table.insert(images,im);im:WritePixelsBuffer(Vector2.zero,im.Size,unpackFolder(v));maps[v.Name]=Content.fromObject(im)
        end
        local result=Assets:CreateSurfaceAppearanceAsync(maps);result.EmissiveStrength=.32
        return result
    end)
    loading=false
    if not ok then
        for _,im in images do im:Destroy() end;table.clear(images);error(tostring(look),0)
    end
    surface=look;return look
end
local function decode(group:Instance,lod:string,sha:string,rest:{{number}})
    assert((group:FindFirstChild(lod.."SHA") :: StringValue).Value==sha,"C04 source SHA mismatch")
    local look=style();local buf=unpackFolder(assert(group:FindFirstChild(lod)))
    local n,f=buffer.readu32(buf,0),buffer.readu32(buf,4)
    assert(f%3==0 and buffer.len(buf)==20+n*33+f*2)
    local center=Vector3.new(buffer.readf32(buf,8),buffer.readf32(buf,12),buffer.readf32(buf,16))
    local mesh=Assets:CreateEditableMesh();if not mesh then error("editable mesh budget",0) end
    local part:MeshPart?=nil
    local ok,reason=pcall(function()
        local verts,normals,uvs={},{},{}
        local byJoint,normalIds,uvIds={},{},{}
        local bones,binds={},{}
        for i,b in rest do
            local bind=CFrame.new(Vector3.new(b[1],b[2],b[3])-center)
            binds[i]=bind
            local props:any={Name=names[i],Virtual=false,CFrame=bind}
            if i>1 then props.ParentId=bones[1] end
            bones[i]=mesh:AddBone(props)
        end
        for i=1,n do
            local o=20+(i-1)*33
            local function v(j:number):number return buffer.readf32(buf,o+4*j) end
            local point=Vector3.new(v(0),v(1),v(2))-center
            local normal=Vector3.new(v(3),v(4),v(5));local uv=Vector2.new(v(6),v(7))
            local joint=buffer.readu8(buf,o+32)
            byJoint[joint]=byJoint[joint] or {}
            local vid=byJoint[joint][point]
            if not vid then
                vid=mesh:AddVertex(point);byJoint[joint][point]=vid
                if joint>0 then mesh:SetVertexBones(vid,{bones[joint]});mesh:SetVertexBoneWeights(vid,{1}) end
            end
            normalIds[normal]=normalIds[normal] or mesh:AddNormal(normal)
            uvIds[uv]=uvIds[uv] or mesh:AddUV(uv)
            verts[i]=vid;normals[i]=normalIds[normal];uvs[i]=uvIds[uv]
        end
        local o=20+n*33
        for _=1,f,3 do
            local a,b,c=buffer.readu16(buf,o)+1,buffer.readu16(buf,o+2)+1,buffer.readu16(buf,o+4)+1;o+=6
            local face=mesh:AddTriangle(verts[a],verts[b],verts[c])
            mesh:SetFaceNormals(face,{normals[a],normals[b],normals[c]})
            mesh:SetFaceUVs(face,{uvs[a],uvs[b],uvs[c]})
        end
        local content=Content.fromObject(mesh)
        local status,baked=Assets:CreateDataModelContentAsync(content);assert(status==Enum.CreateContentResult.Success,tostring(status))
        content=baked
        local p=Assets:CreateMeshPartAsync(content);part=p
        p.Name="Geometry";p.Color=Color3.new(1,1,1);p.Anchored=true;p.Massless=true
        p.CanQuery=false;p.CanTouch=false;p.CanCollide=false;p.CastShadow=true;p.CFrame=CFrame.new(center)
        look:Clone().Parent=p
        local body:Bone?=nil
        for i,bind in binds do
            local bone=p:FindFirstChild(names[i],true) :: Bone? or Instance.new("Bone")
            bone.Name=names[i];bone.CFrame=if i==1 then bind else binds[1]:ToObjectSpace(bind)
            bone.Parent=if i==1 then p else body;if i==1 then body=bone end
        end
        p:SetAttribute("MaterialPath","C04_PBR");p:SetAttribute("Triangles",f/3);p:SetAttribute("PBRChannels",5)
    end)
    if not ok then if part then part:Destroy() end;mesh:Destroy();error(tostring(reason),0) end
    mesh:Destroy()
    return {part=assert(part),mesh=nil,references=0,used=os.clock()}
end
script.Destroying:Once(function()
    if surface then surface:Destroy() end
    for _,im in images do im:Destroy() end
end)
return {decode=decode,models=script.Models}
