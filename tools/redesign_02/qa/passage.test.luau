--!strict
-- Use exact slab intersections for an independent 1.2-stud agent. Expose only
-- the production detour function in the temporary CLI mirror, never in the game.
local ai:any=require("./EnemyService")
local rules:any=require("./RuntimeData").rules
local size=rules.building.gridStuds
assert(size==4)
local function point(x:number,z:number)return {x=x,y=3,z=z}end
local panels:any={}
local casts=0
local largest=0
local function clear(_:any,a:any,b:any)
    casts+=1
    for _,f in panels do
        local low,high=0,1
        for _,axis in {"x","z"} do
            local d=b[axis]-a[axis]
            local rel=f.position[axis]-a[axis]
            if math.abs(d)<1e-7 then
                if math.abs(rel)<=2.6 then continue end
                low=2
                break
            end
            local c,e=(rel-2.6)/d,(rel+2.6)/d
            low=math.max(low,math.min(c,e))
            high=math.min(high,math.max(c,e))
            if low>high then break end
        end
        if low<=high then return false end
    end
    return true
end
local opts={world={},map={stepClear=clear},buildings={nearby=function()return panels end}}
local open,closed,corner,straight=0,0,0,0
local deepest=0
for k=1,4 do
    local origin=point(0,0)
    for _,side in {{-1,0},{1,0},{0,1},{0,-1}} do
        local n=size*k
        local start=point(side[1]*(n+3.05),side[2]*(n+3.05))
        for choice=0,8*k do
            local omitted=false
            local entry,skipped=nil,0
            panels={}
            for x=-k,k do for z=-k,k do
                if math.max(math.abs(x),math.abs(z))<k then continue end
                skipped+=1
                if choice==skipped then
                    omitted=math.abs(x)~=k or math.abs(z)~=k
                    continue
                end
                local panel={position=point(size*x,size*z),halfWidth=2,halfDepth=2,barricade=true,hp=200}
                if x==side[1]*k and z==side[2]*k then entry=panel end
                table.insert(panels,panel)
            end end
            if clear(nil,start,origin) then assert(omitted) straight+=1 continue end
            casts=0
            local path=ai.around(opts,start,origin,assert(entry))
            largest=math.max(largest,casts)
            if omitted then
                assert(path,"missed a passable gate "..k.." index "..choice)
                local last=start
                for _,p in path do
                    assert(not p.jump and clear(nil,last,p.point),"shortcut clips a corner")
                    last=p.point
                end
                assert(last.x==0 and last.z==0,"did not reach player")
                deepest=math.max(deepest,#path)
                open+=1
            else
                assert(not path,"leaked through a closed side or diagonally adjoining panels")
                if choice==0 then closed+=1 else corner+=1 end
            end
        end
    end
end
assert(open+straight+closed+corner==336)
assert(largest<=36,"cost regression "..largest)
print("PASS local corridor solver, 3/5/7/9 cells, four approach sides, every opening. Clear",straight,"detour",open,"sealed",closed,"corner-only",corner,"max path",deepest,"max collision checks",largest)
