-- Insert inside the existing LOCAL field-repair fixture, after the six robot checks.
grant("MAT-01",9)
local chosen
for _,grid in {{5,-3},{6,0},{-4,-2},{5,3}} do
	entry.player.Character:PivotTo(CFrame.new(grid[1]*4-1,3,grid[2]*4-3))
	trackCharacter(entry)
	local placed = pcall(command,"Build.PlaceDirect",{recipeId="RECIPE-FAC-06",gridX=grid[1],gridZ=grid[2],rotation=0})
	if placed then
		for _,id in Building.ids(w) do
			if Building.read(w,id).definitionId=="FAC-06" then chosen=id break end
		end
		break
	end
end
assert(chosen,"no valid barricade placement")
local f=Building.read(w,chosen)
local wounded=table.clone(f)
wounded.hp-=16
local key="facility:"..chosen
apply({expectedRevision=w.revision(),plans={{owner="Building",writes={{scope="facilities",key=key,expected=f,nextValue=wounded}}}}})
local function wood()
	local sum=0
	for _,id in Inventory.readContainer(w,"bag").orderedSlotItemRefs do
		local item=Inventory.readItem(w,id)
		if item.contentId=="MAT-01" then sum+=item.quantity end
	end
	return sum
end
entry.player.Character:PivotTo(CFrame.new(f.x+2,3,f.z))
trackCharacter(entry)
local stock,wear,t=wood(),Inventory.readItem(w,wrench).durability,w.context().activeTimeMs
local action=command("Action.Begin",{intent="REPAIR",targetId=chosen})
repeat
	task.wait(.14)
	if Building.read(w,chosen).hp==f.hp then break end
	command("Action.KeepAlive",{actionToken=action.actionToken})
until w.context().activeTimeMs-t>5000
local hp=Building.read(w,chosen).hp
local cost=stock-wood()
local debit=wear-Inventory.readItem(w,wrench).durability
assert(hp==200 and cost==1 and debit==1,"unexpected repair settlement")
workspace:SetAttribute("BarricadeProof",string.format("184->%d wood=%d wear=%d activeMs=%d",hp,cost,debit,w.context().activeTimeMs-t))
