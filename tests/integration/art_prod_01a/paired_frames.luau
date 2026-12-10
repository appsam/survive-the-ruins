-- Client command bar after candidate_view is ready. Both samples retain resident mesh memory.
assert(game:GetService("RunService"):IsStudio() and game.PlaceId == 0)
local run = game:GetService("RunService")
local sample = workspace.ArtS01NativeCandidate
assert(sample:GetAttribute("VisualMeshCount") and sample:GetAttribute("VisualMeshCount")>0)
local cam = workspace.CurrentCamera
local pitch=math.rad(55)
local at=Vector3.new(-144,2,-124)
local eye=Vector3.new(1,0,1).Unit*math.cos(pitch)+Vector3.yAxis*math.sin(pitch)
local pose=CFrame.lookAt(at+65*eye,at)
task.spawn(function()
    local results={}
    run:BindToRenderStep("AArtCompare",Enum.RenderPriority.Last.Value,function() cam.CFrame=pose end)
    for _,mode in {"original","candidate"} do
        sample:SetAttribute("ArtAShowCandidate",mode=="candidate")
        task.wait(2)
        local frames,draws={},{}
        for _=1,180 do
            table.insert(frames,run.RenderStepped:Wait()*1000)
            table.insert(draws,game.Stats.SceneDrawcallCount)
        end
        table.sort(frames);table.sort(draws)
        table.insert(results,{mode=mode,ms50=frames[90],ms95=frames[171],frames=#frames,draws50=draws[90],
            memoryMB=game.Stats:GetTotalMemoryUsageMb(),size={cam.ViewportSize.X,cam.ViewportSize.Y},fov=cam.FieldOfView,
            period=workspace.WorldView:GetAttribute("Period")})
    end
    run:UnbindFromRenderStep("AArtCompare")
    sample:SetAttribute("PairedFrames",game.HttpService:JSONEncode(results))
end)
return "Sampling"
