--!strict
-- Shared district material built only from approved image IDs. Never republish a generated TexturePack.
local wallImages:{[string]:EditableImage}={}
local wallSurface:SurfaceAppearance?=nil
local wallClosed=false
local loadingWall=false
local failedWall=false
local function releaseMaterial()
    wallClosed=true
    if wallSurface then wallSurface:Destroy();wallSurface=nil end
    for _,image in wallImages do image:Destroy() end
    table.clear(wallImages)
end
local function districtMaterial(channels:any):SurfaceAppearance?
    if wallClosed or failedWall then return nil end
    if wallSurface then return wallSurface:Clone() end
    if loadingWall then return nil end
    loadingWall=true
    local resources:{[string]:EditableImage}={}
    local content:{[string]:Content}={}
    local ok,msg=pcall(function()
        local assets=game:GetService("AssetService")
        for k,uri in channels do
            local image=assert(assets:CreateEditableImageAsync(uri),"image budget")
            resources[k]=image
            assert(not wallClosed,"closed")
            content[k]=Content.fromObject(image)
        end
        local surface=assets:CreateSurfaceAppearanceAsync(content)
        if wallClosed then surface:Destroy();error("closed") end
        for k,image in resources do
            if (surface :: any)[k.."Content"].Object~=image then surface:Destroy();error("mismatch") end
        end
        wallSurface=surface
        wallImages=resources
    end)
    loadingWall=false
    if not ok then
        for _,image in resources do image:Destroy() end
        failedWall=true
        warn("[STR04] using approved base map only",tostring(msg):sub(1,160))
        return nil
    end
    return assert(wallSurface):Clone()
end
local function makeVisual(template:Model, expected:any, key:string, binding:any, Appearance:any): Model?
    if not binding then return Appearance.prepare(template,expected,key) end
    local copy=template:Clone()
    local part=copy:FindFirstChildWhichIsA("MeshPart",true)
    if not part or part.MeshContent~=expected.meshes[part.Name] or part.TextureContent~=Content.none
        or part.CanCollide or part.CanTouch or part.CanQuery or not part.Anchored then
        copy:Destroy()
        return nil
    end
    if binding.colorOnly then
        if next(expected.channels) or #copy:GetDescendants()~=1 or part.Transparency~=0 then
            copy:Destroy()
            return nil
        end
        part.Color=Color3.fromRGB(table.unpack(binding.color))
        part:SetAttribute("MaterialPath","NATIVE_COLOR")
        return copy
    end
    local ok,result=pcall(function()
        if binding.district then
            assert(#copy:GetDescendants()==1 and part.Transparency==0,"unexpected wall data")
            if loadingWall then return nil end
            local surface=districtMaterial(expected.channels)
            if surface then
                surface.Parent=part
                part:SetAttribute("MaterialPath","REGISTERED_IMAGE_PBR")
                print("[STR04] district_pbr",key)
            else
                part.TextureContent=expected.channels.ColorMap
                assert(part.TextureContent==expected.channels.ColorMap,"wrong color map")
                part:SetAttribute("MaterialPath","REGISTERED_COLOR_FALLBACK")
            end
            part.Color=Color3.new(1,1,1)
            return copy:Clone()
        end
        local ref=game:GetService("ReplicatedStorage").PilotTemplates:FindFirstChild("FAC-17")
        local surface=assert(ref and ref:FindFirstChildWhichIsA("SurfaceAppearance",true)):Clone()
        surface.Parent=part
        part.Color=Color3.new(1,1,1)
        part:SetAttribute("MaterialPath","NATIVE_PBR")
        return Appearance.prepare(copy,expected,key)
    end)
    copy:Destroy()
    if not ok then error(tostring(result)) end
    return result
end
