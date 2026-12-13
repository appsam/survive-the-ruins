--!strict
-- Reuse the two nearest line-of-sight checks already made by Sense. No through-wall reveal.
local tint = Color3.fromRGB(247,148,67)
local impact = Color3.fromRGB(255,74,47)
local edges: {Highlight} = {}
for i=1,2 do
    local edge=Instance.new("Highlight")
    edge.Name="ContactEdge"
    edge.DepthMode=Enum.HighlightDepthMode.Occluded
    edge.Enabled=false
    edge.Parent=script
    edges[i]=edge
end

local function update(list)
    local pool=workspace:FindFirstChild("Content05LocalArt")
    for i,edge in edges do
        local track=list[i]
        local part=track and track.part
        local key=part and part:GetAttribute("EntityId")
        local model=edge.Adornee
        if model and (model.Parent~=pool or not key or model:GetAttribute("EntityId")~=key) then model=nil end
        if key and pool and not model then
            for _,m in pool:GetChildren() do
                if m:IsA("Model") and m:GetAttribute("EntityId")==key then model=m;break end
            end
        end
        edge.Adornee=model
        edge.Enabled=model~=nil and key~=nil
        if edge.Enabled then
            local close=track.range<8
            local poised=model:GetAttribute("Pose")=="PREPARE"
            edge.OutlineColor=if close then impact else tint
            edge.OutlineTransparency=if close then .09 else .37
            edge.FillColor=if poised then impact else tint
            edge.FillTransparency=if poised then .68 elseif close then .87 else .97
        end
    end
end
return update
