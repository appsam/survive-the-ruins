--!strict
-- Unpublished Play fixture. The ordinary Main and its player session run independently.
local Enemy = require("@game/ServerScriptService/Server/services/EnemyService")
local Player = require("@game/ServerScriptService/Server/services/PlayerService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Runtime = require("@game/ServerScriptService/Server/config/RuntimeData")
local Fixture = require("./EnemyCases")
local CombatFixture = require("./CombatCases")

return function()
	assert(game:GetService("RunService"):IsStudio() and game.GameId == 0)
	local root = Instance.new("Folder")
	root.Name = "CONTENT01 QA"
	root.Parent = workspace
	local stage = Instance.new("Folder")
	stage.Name = "Occluders"
	stage.Parent = root
	local function part(name, size, pos, color, parent)
		local p = Instance.new("Part")
		p.Name, p.Size, p.Position, p.Color = name, size, pos, color
		p.Anchored, p.CanCollide, p.Parent = true, true, parent
		return p
	end
	local altitude = 300
	local function vec(p) return Vector3.new(p.x, altitude + p.y, p.z) end
	local gray = Color3.fromRGB(98, 108, 122)
	part("Fixture deck", Vector3.new(320, 1, 42), Vector3.new(0, altitude-2, 0), gray, root)
	local rig = part("Attacker", Vector3.new(2,4,2), Vector3.new(0,altitude,0), Color3.fromRGB(66,155,220),root)
	local foe = part("Defender", Vector3.new(3,5,3), Vector3.new(0,altitude,0), Color3.fromRGB(201,86,67),root)
	rig.CanCollide, foe.CanCollide = false, false
	local params = RaycastParams.new()
	params.FilterType, params.FilterDescendantsInstances = Enum.RaycastFilterType.Include, {stage}
	local rays = 0
	local function ray(a,b)
		rays += 1
		local first, last = vec(a), vec(b)
		local hit = if first ~= last then workspace:Raycast(first,last-first,params) else nil
		return if hit then hit.Distance else nil
	end
	local function facing()
		local v = rig.CFrame.LookVector
		return math.atan2(v.X, -v.Z)
	end
	local stats = {}
	local function view(label, center)
		root:SetAttribute("Stage",label)
		root:SetAttribute("Center",center)
		task.wait(.35)
	end
	local function strike(f)
		local reply = f.send("Action.Begin",{intent="ATTACK"})
		if reply.code == "OK" then
			assert(f.send("Action.End",{actionToken=reply.result.actionToken}).code == "OK")
		end
		return reply.code
	end
	local function pose(f, x, z, towards)
		local pos = Vector3.new(x, altitude, z)
		rig.CFrame = CFrame.lookAt(pos,pos + towards)
		f.pose(x, nil, z)
	end
	local function equip(f,id)
		local item = f.grant(id)
		f.inventory({{kind="QUICKSLOT", index=1, itemId=item}})
		return item
	end
	local f = Fixture({roaming=3,ray=ray,facing=facing})
	f.step()
	local u = assert(Enemy.read(f.world,"enemy:1"))
	foe.Position = vec(u.position)
	local hammer = equip(f,"BOSS-04")
	local panel = part("Facility wall",Vector3.new(1,8,8),Vector3.new(35,altitude,0),gray,stage)
	pose(f,33,0,Vector3.xAxis)
	view("Facility wall / forward swing",35)
	assert(strike(f) == "INVALID_TARGET")
	assert(Inventory.readItem(f.world,hammer).durability == 320)
	-- Split the wall into two jambs, with an actual opening along the former attack ray.
	panel.Position += Vector3.new(0,0,7)
	part("Other jamb",panel.Size,Vector3.new(35,altitude,-7),gray,stage)
	pose(f,33,0,-Vector3.xAxis)
	assert(strike(f) == "INVALID_TARGET")
	pose(f,33,0,Vector3.xAxis)
	f.advance(200); f.step()
	local initialHP = Player.read(f.world).hp
	local opportunities, landed = 1, if initialHP < 100 then 1 else 0
	for _ = 1,3 do
		local before = Player.read(f.world).hp
		f.advance(1400); f.step()
		opportunities += 1
		if Player.read(f.world).hp < before then landed += 1 end
	end
	assert(landed == opportunities)
	view("Open doorway / impact",35)
	assert(strike(f) == "OK" and Inventory.readItem(f.world,hammer).durability == 319)
	assert(#Enemy.ids(f.world) == 0)
	stats.door = {reachableCandidates=3, damageOpportunities=opportunities, ticksWithDamage=landed,
		playerLoss=100-Player.read(f.world).hp, hammerWear=1}
	-- Exercise the R16 queue with real navigation mesh results through the opening.
	local paths = 0
	local function compute(from, goal, finish)
		local cancelled = false
		task.defer(function()
			local path = game:GetService("PathfindingService"):CreatePath()
			local ok = pcall(function() path:ComputeAsync(vec(from), vec(goal)) end)
			local points = nil
			if ok and path.Status == Enum.PathStatus.Success then
				paths += 1
				points = {}
				for _, waypoint in path:GetWaypoints() do
					local p = waypoint.Position
					table.insert(points,{point={x=p.X,y=math.max(0,p.Y-altitude),z=p.Z},
						jump=waypoint.Action==Enum.PathWaypointAction.Jump})
				end
			end
			path:Destroy()
			if not cancelled then finish(points) end
		end)
		return function() cancelled=true end
	end
	local group = Fixture({roaming=3,ray=ray,path=compute,facing=facing})
	group.step()
	pose(group,24,0,Vector3.xAxis)
	view("Three approach paths / doorway",31)
	local crossed, lastHP, hitTicks, samples = {}, 100, 0, 0
	local actors = {}
	for _,id in Enemy.ids(group.world) do
		actors[id]=part(id,Vector3.new(2,4,2),vec(Enemy.read(group.world,id).position),foe.Color,root)
		actors[id].CanCollide=false
	end
	for _=1,40 do
		task.wait(.1)
		group.advance(100)
		local death = group.step()
		if death then break end
		samples+=1
		for id,actor in actors do
			local pos=Enemy.read(group.world,id).position
			actor.Position=vec(pos)
			if pos.x<35 and math.abs(pos.z)<3 then crossed[id]=true end
		end
		local hp=Player.read(group.world).hp
		if hp<lastHP then hitTicks+=1 end
		lastHP=hp
	end
	local entries=0
	for _,_ in crossed do entries+=1 end
	assert(paths>=3 and entries==3 and hitTicks>0, ("path=%d crossings=%d hitTicks=%d"):format(paths,entries,hitTicks))
	stats.approach={paths=paths,crossed=entries,samples100ms=samples,hitTicks=hitTicks,playerLoss=100-lastHP}
	local g = CombatFixture()
	local gun = g.grant("RANGED-06"); g.hold(gun); g.grant("AMMO-04",2)
	g.ports.obstruction = function(t)
		local a,b=t.origin,t.direction
		return ray({x=a[1],y=a[2],z=a[3]},{x=a[1]+b[1]*t.rangeStuds,y=a[2]+b[2]*t.rangeStuds,z=a[3]+b[3]*t.rangeStuds})
	end
	g.setPlayer(function(p) p.position={33,0,0}; p.facing=facing() end)
	g.enemy("near",36,0,0); g.enemy("behind",40,0,0)
	assert(g.send("Combat.Reload",{weaponItemId=gun}).code=="OK")
	g.advance(2800); g.tick()
	panel.Position = Vector3.new(35,altitude,0)
	assert(strike(g)=="OK" and g.world.read("enemies","near")==100)
	g.advance(1000)
	panel.Position += Vector3.new(0,0,7)
	assert(strike(g)=="OK" and g.world.read("enemies","near")<100 and g.world.read("enemies","behind")==100)
	stats.shotgun={rounds=2, wear=150-g.item(gun).durability, unblockedDamage=100-g.world.read("enemies","near")}
	for _,region in {"A","B"} do
		local b = Fixture({twoArenas=true,ray=ray,facing=facing})
		local rule=Runtime.rules.expansion[region]
		assert(b.world.hitBarrier(b.world.context(),region,rule.barrierHP,rule.requiredGrade))
		b.step()
		local boss=assert(Enemy.read(b.world,"enemy:1"))
		local startHP=boss.hp
		local weapon=equip(b,"BOSS-04")
		local x=boss.origin.x
		foe.Position=vec(boss.origin)
		view("Boss "..region,x)
		local attacks, avoided=0,0
		local patterns, casts, summons = {}, {}, 0
		-- Fixture clock and controlled strafes exercise server commands at their real active-time interval.
		while boss do
			local position = boss.position
			foe.Position = vec(position)
			local side = if position.x < x then 1 else -1
			pose(b,position.x + side*3,position.z,-side*Vector3.xAxis)
			local code = strike(b)
			assert(code=="OK", region .. " HP " .. boss.hp .. ": " .. code)
			attacks+=1
			assert(attacks<=math.ceil(startHP/65))
			local current=Enemy.read(b.world,"enemy:1")
			root:SetAttribute("BossHP",if current then current.hp else 0)
			if not current then break end
			for _ = 1,6 do
				local before=assert(Enemy.read(b.world,"enemy:1"))
				local warning=Enemy.telegraph(b.world,"enemy:1")
				root:SetAttribute("Attack", if warning then warning.pattern else "")
				summons=math.max(summons,before.summonsIssued or 0)
				if before.windup then
					if not casts[before.windup.due] then
						casts[before.windup.due]=true
						local name=before.windup.pattern
						patterns[name]=(patterns[name] or 0)+1
					end
					local aim, origin = before.windup.aim, before.position
					local best, escape = -1, nil
					for _,cx in (if region=="A" then {101,129} else {-134,-102}) do
						for _,cz in {-8,8} do
							local corner = Vector3.new(cx,0,cz)
							local start, finish = Vector3.new(origin.x,0,origin.z), Vector3.new(aim.x,0,aim.z)
							local segment = finish-start
							local t = if segment.Magnitude>0 then math.clamp((corner-start):Dot(segment)/segment:Dot(segment),0,1) else 0
							local clearance = (corner-(start+t*segment)).Magnitude
							if clearance>best then best,escape=clearance,corner end
						end
					end
					assert(escape)
					pose(b,escape.X,escape.Z,Vector3.xAxis)
					avoided+=1
				end
				b.advance(200)
				local death = b.step()
				assert(not death,"fixture combatant died")
			end
			if attacks%10==0 then task.wait(.08) end
			boss=Enemy.read(b.world,"enemy:1")
		end
		local reward=b.world.read("resources","loot:defeat:enemy:1")
		assert(reward and b.service.bossPhase(region)=="DEFEATED_WAIT")
		assert(Enemy.hasBlueprint(b.world,if region=="A" then "BP-BOSS-03" else "BP-BOSS-04"))
		stats[region]={fromHP=startHP,hitCommands=attacks,wear=320-Inventory.readItem(b.world,weapon).durability,
			patterns=patterns,summons=summons,windupSamples=avoided,remainingPlayerHP=Player.read(b.world).hp,core=reward.items[1].contentId}
	end
	stats.raycasts=rays
	root:SetAttribute("Stage","Complete")
	return stats
end
