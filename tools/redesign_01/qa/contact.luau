-- Tests operate on local numeric points only. No Roblox services, clients or purchases.
local clip = require("../StopAtContact")
local function p(x,y,z) return {x=x,y=y,z=z} end
local o=p(0,0,0)
local function distance(a,b)
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
local function cross(a,b,goal)
    local entry=assert(clip(a,b,goal,2.4))
    assert(math.abs(distance(entry,goal)-2.4)<1e-7)
    assert(math.abs(distance(a,entry)+distance(entry,b)-distance(a,b))<1e-7)
    return entry
end
assert(math.abs(cross(p(-4,0,0),p(4,0,0),o).x+2.4)<1e-7)
for _, pair in {
    {o,o},{o,p(4,0,0)},{p(1,0,0),o},{p(3,0,0),p(4,0,0)},
    {p(-5,0,3),p(5,0,3)},{p(8,0,0),p(4,0,0)},{p(9,0,0),p(9,0,0)},
    {p(0,4,0),p(0,3,0)},{p(2.4,0,0),o},
} do
    assert(clip(pair[1],pair[2],o,2.4)==nil)
end
for angle=0,359 do
    local a=math.rad(angle)
    local goal=p(-97,3,-40)
    cross(p(-97+math.cos(a)*5,3,-40+math.sin(a)*5),goal,goal)
    cross(p(-97+math.cos(a)*5,4,-40+math.sin(a)*5),p(-97,3.65,-39.8),goal)
end
print("PASS 721 boundary intersections, 9 non-entries. World sight and route checks remain separate.")
