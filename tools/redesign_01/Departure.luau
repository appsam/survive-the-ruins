--!strict
-- A pair of reusable straps and a signal lamp sit on the two actual roadside caches.
-- They carry no loot key, physics or action. Never decorate Recovery or a dummy.
local Run=game:GetService("RunService")
if not Run:IsStudio() or game.GameId~=0 or game.PlaceId~=0 then return end
local map=workspace:WaitForChild("RuinsDistrict",30)
if not map then return end
local player=game.Players.LocalPlayer
local links={}
local shown={}
local function trim(p:BasePart)
    if shown[p] then return end
    local id=p:GetAttribute("LootSiteId")
    if id~="Outdoor-06" and id~="Outdoor-07" then return end
    local model=Instance.new("Model")
    model.Name="Carrier_"..id
    local function part(name,size,x,y,z,color,kind)
        local a=Instance.new("Part")
        a.Name=name
        a.Size=size
        a.Material=kind or Enum.Material.Metal
        a.Color=color
        a.Anchored=true
        a.CanQuery=false
        a.CanTouch=false
        a.CanCollide=false
        a.CastShadow=false
        a.CFrame=p.CFrame*CFrame.new(x,y,z)
        a.Parent=model
        return a
    end
    local dark=Color3.fromRGB(42,65,61)
    local ochre=Color3.fromRGB(228,158,44)
    local rim=Color3.fromRGB(149,162,144)
    part("Case",Vector3.new(2.05,.69,1.65),0,.34,0,dark)
    part("Hinge",Vector3.new(2.12,.08,1.71),0,.64,0,rim)
    part("Cover",Vector3.new(2.1,.17,1.68),0,.76,0,Color3.fromRGB(69,103,93))
    for _,side in {-1,1} do
        part("Strap",Vector3.new(.16,.89,1.73),side*.69,.44,0,ochre,Enum.Material.Fabric)
        part("Clasp",Vector3.new(.24,.18,.09),side*.69,.5,.88,rim)
    end
    local lens=part("Reflector",Vector3.new(.65,.044,.22),0,.864,0,Color3.fromRGB(161,250,191),Enum.Material.Neon)
    local light=Instance.new("PointLight")
    light.Shadows=false
    light.Color=Color3.fromRGB(255,204,111)
    light.Range=9
    light.Brightness=2.4
    light.Parent=lens
    local function dim()
        light.Enabled=false
        lens.Material=Enum.Material.Metal
        lens.Color=rim
    end
    table.insert(links,player:GetAttributeChangedSignal("RDLastSite"):Connect(function()
        if player:GetAttribute("RDLastSite")==id then dim() end
    end))
    model.Parent=workspace
    shown[p]=model
    table.insert(links,p.Destroying:Once(function() model:Destroy();shown[p]=nil end))
end
for _,id in {"Outdoor-06","Outdoor-07"} do
    local p=map:FindFirstChild(id,true)
    if p and p:IsA("BasePart") then
        trim(p)
        table.insert(links,p:GetAttributeChangedSignal("LootSiteId"):Connect(function()trim(p)end))
    end
end
script.Destroying:Once(function()
    for _,link in links do link:Disconnect() end
    for _,m in shown do m:Destroy() end
end)
