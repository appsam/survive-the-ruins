--!strict
local Motion = require("./Motion")
local cases=0
local function expect(ok:boolean, reason:string)
    assert(ok,reason)
    cases+=1
end
local function simulate(fps:number, period:number, speed:number, distance:number, jitter:boolean)
    local p=Motion.new(0,3,0,0,0)
    local idle=0
    local maxError=0
    local samples=0
    local lastPos=0
    local nextSample=period
    local transmitted=0
    local order=0
    for i=1,8*fps do
        local t=i/fps
        if t+1e-7>=nextSample then
            order+=1
            transmitted=order*period
            nextSample=transmitted+period+(if jitter then ((order*17)%9-4)*.018 else 0)
        end
        local target=transmitted*speed
        local prevYaw=p.yaw
        Motion.step(p,t,target,3,0,transmitted,distance,false,false)
        assert(p.x>=lastPos-1e-7 and p.x<=target+1e-7 and p.speed==p.speed and p.speed<=30)
        assert(math.abs(math.atan2(math.sin(p.yaw-prevYaw),math.cos(p.yaw-prevYaw)))<=11.01/fps)
        if order>=2 then
            if math.abs(p.x-lastPos)<1e-5 then idle+=1 end
            samples+=1
            maxError=math.max(maxError,p.error)
        end
        lastPos=p.x
    end
    if distance<=8 then expect(maxError<=1.10001,"near gap") end
    if not jitter and distance==45 then expect(idle/samples<.1,"continuous travel") end
    for i=1,3*fps do Motion.step(p,8+i/fps,transmitted*speed,3,0,transmitted,distance,false,false) end
    expect(p.error<.001 and p.speed<.01,"stop")
    print("sample",fps,period,speed,distance,jitter,idle,samples,maxError)
end
for _,fps in {15,30,60,120} do
    simulate(fps,.2,9,45,false)
    simulate(fps,.2,14.4,6,true)
    simulate(fps,.5,9,98,true)
    simulate(fps,2,4,170,false)
end
local p=Motion.new(0,3,0,0,nil)
Motion.step(p,.2,2,3,0,.2,30,false,false)
Motion.step(p,.25,2,3,0,.2,30,true,false)
expect(p.error==0 and p.x==2,"impact position")
Motion.step(p,.26,2,3,0,.2,30,false,false)
expect(p.x==2,"no rewind after impact")
Motion.step(p,.28,-20,3,14,.28,30,false,false)
expect(p.x==-20 and p.z==14 and p.speed==0,"warp reset")
Motion.step(p,1.6,0,1,2,.29,30,false,false)
expect(p.z==2 and p.speed==0 and p.error==0,"client frame stall")
local dt=Motion.step(p,1.7,0,1,2,.30,30,false,true)
expect(dt>0 and p.speed==0 and p.turn==0,"death clock")
Motion.step(p,1,10,10,10,nil,25,false,false)
expect(p.x==0,"old local time")
local s=Motion.new(0,0,0,1,1)
Motion.step(s,1.1,.05,0,-1,1.1,10,false,false)
Motion.step(s,1.2,0,0,-2,1.2,10,false,false)
expect(math.abs(s.turn)<2,"angle wraps on shortest arc")
for _,range in {13,17.99,18.01,23} do
for _,hz in {15,30,60} do
    local lag=Motion.new(0,3,0,0,0)
    local stalled=0
    for i=1,4*hz do
        local time=i/hz
        local moment=math.floor(time*2)*.5
        local previous=lag.x
        Motion.step(lag,time,moment*7,3,0,moment,range,false,false)
        assert(lag.error<=(if range<=18 then 2.75 else 9))
        if time>1.1 and lag.x==previous then stalled+=1 end
    end
    expect(stalled<=4,"delayed 500ms sample should not stop midway")
end
end
print("assertions",cases)
