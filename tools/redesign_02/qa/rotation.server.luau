--!strict
-- Isolated copy only. Use public builds with prepared timber and scrap.
task.spawn(function()
    workspace:SetAttribute("TurnsReady",true)
    local deadline=os.clock()+140
    repeat task.wait(.1) until workspace:GetAttribute("TurnsBegin") or os.clock()>deadline
    assert(workspace:GetAttribute("TurnsBegin"))
    local events={}
    local ok,reason=pcall(function()
        local e=assert(binding)
        local w=assert(e.controller.world())
        assert(w.context().phase=="ACTIVE")
        local function at(x,z)
            e.player.Character:PivotTo(CFrame.new(x,3,z))
            task.wait(.22)
            trackCharacter(e)
        end
        local function grant(id,n)
            local plan=assert(Inventory.plan(w,{{kind="GRANT",to="bag",contentId=id,quantity=n}},newId))
            assert(w.commit(w.context(),plan))
        end
        at(-66,-52)
        local seq=6200
        for i,turn in {0,90,180,270} do
            for _,id in {"FAC-06","FAC-01"} do
                local fence=id=="FAC-06"
                local x,z=-20+2*(i-1),if fence then -12 else -15
                grant("MAT-01",if fence then 8 else 16)
                if not fence then grant("MAT-03",6) end
                local c=w.context()
                seq+=1
                local r=e.controller.handle(e.id,{v=1,seq=seq,sessionNonce=c.sessionNonce,runId=c.runId,command="Build.PlaceDirect",
                    payload={recipeId="RECIPE-"..id,gridX=x,gridZ=z,rotation=turn}})
                local rec={id=id,x=x,z=z,requested=turn,code=r.code}
                table.insert(events,rec)
                assert(r.code=="OK",id.." "..turn.." "..tostring(r.code))
                for _,k in Building.ids(w) do
                    local b=Building.read(w,k)
                    if b.gridX==x and b.gridZ==z then
                        rec.saved,rec.key,rec.w,rec.d=b.rotation,k,b.width*4,b.depth*4
                        rec.cx,rec.cz=b.x,b.z
                    end
                end
                assert(rec.saved==turn)
                task.wait(.37)
            end
        end
        assert(#Building.ids(w)==8)
    end)
    workspace:SetAttribute("TurnsData",HttpService:JSONEncode({events=events,ok=ok,reason=tostring(reason)}))
end)
