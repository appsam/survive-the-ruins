--!strict
-- LOCAL candidate for approved static templates. Source colliders and actor rigs remain outside this model.
local function staticClone(template: Model, parent: Instance, pivot: CFrame): Model?
    if not template:FindFirstChildWhichIsA("MeshPart", true) then return nil end
    local model = template:Clone()
    for _, child in model:GetDescendants() do
        if child:IsA("BaseScript") or child:IsA("ModuleScript") then
            model:Destroy()
            return nil
        elseif child:IsA("BasePart") then
            child.CanCollide = false
            child.CanQuery = false
            child.CanTouch = false
            child.Massless = true
            child.Anchored = true
        end
    end
    model:PivotTo(pivot)
    model.Parent = parent
    return model
end
return {staticClone=staticClone}
