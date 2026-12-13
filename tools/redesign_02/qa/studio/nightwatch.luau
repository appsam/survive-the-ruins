-- Isolated Studio observation. Reads existing replicated time and enemies; no changes to world state or time.
local hs=game:GetService("HttpService")
local start=world:GetAttribute("ActiveSeconds") or 0
local root=player.Character.HumanoidRootPart
local report={start=start,steps={},players=1}
local log=Instance.new("StringValue")
log.Name="RD02Observation"
log.Parent=player.PlayerGui
local rates={}
local link=run.PreRender:Connect(function(dt)if #rates<=10000 then table.insert(rates,dt*1000)end end)
task.spawn(function()
    local last=-100
    while log.Parent and root.Parent do
        local now=world:GetAttribute("ActiveSeconds") or 0
        if now>=last+(if now>=528 then 1 else 10) or world:GetAttribute("Phase")~="ACTIVE" then
            local nearest=1e4
            local count,n112,n36,n5=0,0,0,0
            local close={}
            for _,marker in world.Entities:GetChildren() do
                if marker.Name:match("^ENEMY") and marker:IsA("BasePart") and (marker:GetAttribute("HP") or 0)>0 then
                    count+=1
                    local d=(marker.Position-root.Position).Magnitude
                    nearest=math.min(nearest,d)
                    if d<=112 then n112+=1 end
                    if d<=36 then n36+=1 end
                    if d<=5 then n5+=1 end
                    if now>=534 and d<120 then table.insert(close,{marker:GetAttribute("EntityId"),marker.Name,marker.Position.X,marker.Position.Z,d}) end
                end
            end
            table.sort(rates)
            local s={time=now,x=root.Position.X,z=root.Position.Z,hp=player.Character.Humanoid.Health,phase=world:GetAttribute("Phase"),enemies=count,within112=n112,within36=n36,within5=n5,d=nearest,
                frames=#rates,p50=rates[math.ceil(.5*#rates)],p95=rates[math.ceil(.95*#rates)],actors=close}
            table.insert(report.steps,s)
            table.clear(rates)
            last=now
            log.Value=hs:JSONEncode(report)
        end
        if now>650 or world:GetAttribute("Phase")~="ACTIVE" then break end
        task.wait(.20)
    end
    link:Disconnect()
end)
return read()
