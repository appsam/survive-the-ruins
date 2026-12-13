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
	individual: boolean, offset: number, pace: number, draw: number,
}
-- Hash the stable entity ID once. A golden-turn step separates sequential numeric
-- suffixes, including decimal rollovers. An absent seed keeps the old zero phase.
local function initialPhase(seed: string?): number
	if not seed or seed=="" then return 0 end
	local suffix = string.match(seed,"%d+$") or ""
	local hash = 17
	for i=1,#seed-#suffix do
		hash = (hash*131+string.byte(seed,i))%65521
	end
	local serial = tonumber(string.sub(suffix,-8)) or 0
	return 2*pi*((hash*.61803398875+serial*.61803398875)%1)
end
function MotionPose.new(key: string, seed: string?): State
	local individual = key=="ENEMY-WALKER" or key=="ENEMY-RUNNER" or key=="ENEMY-BRUTE"
	local offset = if individual then initialPhase(seed) else 0
	local q = table.create(12,0)
	q[1] = offset
	local bot = tonumber(string.match(key, "^BOT%-(%d%d)")) or 0
	return {
		id=key, robot=bot, profile=profiles[key] or profiles["ENEMY-WALKER"], phase=offset, clock=0,
		individual=individual, offset=offset, pace=0, draw=0,
		mix=0, steer=0, q=q, target=table.create(12,0),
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

-- Visual only. The torso faces +Z. Counter its pitch in the legs so that
-- leaning to run does not carry both feet behind the hips.
local function stridePose(s: State, r: Row)
	local phase, m, turn = s.phase, s.mix, s.steer
	local breath = sin(s.clock*2.22/s.profile.weight+s.offset)
	local look = sin(s.clock*1.34+s.offset)
	local fast = s.pace
	local swing = sin(phase)
	local step = swing*m
	local pass = (1-swing*swing)*m
	local pump = sin(phase-.34)*m
	local lean, left, right
	if s.id=="ENEMY-RUNNER" then
		-- Paired short strides become a low forward sprint with opposing arms.
		lean = 13+2*breath+(6+12*fast)*m-4*pass
		r[3], r[4] = 5*step-13*turn, 5*look-8*step+25*turn
		left = (28+21*fast)*step
		right = -left
		r[7], r[8] = -23-6*breath-(28+32*fast)*pump, -16+4*breath+(28+32*fast)*pump
		r[9], r[10] = -12-6*step-9*turn, 12-6*step-9*turn
		r[11], r[12] = .033*breath+(.12+.09*fast)*pass-.07*m, 13*step+11*turn
	elseif s.id=="ENEMY-BRUTE" then
		-- A wide weight shift, shoulders trailing the feet, then a heavy plant.
		lean = 7+2.4*breath+7*m-4*pass
		r[3], r[4] = 9*sin(phase-.5)*m-9*turn, 4*look-5*step+20*turn
		left = (26+7*fast)*step
		right = -left
		r[7], r[8] = -15-17*pump+4*breath, -20+21*pump-4*breath
		r[9], r[10] = -19-6*step-6*turn, 19-6*step-6*turn
		r[11], r[12] = .048*breath+.15*pass-.085*m, 13*pump+17*turn
	else
		-- A longer left step and a lagging right foot, one arm already reaching.
		local lurch = sin(phase-.45)*m
		lean = 12+3*breath+5*m+5*lurch-3*pass
		r[3], r[4] = -4+7*lurch-10*turn, 8*look-7*step+27*turn
		left = (29+10*fast)*step
		right = -(21+7*fast)*sin(phase-.30)*m
		r[7], r[8] = -44-21*pump+5*breath, -20+26*lurch-6*breath
		r[9], r[10] = -9-7*step-7*turn, 13-4*step-7*turn
		r[11], r[12] = .034*breath+.12*pass-.055*m+.035*lurch, 10*step+14*turn
	end
	r[2] = lean
	r[5],r[6] = left-lean+4*turn,right-lean-4*turn
end

-- All three stages fit the existing .52 s observed action. A separate WINDUP
-- can hold the draw. Never synthesize an attack from speed or target distance.
local function aim(r: Row, prep: number, strike: number, i: number, back: number, out: number)
	r[i] = r[i]*(1-prep-strike)+back*prep+out*strike
end
local function assault(s: State, r: Row, pose: string, t: number)
	local runner, brute = s.id=="ENEMY-RUNNER", s.id=="ENEMY-BRUTE"
	local peak = if runner then .09 elseif brute then .16 else .13
	local extend = if runner then .197 elseif brute then .30 else .254
	local prep = if pose=="WINDUP" then ramp(t/peak) else pulse(t,0,peak,extend)
	if pose=="ATTACK" and s.draw>0 then
		prep = math.max(prep,s.draw*(1-ramp((t-peak)/(extend-peak))))
	end
	local strike = if pose=="ATTACK" then pulse(t,peak,extend,.505) else 0
	local follow = if pose=="ATTACK" then pulse(t,extend,extend+.075,.51) else 0
	if brute then
		aim(r,prep,strike,2,-10,36)
		aim(r,prep,strike,3,3,-6)
		aim(r,prep,strike,7,-108,-39)
		aim(r,prep,strike,8,-115,-44)
		aim(r,prep,strike,9,-30,-7)
		aim(r,prep,strike,10,30,7)
		aim(r,prep,strike,11,.07,-.28)
		aim(r,prep,strike,12,-9,12)
		r[2] += 6*follow
	elseif runner then
		aim(r,prep,strike,2,8,42)
		aim(r,prep,strike,3,11,-13)
		aim(r,prep,strike,7,29,-105)
		aim(r,prep,strike,8,-72,-38)
		aim(r,prep,strike,9,-17,-4)
		aim(r,prep,strike,10,13,23)
		aim(r,prep,strike,11,-.17,.08)
		aim(r,prep,strike,12,27,-24)
		r[3] -= 6*follow
	else
		aim(r,prep,strike,2,1,32)
		aim(r,prep,strike,3,-16,14)
		aim(r,prep,strike,7,-66,8)
		aim(r,prep,strike,8,36,-103)
		aim(r,prep,strike,9,-15,-29)
		aim(r,prep,strike,10,35,-11)
		aim(r,prep,strike,11,-.11,-.04)
		aim(r,prep,strike,12,-29,27)
		r[12] += 7*follow
	end
	aim(r,prep,strike,4,10,-9)
	aim(r,prep,strike,5,9,-32)
	aim(r,prep,strike,6,-19,12)
end

local function recoil(s: State, r: Row, t: number)
	local runner, brute = s.id=="ENEMY-RUNNER", s.id=="ENEMY-BRUTE"
	local kick = pulse(t,0,if brute then .097 else .061,.265)
	local settle = pulse(t,.12,.205,.32)
	local side = if runner then -1 else 1
	r[2] += (if brute then -16 elseif runner then -33 else -26)*kick+6*settle
	r[3] += side*(if brute then 8 else 16)*kick
	r[4] -= side*28*kick
	r[12] += side*(16*kick-7*settle)
	r[7] += 27*kick
	r[8] += (if brute then -16 else 19)*kick
	r[11] -= (if brute then .15 else .073)*kick
end

local function collapse(s: State, r: Row)
	local runner, brute = s.id=="ENEMY-RUNNER", s.id=="ENEMY-BRUTE"
	local t = s.death
	local u = ramp((t-.035)/(if runner then .31 elseif brute then .47 else .40))
	local buckle = pulse(t,0,.103,.30)
	local impact = pulse(t,.29,.44,.59)
	local side = if runner then -1 else 1
	r[2] = (if runner then 78 elseif brute then -48 else 28)*u+12*buckle
	r[3] = (if runner then -21 elseif brute then 49 else 73)*u-6*buckle
	r[4] = -26*side*u
	r[5],r[6] = (if runner then -19 else 37)*u-14*buckle, (if brute then 29 else 57)*u+17*buckle
	r[7],r[8] = (if runner then -94 else -51)*u, (if brute then 12 else -30)*u
	r[9],r[10] = -28*u-16*buckle,23*u+19*buckle
	r[11] = -(if brute then 1.56 else 1.43)*u-.16*buckle-.075*impact
	r[12] = -16*side*u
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
	if s.individual then
		if s.dead then
			collapse(s,r)
		else
			s.pace += (ramp((speed-3)/7)-s.pace)*(1-math.exp(-dt*10))
			stridePose(s,r)
			if pose=="WINDUP" or pose=="ATTACK" then
				if pose=="WINDUP" then s.draw = ramp(t/.12) end
				assault(s,r,pose,t)
			else
				s.draw = 0
				if pose=="HIT" then recoil(s,r,t) end
			end
		end
	elseif s.robot>0 then machine(s,r,pose,t,activity) else infected(s,r,pose,t) end
	if not s.individual and s.dead then
		local u = ramp(s.death/.46)
		local bot = s.robot>0
		local drop = if bot then .22 elseif s.profile.weight>=1.5 then 2.26 else 1.42
		r[2], r[3], r[4] = (if bot then 10 else 31)*u,(if bot then -6 else 62)*u,-22*u
		r[5], r[6] = (if bot then 0 else 38)*u,(if bot then 0 else 64)*u
		r[7], r[8], r[9], r[10] = -42*u,-22*u,-15*u,18*u
		r[11], r[12] = -drop*u,-14*u
	elseif not s.individual and pose=="HIT" then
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
