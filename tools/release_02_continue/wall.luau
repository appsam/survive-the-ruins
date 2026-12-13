-- Published districts use only approved URI-backed surfaces from the same release.
local wallMaterials: {[string]: string} = {
    ["S01-BL04.FrontWall"]="b3015ac335d19291",
    ["S01/Optimized/047"]="cd40c196267bf186",
    ["S02/Optimized/057"]="cd40c196267bf186",
}

local function checkedWall(template: Model, expected: any, key: string, material: string): Model?
    local player = game:GetService("Players").LocalPlayer
    local scripts = player and player:FindFirstChild("PlayerScripts")
    local root = scripts and scripts:FindFirstChild("ReleaseWorld")
    local loader = root and root:FindFirstChild("WorldNative")
    local folder = loader and loader:FindFirstChild("NativePBR")
    local native = folder and folder:FindFirstChild(material)
    if not native or not native:IsA("SurfaceAppearance") or #native:GetChildren() ~= 0 then return nil end
    if not expected.channels.ColorMap or not expected.channels.NormalMap
        or not expected.channels.MetalnessMap or not expected.channels.RoughnessMap then return nil end
    for role, uri in expected.channels do
        if uri == Content.none or (native :: any)[role.."Content"] ~= uri then return nil end
    end
    local copy = template:Clone()
    local ok, model = pcall(function()
        local part = assert(copy:FindFirstChildWhichIsA("MeshPart", true))
        assert(part.Anchored and not part.CanCollide and not part.CanTouch and not part.CanQuery)
        assert(part.Transparency == 0 and part.TextureContent == Content.none)
        local previous = part:FindFirstChildOfClass("SurfaceAppearance")
        if key == "S01-BL04.FrontWall" then
            -- Verify the pilot before discarding its generated texture pack on the clone.
            assert(previous and #copy:GetDescendants() == 2)
            for role, uri in expected.channels do
                assert((previous :: any)[role.."Content"] == uri)
            end
            previous:Destroy()
        else
            assert(not previous and #copy:GetDescendants() == 1)
        end
        native:Clone().Parent = part
        part.Color = Color3.new(1,1,1)
        part:SetAttribute("MaterialPath", "NATIVE_WALL_PBR")
        return Appearance.prepare(copy, expected, key)
    end)
    copy:Destroy()
    if not ok or not model then return nil end
    print("[R02] wall",key,material)
    return model
end
