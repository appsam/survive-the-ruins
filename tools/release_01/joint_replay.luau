--!strict
-- The runner copies A's exact motion dependency to a temporary directory. No DataModel.
local M=require('./Motion')
local P=require('./MotionPose')
local cases,frames,rebinds=0,0,0
local tau=2*math.pi
local function test(key:string,fps:number,period:number,distance:number,speed:number)
 local s=P.new(key)
 local host=M.new(0,3,0,0,0)
 local pos,at,phase,prev,total=0,0,0,0,0
 local isRobot=s.robot>0
 local stride=if isRobot then 5.8 else s.profile.stride
 for i=1,8*fps do
  local now=i/fps
  if now<4.01 and now-at+1e-7>=period then
   at+=period
   pos=speed*at
  end
  local dead=now>=7.4
  local dt=M.step(host,now,pos,3,0,at,distance,false,dead)
  local pose=if dead then "DESTROY" elseif now>=6.7 and now<7.02 then "HIT" elseif now>=4.45 and now<=4.97 then (if isRobot then "WORK" else "ATTACK") elseif host.speed>.1 then "MOVE" else "IDLE"
  local age=if dead then now-7.4 elseif pose=="HIT" then now-6.7 else math.max(0,now-4.45)
  local activity=if isRobot and now>=5.5 and now<6.7 then "CHARGING" else nil
  local q=P.step(s,dt,host.speed,host.turn,pose,age,activity)
  if now<=4.4 then
   phase+=math.min(host.speed/stride,3.45)*dt*tau
   total+=math.atan2(math.sin(q[1]-prev),math.cos(q[1]-prev))
   prev=q[1]
  end
  if i%(math.floor(.34*fps))==0 then
   local before=table.clone(q)
   local copy=P.step(s,0,host.speed,host.turn,pose,age,activity)
   for j=1,12 do assert(before[j]==copy[j],"LOD rebind changed channels") end
   rebinds+=1
  end
  if now>6.45 and now<6.65 and isRobot then assert(math.abs(q[7]+16)<.01) end
  if dead and now>7.97 then assert(q[11]<-.17) end
  frames+=1
 end
 assert(math.abs(host.x-pos)<1e-5)
 assert(math.abs(phase-total)<1e-5,"unexpected gait restart")
 cases+=1
end
for _,fps in {15,24,30,60,120} do
 for _,ms in {200,500} do
  test("ENEMY-WALKER",fps,ms/1000,if ms==200 then 24 else 92,9)
  test("ENEMY-RUNNER",fps,ms/1000,if ms==200 then 24 else 92,14.4)
  test("BOT-01",fps,ms/1000,if ms==200 then 24 else 92,12)
 end
end
print("PASS",cases,"profiles",frames,"frames",rebinds,"same-clock rebinds")
