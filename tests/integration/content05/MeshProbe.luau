--!strict
-- Run on the local Studio client with the packet from read_rig.py.
return function(packet,origin:CFrame)
	local assets=game:GetService("AssetService")
	local mesh=assert(assets:CreateEditableMesh())
	local bones,bind={},{}
	for i,b in packet.bones do
		bind[i]=CFrame.new(table.unpack(b[3])):Inverse()
		local properties={Name=b[1],Virtual=false,CFrame=bind[i]}
		if b[2]>0 then properties.ParentId=bones[b[2]] end
		bones[i]=mesh:AddBone(properties)
	end
	for _,part in packet.parts do
		local ids={}
		local color=mesh:AddColor(Color3.fromRGB(table.unpack(part[3])),1)
		for i,p in part[1] do
			local id=mesh:AddVertex(Vector3.new(p[1],p[2],p[3]))
			mesh:SetVertexBones(id,{bones[p[4]]})
			mesh:SetVertexBoneWeights(id,{1})
			ids[i]=id
		end
		local indices=part[2]
		for i=1,#indices,3 do
			local face=mesh:AddTriangle(ids[indices[i]],ids[indices[i+1]],ids[indices[i+2]])
			mesh:SetFaceColors(face,{color,color,color})
		end
	end
	local actor=assets:CreateMeshPartAsync(Content.fromObject(mesh))
	actor.Name="D05ImportedWorker"
	actor.Anchored,actor.CanCollide,actor.CanQuery,actor.CanTouch=true,false,false,false
	actor.CFrame=origin
	actor.Parent=workspace
	local instances={}
	for i,b in packet.bones do
		local bone=actor:FindFirstChild(b[1],true) or Instance.new("Bone")
		bone.Name=b[1]
		bone.CFrame=if b[2]>0 then bind[b[2]]:ToObjectSpace(bind[i]) else bind[i]
		bone.Parent=if b[2]>0 then instances[b[2]] else actor
		instances[i]=bone
	end
	local head=actor:FindFirstChild("Head",true)::Bone
	local t=0
	local conn=game:GetService("RunService").PreSimulation:Connect(function(dt)
		t+=dt
		head.Transform=CFrame.Angles(math.sin(t*3)*.3,math.sin(t*2)*.82,0)
	end)
	actor.Destroying:Connect(function() conn:Disconnect();mesh:Destroy() end)
	return {faces=#mesh:GetFaces(),vertices=#mesh:GetVertices(),bones=#mesh:GetBones(),
		weighted=true,class=actor.ClassName,source="WORKER.glb",meshSize=tostring(actor.MeshSize)}
end
