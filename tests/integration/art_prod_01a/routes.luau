-- Server command bar, unpublished Play, on the existing authoritative district.
assert(game:GetService("RunService"):IsStudio() and game.PlaceId==0)
local map=workspace.RuinsDistrict
local report=game.ServerStorage
local tasks={}
local v=Vector3.new
local function add(kind,id,startAt,ends)
    table.insert(tasks,{kind=kind,id=id,startAt=startAt,ends=ends})
end
for _,house in map.Buildings:GetChildren() do
    if not house.Name:match("^S01%-") then continue end
    local entry,center=house:GetAttribute("Entrance"),house:GetAttribute("Center")
    add("in",house.Name,entry,{center})
    add("out",house.Name,center,{entry})
    for _,s in house.LootSites:GetChildren() do add("loot",s.Name,entry,{s.Position}) end
end
for _,n in map.ResourceNodes:GetChildren() do
    if n.Name:match("^S01%-") then
        local c=n:GetAttribute("Center")
        add("node",n.Name,v(-200,3,-200),{c+v(0,0,4),c-v(0,0,4),c+v(4,0,0),c-v(4,0,0)})
    end
end
task.spawn(function()
    local total,failed={},{}
    for _,t in tasks do
        for _,r in {2,3} do
            local ok=false
            for _,to in t.ends do
                local path=game.PathfindingService:CreatePath({AgentRadius=r,AgentHeight=5,AgentCanJump=false})
                local worked=pcall(function() path:ComputeAsync(v(t.startAt.X,3,t.startAt.Z),v(to.X,3,to.Z)) end)
                local points=path:GetWaypoints()
                local last=points[#points]
                ok=worked and path.Status==Enum.PathStatus.Success and last~=nil and (v(last.Position.X,0,last.Position.Z)-v(to.X,0,to.Z)).Magnitude<4
                path:Destroy()
                if ok then break end
            end
            local key=t.kind..r
            total[key]=(total[key] or 0)+1
            if not ok then table.insert(failed,key.."/"..t.id) end
        end
    end
    report:SetAttribute("ArtARoutes",game.HttpService:JSONEncode({tested=total,failures=failed}))
end)
return #tasks
