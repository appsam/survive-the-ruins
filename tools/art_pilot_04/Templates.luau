-- Studio-only preparation. Run with the scoped, freshly verified book in a separate DEV test.
-- Validate each detached import before parenting only display objects. No scripts from models.
local function prepare(book, bindings)
    local assetService = game:GetService("AssetService")
    local storage = game:GetService("ReplicatedStorage")
    assert(not storage:FindFirstChild("PilotTemplates"), "Refusing to overwrite templates")
    local templates = Instance.new("Folder")
    templates.Name = "PilotTemplates"
    local stats = {containers=0, meshes=0, bones=0, maps=0}
    local function uri(key, kind)
        local row = book.rows[key]
        assert(row and row.enabled and row.kind == kind and row.privacy == "Restricted"
            and row.permissionVerified and row.moderation == "Approved", key)
        return "rbxassetid://" .. row.assetId
    end
    local function import(id, root)
        local spec = bindings[id]
        local asset = assert(book.containers[root])
        local input = assetService:LoadAssetAsync(tonumber(asset))
        local model = Instance.new("Model")
        model.Name = id
        local expected = {}
        for name, key in spec.meshes do expected[name] = uri(key, "Mesh") end
        for _, original in input:GetDescendants() do
            assert(not original:IsA("LuaSourceContainer"), "Untrusted source")
            if not original:IsA("MeshPart") then continue end
            assert(expected[original.Name] == original.MeshId and original.TextureID == "", original.Name)
            expected[original.Name] = nil
            local part = original:Clone()
            for _, child in part:GetDescendants() do
                if child:IsA("Bone") and id == "BOT-01" then
                    stats.bones += 1
                else
                    child:Destroy()
                end
            end
            part.Anchored = true
            part.CanCollide = false
            part.CanTouch = false
            part.CanQuery = false
            part.Massless = true
            local surface = Instance.new("SurfaceAppearance")
            for channel, key in spec.channels do
                local content = Content.fromUri(uri(key, "Image"))
                surface[channel .. "Content"] = content
                assert(surface[channel .. "Content"] == content, channel)
                stats.maps += 1
            end
            surface.Parent = part
            part.Parent = model
            stats.meshes += 1
        end
        input:Destroy()
        assert(next(expected) == nil, "Missing mesh")
        -- Imported GLB coordinates are in meters. Return to project studs, scale bones together.
        model:ScaleTo(1 / 0.28)
        model.Parent = templates
        stats.containers += 1
    end
    local ok, problem = pcall(function()
        import("S01-BL04.FrontWall", "district.S01.near.094")
        import("FAC-17", "model.FAC-17.LOD0")
        import("BOT-01", "model.BOT-01.LOD0")
        import("DEFAULT_R15", "survivor.R15_LOD0")
        assert(stats.meshes == 18 and stats.bones == 6 and stats.maps == 89)
    end)
    if not ok then templates:Destroy(); error(problem) end
    templates.Parent = storage
    return stats
end
return prepare
