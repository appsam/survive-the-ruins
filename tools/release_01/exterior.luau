-- Client presentation only. A roof can still cover the character just outside the floor.
-- Use the same local masking and restoration ownership as the indoor camera.
local function exteriorObstruction(from: Vector3, root: Vector3): Model?
    for floor,building in floors do
        local p=floor.CFrame:PointToObjectSpace(root)
        local delta=floor.CFrame:VectorToObjectSpace(from-root)
        if math.abs(p.X)>floor.Size.X*.5+math.abs(delta.X)+4
            or math.abs(p.Z)>floor.Size.Z*.5+math.abs(delta.Z)+4 then continue end
        for _,part in building:GetChildren() do
            if not part:IsA("BasePart") then continue end
            if not (wallNames[part.Name] or part.Name:find("Roof",1,true)) then continue end
            for _,offset in {-1,0,1} do
                if obstructs(part,from,root+side*offset) then return building end
            end
        end
    end
    return nil
end
