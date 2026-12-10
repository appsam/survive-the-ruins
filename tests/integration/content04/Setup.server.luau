--!strict
assert(game:GetService("RunService"):IsStudio() and game.PlaceId==0 and game.GameId==0)
local assets=game:GetService("ServerStorage").DistrictAssets
local district=require(assets.District)
local map=district.build()
map.Parent=workspace
local gallery=Instance.new("Model")
gallery.Name="Gallery"
gallery.Parent=workspace
local function at(x:number,y:number,z:number)
	return CFrame.new(2300+x,y,z)
end
local base=Instance.new("Part")
base.Name="Ground"
base.Size=Vector3.new(150,1,110)
base.CFrame=at(4,-.5,-12)
base.Anchored=true
base.Color=Color3.fromRGB(104,110,98)
base.Material=Enum.Material.Asphalt
base.Parent=gallery
for _,row in {{"HOUSE",-19,-13},{"REPAIR_SHOP",30,-28},{"WOOD",-35,2},{"ORE",-24,7},{"STONE",-28,5},
	{"SCRAP",-20,8},{"FURNITURE",-9,6},{"WORKBENCH",7,8},{"STORAGE",13,7},{"BARRICADE",18,7},
	{"WALKER",-4,12},{"WORKER",2,13},{"SALVAGE_PIPE",6,14},{"LAMP",12,14}} do
	district.place(gallery,row[1],row[1],at(row[2],0,row[3]))
end
local spawn=Instance.new("SpawnLocation")
spawn.Name="LocalSpawn"
spawn.Size=Vector3.new(4,.1,4)
spawn.CFrame=at(-4,.07,17)
spawn.Anchored=true
spawn.Transparency=1
spawn.CanCollide=false
spawn.Duration=0
spawn.Parent=workspace
for _,player in game.Players:GetPlayers() do
	if player.Character then player.Character:PivotTo(spawn.CFrame+Vector3.yAxis*3) end
end
local probe=require(script.Parent.Probe)
task.delay(3,function() probe(map,district) end)
task.defer(function()
	local result=require(script.Parent.AuthorityProbe)(map)
	workspace:SetAttribute("AuthorityProbe",game:GetService("HttpService"):JSONEncode(result))
end)
