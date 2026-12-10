--!strict
-- Scoped to local Play. This probe only changes client drawing on the temporary comparison scene.
local rs=game:GetService("RunService")
local stats=game:GetService("Stats")
local lighting=game:GetService("Lighting")
local eye=Vector3.new(math.cos(math.rad(55))/math.sqrt(2),math.sin(math.rad(55)),math.cos(math.rad(55))/math.sqrt(2))
local focus=Vector3.new(-200,0,-200)
local map=workspace:WaitForChild("RuinsDistrict")
local hidden={}
local module={}
function module.start()
	rs:BindToRenderStep("Content05Perf",Enum.RenderPriority.Last.Value,function()
		local c=workspace.CurrentCamera
		if c then
			c.FieldOfView=48
			c.CameraType=Enum.CameraType.Scriptable
			c.CFrame=CFrame.lookAt(focus+eye*270,focus)
			c.Focus=CFrame.new(focus)
		end
		lighting.ClockTime=14.5
	end)
end
function module.decor(visible:boolean)
	if visible then
		for p,old in hidden do p.LocalTransparencyModifier=old end
		table.clear(hidden)
	else
		for _,p in map.Buildings:GetDescendants() do
			if p:IsA("BasePart") and not p.CanCollide and not p.Name:find("Roof") and p.LocalTransparencyModifier~=1 then
				hidden[p]=p.LocalTransparencyModifier
				p.LocalTransparencyModifier=1
			end
		end
	end
end
function module.measure()
	for _=1,25 do rs.RenderStepped:Wait() end
	local fields={frame={},cpu={},gpu={},physics={}}
	for _=1,180 do
		table.insert(fields.frame,rs.RenderStepped:Wait()*1000)
		table.insert(fields.cpu,stats.RenderCPUFrameTime*1000)
		table.insert(fields.gpu,stats.RenderGPUFrameTime*1000)
		table.insert(fields.physics,stats.PhysicsStepTimeMs)
	end
	local data={viewport=tostring(workspace.CurrentCamera.ViewportSize),quality=tostring(settings().Rendering.QualityLevel),
		draws=stats.SceneDrawcallCount,triangles=stats.SceneTriangleCount,hidden=0}
	for _ in hidden do data.hidden+=1 end
	for name,values in fields do table.sort(values);data[name]={p50=values[90],p95=values[171]} end
	return data
end
function module.stop()
	module.decor(true)
	rs:UnbindFromRenderStep("Content05Perf")
end
return module
