"""Existing owner-only memory DEV callbacks. No extra connections, network events or gameplay writes."""
def apply(ns,once):
    boot=ns["Bootstrap"]
    # Only sample at the existing telemetry boundary. Device traces and Studio traces are separate.
    once(boot,"        table.clear(marks)",'''        local world=workspace:FindFirstChild("WorldView")
        local model=player.Character
        local root=model and model:FindFirstChild("HumanoidRootPart")
        local speed=if root and root:IsA("BasePart") then root.AssemblyLinearVelocity.Magnitude else -1
        print("[R02] view",game.PlaceVersion,run:IsStudio(),world and world:GetAttribute("Period") or "-",
            script:GetAttribute("ViewPage") or "HUD",math.round(speed*10)/10)
        table.clear(marks)''')
    once(boot,"page, confirmReset = nextPage, false","""page, confirmReset = nextPage, false
    script:SetAttribute("ViewPage",nextPage or "HUD")""")
    scene=ns['Scene']
    once(scene,"local active: { [BasePart]: Visual } = {}",'''local active: { [BasePart]: Visual } = {}
local window = {untilTime=os.clock()+5,observed=0,near=0,contacts=0,
        maxNear=0,maxAny=0,maxContact=0,swaps=0,proxy=0,robots=0,gaps=0}''')
    once(scene,"        pos=Vector3.new(path.x,path.y,path.z)",'''        window.observed+=1
        if kind=="robot" then window.robots+=1 end
        if dt>.45 then window.gaps+=1 end
        window.maxAny=math.max(window.maxAny,path.error)
        if distance<=8 then
            window.near+=1
            window.maxNear=math.max(window.maxNear,path.error)
        end
        if contact then
            window.contacts+=1
            window.maxContact=math.max(window.maxContact,path.error)
        end
        pos=Vector3.new(path.x,path.y,path.z)''')
    once(scene,"        else\n            model:PivotTo(source.CFrame)",'''            if old and old.key==key then window.swaps+=1 end
            if model:GetAttribute("RenderPath")=="NATIVE_PROXY" then window.proxy+=1 end
        else
            model:PivotTo(source.CFrame)''')
    once(scene,"local now = os.clock()\n\tfor source, visual in active do",'''local now = os.clock()
    if now>=window.untilTime then
        if window.observed>0 then
            print("[R02] motion",game.PlaceVersion,RunService:IsStudio(),window.observed,window.near,
                window.contacts,window.maxNear,window.maxAny,window.maxContact,window.swaps,window.proxy,window.robots,window.gaps)
        end
        window.untilTime=now+5
        window.observed,window.near,window.contacts,window.swaps,window.proxy,window.robots,window.gaps=0,0,0,0,0,0,0
        window.maxNear,window.maxAny,window.maxContact=0,0,0
    end
	for source, visual in active do''')
