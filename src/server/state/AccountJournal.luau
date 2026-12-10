--!strict
local ChangeSet = require("./ChangeSet")
local Coordinator = require("./Coordinator")
local Runtime = require("../config/RuntimeData")
type Counts = {[string]: number}
local Journal = {}

function Journal.add(read: Coordinator.ReadPort, batch: ChangeSet.Batch, metric: string, amount: number)
	if amount <= 0 then return end
	local previous = read.read("accountPlayer",metric)
	local plan: ChangeSet.Plan = {owner="Player", writes={{scope="accountPlayer", key=metric,
		expected=previous, nextValue=(if type(previous)=="number" then previous else 0)+amount}}}
	table.insert(batch.plans,plan)
end

function Journal.withChanges(read: Coordinator.ReadPort, batch: ChangeSet.Batch): ChangeSet.Batch
	local delta: Counts = {}
	for _,plan in batch.plans do
		for _,w in plan.writes do
			local old, nextValue = w.expected,w.nextValue
			local metric: string? = nil
			if w.scope=="enemies" and string.sub(w.key,1,5)=="unit:" and type(old)=="table" and nextValue==nil and not old.summoner then
				metric = if old.population=="BOSS" then "lifetimeBossKills:" .. tostring(old.definitionId) else "lifetimeEnemyKills"
			elseif w.scope=="facilities" and string.sub(w.key,1,9)=="facility:" and old==nil and type(nextValue)=="table" then
				metric = "lifetimeFacilitiesPlaced"
			elseif w.scope=="regions" and type(old)=="table" and type(nextValue)=="table" and old.status~="OPEN" and nextValue.status=="OPEN" then
				metric = "regionFirstOpened:" .. w.key
			end
			if metric then delta[metric]=(delta[metric] or 0)+1 end
		end
	end
	if next(delta)==nil then return batch end
	local result=table.clone(batch)
	result.plans=table.clone(batch.plans)
	for metric,n in delta do Journal.add(read,result,metric,n) end
	return result
end

function Journal.view(read: Coordinator.ReadPort, activeMs: number)
	local records: Counts = {}
	local milestones: {[string]:boolean} = {}
	for _,m in (Runtime.achievements.achievements :: unknown) :: {{id:string,metric:string,targetId:string?,threshold:number}} do
		local key=m.metric .. (if m.targetId then ":" .. m.targetId else "")
		local n=read.read("accountPlayer",key) or read.read("meta",key)
		records[key]=if type(n)=="number" then n else 0
		if key=="bestCompletedDays" then records[key]=math.max(records[key],math.floor(activeMs/Runtime.rules.world.dayDurationMs)) end
		milestones[m.id]=records[key]>=m.threshold
	end
	for _,key in {"bestNoDeathDays","lifetimeCrafts","lifetimeDeaths","successfulRevives","priorActiveMs"} do
		local n=read.read("accountPlayer",key) or read.read("meta",key)
		records[key]=if type(n)=="number" then n else 0
	end
	records.lifetimeActiveSeconds=math.floor((records.priorActiveMs+activeMs)/1000)
	if not read.read("runProgress","revivalCount") then
		records.bestNoDeathDays=math.max(records.bestNoDeathDays,math.floor(activeMs/Runtime.rules.world.dayDurationMs))
	end
	return {records=records,milestones=milestones}
end
return table.freeze(Journal)
