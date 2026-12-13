--!strict
-- Included after Main's owner-only DEV/Solo gate. Only detached verified MeshParts can replicate.
local function loadApprovedVisuals(rows: {any})
    local storage = game:GetService("ReplicatedStorage")
    local destination = storage:FindFirstChild("PilotTemplates")
    if not destination then return end
    local assets = game:GetService("AssetService")
    local function load(row: any)
        if destination:FindFirstChild(row.alias) then return end
        local raw:Instance? = nil
        local clone = Instance.new("Model")
        clone.Name = row.alias
        local ok,problem = pcall(function()
            local root = assets:LoadAssetAsync(tonumber(row.model) :: number)
            raw = root
            assert(root.Parent == nil, "ATTACHED")
            local source:MeshPart? = nil
            for _,node in root:GetDescendants() do
                if node:IsA("MeshPart") then
                    assert(not source and node.MeshId == "rbxassetid://"..row.mesh, "MESH")
                    assert(node.TextureID == "" and node.Name == row.part, "UNEXPECTED_MATERIAL")
                    source = node
                else
                    -- Ignore importer pose metadata on both walker LODs. Never parent controllers or untrusted scripts.
                    local meta = row.count==6 and (node:IsA("AnimationController") or node:IsA("CFrameValue"))
                    assert(meta or node:IsA("Model") or node:IsA("Folder") or node:IsA("Bone"), "EXTRA_CHILD")
                end
            end
            local part = assert(source,"MISSING_MESH"):Clone()
            part.Parent=clone
            local names:{[string]:boolean} = {}
            local count = 0
            for _,child in part:GetDescendants() do
                if child:IsA("Bone") then
                    assert(row.bones[child.Name] and not names[child.Name],"BONE")
                    names[child.Name] = true
                    count += 1
                else
                    assert(not child:FindFirstChildWhichIsA("Bone",true),"HIERARCHY")
                    child:Destroy()
                end
            end
            assert(count == row.count,"BIND_COUNT")
            part.Anchored=true
            part.CanCollide=false
            part.CanQuery=false
            part.CanTouch=false
            part.Massless=true
            part.DoubleSided=true
            clone:ScaleTo(1/0.28)
            clone:SetAttribute("ApprovedMesh",row.mesh)
            clone.Parent=destination
        end)
        if raw then (raw :: Instance):Destroy() end
        if not ok then
            clone:Destroy()
            warn("[STR04] asset load failed",row.alias,tostring(problem):sub(1,150))
        end
    end
    -- At most two imports in flight. Failure cannot block simulation, spawn, or any other asset.
    for lane=1,2 do
        task.defer(function()
            for i=lane,#rows,2 do
                load(rows[i])
                task.wait(0.2)
            end
        end)
    end
end
loadApprovedVisuals(__APPROVED_IMPORTS__)
