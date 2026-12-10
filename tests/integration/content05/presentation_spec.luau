--!strict
local p=require("../../../src/client/presentation/PresentationMath")
for t,expected in {[0]=1,[15]=.5,[30]=0,[510]=0,[525]=.5,[540]=1,[650]=1,[720]=1,[750]=0} do
    assert(p.night(t)==expected,"light at "..t)
end
for t,expected in {[0]=6,[270]=12,[540]=18,[630]=0,[720]=6} do
    assert(p.clockHours(t)==expected,"clock at "..t)
end
assert(p.crosses(-3,0,0,6,0,0,1,1,1))
assert(not p.crosses(-3,2,0,6,0,0,1,1,1))
assert(not p.crosses(-3,0,0,1,0,0,1,1,1))
assert(p.crosses(-3,0,0,6,2,0,1,1,1))
print("PASS daylight, time-of-day and finite camera segment")
