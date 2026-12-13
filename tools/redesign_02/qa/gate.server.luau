--!strict
-- Test-only positions and inventory in a private copy. Real world, command router, path service, AI and damage decisions.
task.spawn(function()
    local result={samples={},events={},label="Studio, controlled poses and materials. Live geometry, server AI and damage."}
    local function finish(status)
        result.status=status
        workspace:SetAttribute("GateTrace",HttpService:JSONEncode(result))
        workspace:SetAttribute("GateDone",true)
    end
    local ok,reason=pcall(function()
        repeat task.wait(.1) until binding and binding.live and binding.controller.world().context().phase=="ACTIVE"
        local ctx=binding
        local w=ctx.controller.world()
        local actor=ctx.player.Character
        local seq=3600
        local function mark(s)
            local state=w.read("player","state")
            table.insert(result.events,{w.context().activeTimeMs,s,state.hp})
            workspace:SetAttribute("GateStep",s)
        end
        local function at(x,z)
            actor:PivotTo(CFrame.new(x,3.2,z))
            task.wait(.28)
            trackCharacter(ctx)
        end
        local function tell(name,payload)
            local c=w.context()
            seq+=1
            local r=ctx.controller.handle(ctx.id,{v=1,seq=seq,runId=c.runId,sessionNonce=c.sessionNonce,command=name,payload=payload})
            return r.code
        end
        local function wall(gx,gz)
            local r=tell("Build.PlaceDirect",{recipeId="RECIPE-FAC-06",gridX=gx,gridZ=gz,rotation=0})
            assert(r=="OK","build "..gx.."/"..gz.." "..tostring(r))
            for _,id in Building.ids(w) do
                local f=Building.read(w,id)
                if f.gridX==gx and f.gridZ==gz then return id end
            end
            error("placed facility not present")
        end
        local function supply(n)
            local plan=assert(Inventory.plan(w,{{kind="GRANT",to="bag",contentId="MAT-01",quantity=n}},newId))
            assert(w.commit(w.context(),plan))
        end
        local function hp()return w.read("player","state").hp end
        local id
        repeat task.wait(.1) until #Enemy.ids(w)>6
        for _,k in Enemy.ids(w) do
            local row=Enemy.read(w,k)
            if row.population=="ROAM" and row.position.x>160 then id=k break end
        end
        assert(id,"missing actor")
        local original=Enemy.read(w,id)
        local function moveUnit(x,z,hide)
            local current=assert(Enemy.read(w,id))
            local nextRow=table.clone(if hide then original else current)
            if not hide then
                local def
                for _,v in Data.rules.enemies do if v.id=="ENEMY-BREAKER" then def=v end end
                nextRow.definitionId=def.id
                nextRow.position={x=x,y=3,z=z}
                nextRow.origin=table.clone(nextRow.position)
                nextRow.hp=def.baseHP
                nextRow.maxHp=def.baseHP
                nextRow.damage=def.basePlayerOrRobotDamage
                nextRow.facilityDamage=def.day1FacilityDamageRounded
                nextRow.nextAttackAt=0
            end
            assert(w.commit(w.context(),{expectedRevision=w.revision(),plans={{owner="Enemy",writes={{
                scope="enemies",key="unit:"..id,expected=current,nextValue=nextRow}}}}}))
        end
        mark("ready")
        repeat task.wait(.08) until workspace:GetAttribute("GateStart")
        at(-66,-54)
        supply(40)
        local fence=wall(-18,-14)
        local function fenceHp()
            local f=Building.read(w,fence)
            return if f then f.hp else 0
        end
        result.testEnemy=id
        result.wall=fence
        task.wait(.7)
        local function observe(phase,seconds)
            mark(phase)
            local startHp,startFence=hp(),fenceHp()
            local finishAt=os.clock()+seconds
            repeat
                local row=assert(Enemy.read(w,id))
                local u=w.read("player","state")
                local p=row.position
                local at=Vector3.new(p.x,p.y,p.z)
                local to=Vector3.new(table.unpack(u.position))
                local closest=Vector3.new(math.clamp(p.x,-72,-68),3,math.clamp(p.z,-56,-52))
                table.insert(result.samples,{phase,w.context().activeTimeMs,p.x,p.y,p.z,u.hp,fenceHp(),(at-to).Magnitude,(at-closest).Magnitude,row.nextAttackAt,u.position[1],u.position[3]})
                if u.hp<startHp or fenceHp()<startFence or w.context().phase~="ACTIVE" then break end
                task.wait(.08)
            until os.clock()>finishAt
            mark(phase.." end")
        end
        at(-63,-48)
        moveUnit(-82,-48)
        observe("side",7)
        moveUnit(0,0,true)
        task.wait(.4)
        at(-66,-54)
        moveUnit(-82,-54)
        observe("detour",9)
        moveUnit(0,0,true)
        task.wait(.6)
        supply(24)
        for _,pair in {{-17,-13},{-17,-15},{-16,-13},{-16,-15},{-18,-13},{-18,-15}} do
            wall(pair[1],pair[2])
        end
        assert(#Building.ids(w)==7)
        mark("back door")
        task.wait(.85)
        moveUnit(-82,-54)
        observe("around-seven",11)
        moveUnit(0,0,true)
        task.wait(.45)
        wall(-16,-14)
        assert(#Building.ids(w)==8)
        mark("ring")
        task.wait(1)
        moveUnit(-82,-54)
        observe("sealed",10)
        at(-80,-51)
        observe("reopen",6)
        moveUnit(0,0,true)
        for _,k in Building.ids(w) do
            local f=Building.read(w,k)
            table.insert(result.events,{f.gridX,f.gridZ,f.hp})
        end
    end)
    finish(if ok then "observed" else tostring(reason))
end)
