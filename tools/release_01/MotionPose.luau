--!strict
-- Client presentation only. One state belongs to an actor lifetime, never to a mesh or a shared template.
local MotionPose = {}
local sin, cos, pi, clamp = math.sin, math.cos, math.pi, math.clamp
type Row = {number}
type Profile = {stride: number, lean: number, swing: number, reach: number, weight: number}
local function gait(stride: number, lean: number, swing: number, reach: number, weight: number): Profile
	return {stride=stride, lean=lean, swing=swing, reach=reach, weight=weight}
end
-- Visual stride in world studs per full cycle, pitch, hip swing, resting arm reach, mass.
local profiles: {[string]: Profile} = {
	["ENEMY-WALKER"]=gait(4.95, 9, 26, 24, 1),
	["ENEMY-RUNNER"]=gait(6.05, 17, 40, 15, .74),
	["ENEMY-BRUTE"]=gait(5.35, 8, 22, 13, 1.35),
	["ENEMY-SPITTER"]=gait(4.65, 13, 28, 10, .9),
	["ENEMY-BREAKER"]=gait(5.1, 11, 24, 22, 1.18),
	["ENEMY-BOSS-A"]=gait(6.8, 7, 21, 7, 1.5),
	["ENEMY-BOSS-B"]=gait(7.25, 5, 24, 15, 1.6),
}
export type State = {
	id: string, robot: number, profile: Profile, phase: number, clock: number,
	mix: number, steer: number, q: Row, target: Row, activity: string?, deposit: number,
	dead: boolean, death: number, started: boolean,
}
function MotionPose.new(key: string): State
	local bot = tonumber(string.match(key, "^BOT%-(%d%d)")) or 0
	return {
		id=key, robot=bot, profile=profiles[key] or profiles["ENEMY-WALKER"], phase=0, clock=0,
		mix=0, steer=0, q=table.create(12,0), target=table.create(12,0),
		activity=nil, deposit=1, dead=false, death=0, started=false,
	}
end
local function ramp(x: number): number
	local u = clamp(x,0,1)
	return u*u*(3-2*u)
end
local function pulse(t: number, a: number, b: number, c: number): number
	return ramp((t-a)/(b-a))*(1-ramp((t-b)/(c-b)))
end
local function finite(x: number, limit: number): number
	return if x==x then clamp(x,-limit,limit) else 0
end

local function infected(s: State, r: Row, pose: string, t: number)
	local p, id, m, turn = s.profile, s.id, s.mix, s.steer
	local phase = s.phase
	local step = sin(phase)*m
	local heave = (1-cos(phase*2))*.5*m
	local breath = sin(s.clock*2.22/p.weight)
	local run = id=="ENEMY-RUNNER"
	local heavy = id=="ENEMY-BRUTE" or id=="ENEMY-BOSS-B"
	local draw = if run then 34 else 14/p.weight
	local arm = draw*sin(phase-.31)*m
	local drag = if id=="ENEMY-WALKER" then .72 else 1
	r[2] = p.lean + breath*1.6 + (if run then 8 else 3)*m - 2.6*heave
	r[3] = (if heavy then 5 else 3)*step - 6*turn
	r[4] = 17*turn - 5*step + 3*sin(s.clock*1.35)
	r[5], r[6] = p.swing*step, -p.swing*step*drag
	r[7], r[8] = -p.reach-arm+2*breath, -p.reach*drag+arm-2*breath
	r[9], r[10] = -7-2*step, 7-2*step
	r[11] = .016*breath + (if run then .16 else .086)*heave
	r[12] = 5*step + 8*turn
	-- Windup is a visual response to an observed action, never a prediction of a hit.
	if pose=="WINDUP" or pose=="ATTACK" then
		local prep = if pose=="WINDUP" then ramp(t/.15) else pulse(t,0,.115,.225)
		local strike = if pose=="ATTACK" then pulse(t,.105,.247,.505) else 0
		local drive = strike-prep*.55
		r[2] += drive*15
		r[12] += 19*drive
		r[11] -= .09*prep
		if id=="ENEMY-SPITTER" then
			r[2] += drive*14
			r[4] *= .3
			r[7] += drive*23
			r[8] += drive*23
			r[9] -= 19*prep
			r[10] += 19*prep
		elseif heavy or id=="ENEMY-BOSS-A" then
			local lift = if heavy then 96 else 58
			r[7] -= lift*prep+31*strike
			r[8] -= lift*prep+36*strike
			r[11] -= .19*strike
			r[3] += (if heavy then 4 else -12)*drive
		else
			r[7] -= (if run then 52 else 19)*strike
			r[8] -= (if id=="ENEMY-BREAKER" then 86 else 62)*drive
			r[10] += 21*prep-9*strike
			r[3] -= 9*drive
		end
	end
end

local function machine(s: State, r: Row, pose: string, t: number, activity: string?)
	local b, m, turn = s.robot, s.mix, s.steer
	local worker = b==1 or b==2 or b==5
	local vibration = sin(s.phase*2)*m
	local slew = sin(s.clock*1.57)
	-- Both side groups are crawler assemblies. Never use the humanoid stride on these joints.
	r[2], r[3], r[4] = .6*slew+1.7*m, -2.1*turn, 5*slew+22*turn
	r[5], r[6] = .72*vibration+.64*turn, -.72*vibration-.64*turn
	r[7], r[8] = -3*m+1.6*vibration, -3*m-1.6*vibration
	r[9], r[10] = -.65*turn, -.65*turn
	r[11], r[12] = .014*math.abs(vibration), 2.2*turn
	if activity=="CHARGING" or pose=="CHARGE" then
		r[2], r[3], r[4] = 2+.38*slew, 0, -4
		r[7], r[8], r[9], r[10], r[11] = -16,-16,3,-3,-.025
	elseif activity=="DEPLETED" or activity=="MANUAL_STOP" then
		r[2], r[3], r[4], r[7], r[8] = 1,0,0,2,2
	elseif worker and (pose=="DEPOSIT" or s.deposit<.63) then
		local u = if pose=="DEPOSIT" then t else s.deposit
		local lift, spread = pulse(u,0,.22,.62), pulse(u,.15,.34,.59)
		r[2], r[7], r[8] = 4*spread,-32*lift,-32*lift
		r[9], r[10] = -13*spread,13*spread
	elseif worker and (pose=="WORK" or activity=="WORKING") then
		local u = t*(2*pi/.7)
		local dig = (1-cos(u))*.5
		r[2] += 6*dig
		r[4] = 5*sin(u)
		if b==1 then
			r[7], r[8] = -18+15*sin(u), -18+15*sin(u+.52)
			r[9], r[10] = -6*dig,6*dig
		elseif b==2 then
			r[7], r[8] = -28+34*dig,-28+34*dig
		else
			r[7], r[8] = -11+6*dig+2*sin(3*u),-11+6*dig-2*sin(3*u)
			r[12] += 3*sin(u)
		end
	elseif not worker and pose=="ATTACK" then
		local load, release = pulse(t,0,.11,.23), pulse(t,.10,.205,.49)
		if b==3 then
			r[7],r[8],r[12] = -18*load, 16*load-48*release, -11*load+17*release
		elseif b==4 then
			r[4],r[8],r[2] = 0,-8*load-15*release,-4*release
		else
			r[7],r[8],r[2] = -28*release,-28*release,-6*release
			r[9],r[10] = -9*load,9*load
		end
	end
end

-- dt and t in seconds. Pass rendered horizontal speed (studs/s), signed yaw rate (rad/s).
-- Output row is borrowed until the next call on this state. No shared mutable pose cache.
function MotionPose.step(s: State, dt: number, speed: number, turn: number, pose: string, t: number, activity: string?): Row
	dt = math.max(0,finite(dt,.1))
	t = math.max(0,finite(t,3600))
	speed = math.max(0,finite(speed,32))
	if pose=="DESTROY" or pose=="DEATH" then s.dead=true end
	if s.dead then
		speed,turn = 0,0
		s.death = math.max(s.death+dt,if pose=="DESTROY" or pose=="DEATH" then t else 0)
	end
	if activity=="DELIVERING" and s.activity~=activity and speed<.35 then s.deposit=0 end
	s.activity=activity
	s.deposit+=dt
	s.clock+=dt
	local m = ramp(speed/2.8)
	s.mix += (m-s.mix)*(1-math.exp(-dt*13))
	s.steer += (finite(turn/3,1)-s.steer)*(1-math.exp(-dt*12))
	local stride = if s.robot>0 then 5.8 else s.profile.stride
	s.phase = (s.phase+2*pi*math.min(speed/stride,3.45)*dt)%(2*pi)
	local r,q = s.target,s.q
	if s.robot>0 then machine(s,r,pose,t,activity) else infected(s,r,pose,t) end
	if s.dead then
		local u = ramp(s.death/.46)
		local bot = s.robot>0
		local drop = if bot then .22 elseif s.profile.weight>=1.5 then 2.26 else 1.42
		r[2], r[3], r[4] = (if bot then 10 else 31)*u,(if bot then -6 else 62)*u,-22*u
		r[5], r[6] = (if bot then 0 else 38)*u,(if bot then 0 else 64)*u
		r[7], r[8], r[9], r[10] = -42*u,-22*u,-15*u,18*u
		r[11], r[12] = -drop*u,-14*u
	elseif pose=="HIT" then
		local jolt = pulse(t,0,.064,.313)
		r[2] -= 17*jolt
		r[3] += 10*jolt
		r[4] -= 17*jolt
		r[7] += 17*jolt
		r[8] += 12*jolt
	end
	local blend = if s.started then 1-math.exp(-dt*(if pose=="HIT" then 30 else 21)) else 1
	s.started=true
	q[1]=s.phase
	for i=2,12 do
		-- Bound abrupt event changes independently of render frequency.
		local rate = if i==11 then 10 else (if i==7 or i==8 then 590 else 370)
		local limit = if dt==0 then 0 else math.min(dt,1/24)*rate
		q[i]+=clamp((r[i]-q[i])*blend,-limit,limit)
	end
	return q
end

function MotionPose.frames(q: Row, scale: number): {CFrame}
	local rad = math.rad
	return {
		CFrame.new(0,q[11]*scale,0)*CFrame.Angles(rad(q[2]),rad(q[12]),rad(q[3])),
		CFrame.Angles(0,rad(q[4]),0),
		CFrame.Angles(rad(q[5]),0,0), CFrame.Angles(rad(q[6]),0,0),
		CFrame.Angles(rad(q[7]),0,rad(q[9])), CFrame.Angles(rad(q[8]),0,rad(q[10])),
	}
end
return table.freeze(MotionPose)
