--!strict
-- Composite an approved facade only when all its material segments are ready.
local function facadeHost(prepare:any, spec:{any})
    local mounted:{[string]:any}={}
    local function remove(key:string)
        local s=mounted[key]
        if not s then return end
        mounted[key]=nil
        for _,c in s.links do c:Disconnect() end
        for part,value in s.alpha do
            if part.Parent then part.Transparency=value end
        end
        s.model:Destroy()
    end
    local function install(info:any,house:Instance,container:Instance)
        local ready={}
        for _,section in info.sections do
            local model=prepare(section.alias)
            if not model then return end
            table.insert(ready,{model=model,center=section.center})
        end
        local walls:{BasePart}={}
        for _,p in house:GetChildren() do
            if p:IsA("BasePart") and (p.Name=="FrontPier" or p.Name=="Lintel") then table.insert(walls,p) end
        end
        if #walls==0 then return end
        local group=Instance.new("Model")
        group.Name="Registered_"..info.house
        local s:any={model=group,house=house,links={},alpha={}}
        mounted[info.house]=s
        local ok,msg=pcall(function()
            for _,entry in ready do
                local copy=entry.model:Clone()
                local primary=assert(copy:FindFirstChildWhichIsA("MeshPart",true))
                primary.CFrame=CFrame.new(table.unpack(entry.center))*primary.CFrame.Rotation
                local base=walls[1]
                for _,part in walls do
                    if (part.Position-primary.Position).Magnitude < (base.Position-primary.Position).Magnitude then base=part end
                end
                local function sync()
                    primary.LocalTransparencyModifier=base.LocalTransparencyModifier
                end
                table.insert(s.links,base:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(sync))
                sync()
                copy:SetAttribute("RegisteredPilot",true)
                copy.Parent=group
            end
            group.Parent=container
            for _,p in walls do s.alpha[p]=p.Transparency;p.Transparency=1 end
        end)
        if not ok then remove(info.house);warn("[STR04] facade",info.house,msg)
        else print("[STR04] facade ready",info.house,#ready) end
    end
    local function update(district:Instance?,container:Instance)
        local houses=district and district:FindFirstChild("Buildings")
        for _,info in spec do
            local h=houses and houses:FindFirstChild(info.house)
            local s=mounted[info.house]
            if s and (s.house~=h or s.model.Parent~=container) then remove(info.house) end
            if h and not mounted[info.house] then install(info,h,container) end
        end
    end
    local function clear()
        for _,info in spec do remove(info.house) end
    end
    return {update=update,clear=clear}
end
