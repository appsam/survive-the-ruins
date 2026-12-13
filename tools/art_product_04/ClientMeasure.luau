--!strict
-- DEV owner console only. No remotes, persistent IDs or external transport.
do
    local run = game:GetService("RunService")
    local player = game:GetService("Players").LocalPlayer
    local stats = game:GetService("Stats")
    local start = os.clock()
    local marks:{number} = {}
    local last = start
    local announced = false
    local connection:RBXScriptConnection? = nil
    local function phase(): string
        local view = workspace:FindFirstChild("WorldView")
        return if view then tostring(view:GetAttribute("Phase")) else "WAIT"
    end
    print("[STR04] start", game.PlaceVersion, run:IsStudio(), game:IsLoaded())
    connection = run.RenderStepped:Connect(function(dt)
        table.insert(marks,dt*1000)
        local now=os.clock()
        if not announced and phase()=="ACTIVE" and player.Character then
            announced=true
            print("[STR04] active_ms",math.floor(1000*(now-start)))
        end
        if now-last<5 then return end
        last=now
        local n=#marks
        table.sort(marks)
        local cam=workspace.CurrentCamera
        local pos=if cam then cam.CFrame.Position else Vector3.zero
        local ok,mb=pcall(function() return math.floor(stats:GetTotalMemoryUsageMb()) end)
        print("[STR04] frames",game.PlaceVersion,phase(),n,
            math.round(marks[math.ceil(n*.5)]*100)/100,math.round(marks[math.ceil(n*.95)]*100)/100,
            math.round(marks[math.ceil(n*.99)]*100)/100,if ok then mb else -1,
            math.round(pos.X),math.round(pos.Z),if cam then tostring(cam.ViewportSize) else "-")
        table.clear(marks)
    end)
    script.Destroying:Once(function() if connection then connection:Disconnect() end end)
end
