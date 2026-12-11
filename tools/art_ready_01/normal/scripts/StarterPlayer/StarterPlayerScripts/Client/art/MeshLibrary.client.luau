--!strict
-- Keep one editable mesh per distinct visible model; clones share its geometry and have independent bones.
local Assets = game:GetService("AssetService")
local Encoding = game:GetService("EncodingService")
local Http = game:GetService("HttpService")
local catalog = script.Parent:WaitForChild("Catalog")
local packets = script.Parent:WaitForChild("MeshPackets")
local names = { "Body", "Head", "Left", "Right", "ArmL", "ArmR" }
local hero = require(script:WaitForChild("HeroSurface04") :: ModuleScript)
local budget = 24
local memoryLimit = "editable mesh budget"
type Entry = { part: MeshPart, mesh: EditableMesh?, references: number, used: number }
local cache: { [string]: Entry } = {}
local unavailable: { [string]: number } = {}
local building: { [string]: BindableEvent } = {}
local count = 0

local function evictIdle(): boolean
	local oldest, oldestKey = math.huge, nil
	for id, e in cache do
		if e.references == 0 and oldest > e.used then
			oldest, oldestKey = e.used, id
		end
	end
	if not oldestKey then
		return false
	end
	local entry = cache[oldestKey]
	cache[oldestKey] = nil
	entry.part:Destroy()
	if entry.mesh then entry.mesh:Destroy() end
	count -= 1
	return true
end

local function decode(encoded: string, rest: { { number } }): Entry
	local data = Encoding:Base64Decode(buffer.fromstring(encoded))
	local n, f, colors = buffer.readu16(data, 0), buffer.readu16(data, 2), buffer.readu8(data, 4)
	local mesh = Assets:CreateEditableMesh()
	if not mesh then
		error(memoryLimit, 0)
	end
	local ok, result = pcall(function()
		local palette, position, ids, bones, binds = {}, {}, {}, {}, {}
		local off = 5
		for i = 1, colors do
			palette[i] = mesh:AddColor(
				Color3.fromRGB(buffer.readu8(data, off), buffer.readu8(data, off + 1), buffer.readu8(data, off + 2)),
				1
			)
			off += 3
		end
		local start = off
		local min, max = Vector3.one * math.huge, Vector3.one * -math.huge
		for i = 1, n do
			local p = Vector3.new(
				buffer.readi16(data, off),
				buffer.readi16(data, off + 2),
				buffer.readi16(data, off + 4)
			) / 1024
			position[i] = p
			min, max = min:Min(p), max:Max(p)
			off += 7
		end
		local center = (min + max) * 0.5
		for i, xyz in rest do
			binds[i] = CFrame.new(Vector3.new(xyz[1], xyz[2], xyz[3]) - center)
			local properties = { Name = names[i], Virtual = false, CFrame = binds[i] }
			if i > 1 then
				properties.ParentId = bones[1]
			end
			bones[i] = mesh:AddBone(properties)
		end
		for i, p in position do
			local v = mesh:AddVertex(p - center)
			ids[i] = v
			if bones[1] then
				local joint = buffer.readu8(data, start + (i - 1) * 7 + 6)
				mesh:SetVertexBones(v, { bones[joint + 1] })
				mesh:SetVertexBoneWeights(v, { 1 })
			end
		end
		local normals: { [Vector3]: number } = {}
		for _ = 1, f do
			local a, b, c =
				buffer.readu16(data, off) + 1, buffer.readu16(data, off + 2) + 1, buffer.readu16(data, off + 4) + 1
			local face = mesh:AddTriangle(ids[a], ids[b], ids[c])
			local color = palette[buffer.readu8(data, off + 6) + 1]
			mesh:SetFaceColors(face, { color, color, color })
			local normal = (position[b] - position[a]):Cross(position[c] - position[a])
			if normal.Magnitude > 0.00001 then
				normal = normal.Unit
				local id = normals[normal]
				if id == nil then
					id = mesh:AddNormal(normal)
					normals[normal] = id
				end
				mesh:SetFaceNormals(face, { id, id, id })
			end
			off += 7
		end
		assert(off == buffer.len(data))
		local content=Content.fromObject(mesh)
  do
   local status,baked=Assets:CreateDataModelContentAsync(content)
   assert(status==Enum.CreateContentResult.Success,tostring(status))
   content=baked
  end
  local part=Assets:CreateMeshPartAsync(content)
		part.Name, part.Color = "Geometry", Color3.new(1, 1, 1)
		part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery, part.CastShadow = true, false, false, false, false
		part.CFrame = CFrame.new(center)
		local body: Bone? = nil
		for i, bind in binds do
			local bone = part:FindFirstChild(names[i], true) :: Bone? or Instance.new("Bone")
			bone.Name = names[i]
			bone.CFrame = if i == 1 then bind else binds[1]:ToObjectSpace(bind)
			bone.Parent = if i == 1 then part else body
			if i == 1 then
				body = bone
			end
		end
		return part
	end)
	if not ok then
		mesh:Destroy()
		error(tostring(result))
	end
	mesh:Destroy()
	return { part = result, mesh = nil, references = 0, used = os.clock() }
end

type ProductPacket = {geometry:string, joints:{{number}}, sourceSha256:string?}
type RigInfo = {joints: {{number}}, sourceSha256: string?}
-- Bind poses are needed by both the mesh and its proxy. The geometry string is
-- already stored in the Rojo StringValue and only needed when building a mesh.
local rigs: {[string]: RigInfo} = {}
local function productSource(id: string, requestedLevel: string?): (StringValue?, string?)
	local root = packets.Parent
	local products = if root then root:FindFirstChild("ProductMeshes") else nil
	local group = if products then products:FindFirstChild(id) else nil
	if not group then return nil,nil end
	local player = game:GetService("Players").LocalPlayer
	local gui = if player then player:FindFirstChildOfClass("PlayerGui") else nil
	local high = requestedLevel == "LOD0" or (requestedLevel == nil and gui ~= nil and gui:GetAttribute("Content05Quality") == "High")
	local lod = if high and not game:GetService("UserInputService").TouchEnabled then "LOD0" else "LOD1"
	local source = group:FindFirstChild(lod)
	if source and source:IsA("StringValue") then return source,lod end
	return nil,nil
end

-- Scene serializes acquisition so the first frame never uploads an entire catalog.
local acquire = Instance.new("BindableFunction")
acquire.Name = "AcquireVisual"
acquire.OnInvoke = function(id: string, scale: number, requestedLevel: string?)
	local source = packets:FindFirstChild(id)
	local template = catalog:FindFirstChild(id)
	if not source or not source:IsA("StringValue") or not template or not template:IsA("Model") then
		return nil
	end
	local product, lod = productSource(id,requestedLevel)
	local cacheKey = if lod then id .. "/" .. lod else id
	local other = building[cacheKey]
	if other then
		other.Event:Wait()
	end
	local e = cache[cacheKey]
	local now = os.clock()
	local canBuild = not e and (unavailable[cacheKey] or 0) <= now and (count < budget or evictIdle())
	local rig = rigs[cacheKey]
	local packet: ProductPacket? = nil
	if canBuild or not rig then
		packet = Http:JSONDecode(if product then product.Value else source.Value) :: ProductPacket
		rig = {joints = packet.joints, sourceSha256 = packet.sourceSha256}
		rigs[cacheKey] = rig
	end
	if canBuild and packet then
		local signal = Instance.new("BindableEvent")
		building[cacheKey] = signal
		count += 1
		local function buildEntry()
            local group=if lod then hero.models:FindFirstChild(id) else nil
            if group and lod and product and game:GetService("RunService"):IsStudio() and game.PlaceId==0 then
                return hero.decode(group,lod,packet.sourceSha256,packet.joints)
            end
            return decode(packet.geometry,packet.joints)
        end
        local ok, entry = pcall(buildEntry)
		for _ = 1, 3 do
			if ok or entry ~= memoryLimit then
				break
			end
			-- Deferred Destroying callbacks may still hold the previous viewport's reference.
			task.wait()
			if not evictIdle() then
				break
			end
			task.wait()
			ok, entry = pcall(buildEntry)
		end
		if ok then
			e = entry
			cache[cacheKey] = entry
		else
			count -= 1
			unavailable[cacheKey] = os.clock() + (if entry == memoryLimit then 0.75 else 30)
			script:SetAttribute("LastMeshError", tostring(entry))
		end
		building[cacheKey] = nil
		signal:Fire()
		task.defer(function()
			signal:Destroy()
		end)
	end
	local visual: Model
	if e then
		local shared = e
		visual = Instance.new("Model")
		local copy = shared.part:Clone()
		copy.Parent = visual
		visual:SetAttribute("RenderPath", "GLB_MESHPART")
		if lod then
			visual:SetAttribute("ProductMeshLOD",lod)
			visual:SetAttribute("ProductSourceSHA",assert(rig).sourceSha256)
		end
		shared.references += 1
		shared.used = now
		visual.Destroying:Once(function()
			shared.references -= 1
			shared.used = os.clock()
		end)
	else
		visual = template:Clone()
		visual:SetAttribute("RenderPath", "NATIVE_PROXY")
	end
	visual.Name = id
	visual.WorldPivot = CFrame.identity
	if scale ~= 1 then
		visual:ScaleTo(scale)
	end
	for i, xyz in assert(rig).joints do
		local bind = Vector3.new(xyz[1], xyz[2], xyz[3]) * scale
		visual:SetAttribute(names[i] .. "Bind", bind)
		local group = visual:FindFirstChild(names[i])
		if group and group:IsA("Model") then
			group.WorldPivot = CFrame.new(bind)
		end
	end
	visual:SetAttribute("ContentId", id)
	visual:SetAttribute("BindCount", #assert(rig).joints)
	return visual
end
acquire.Parent = script.Parent

script.Destroying:Connect(function()
	acquire:Destroy()
	for _, e in cache do
		e.part:Destroy()
		if e.mesh then e.mesh:Destroy() end
	end
end)
