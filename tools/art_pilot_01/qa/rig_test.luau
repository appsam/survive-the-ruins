local root=script.Parent
local native=require(root.NativeVisual)
local hero=require(root.HeroSurface04)
local http=game.HttpService
local ps=game.Players.LocalPlayer.PlayerScripts
local sourceRig=game.Players.LocalPlayer.Character
local packet=http:JSONDecode(ps.Client.art.ProductMeshes["BOT-01"].LOD0.Value)
local renderRoot=Instance.new("Folder");renderRoot.Name="ArtPilotIsolatedRigs";renderRoot.Parent=workspace
local report={};local robot,suit,avatar
local stepSuit;local drive;local robotEmission
local function surfaceKeys(part)
    local look=assert(part:FindFirstChildOfClass("SurfaceAppearance"))
    local channels={}
    for _,key in {"ColorMap","MetalnessMap","RoughnessMap","NormalMap","EmissiveMask"} do
        local v=look[key.."Content"];if v.SourceType~=Enum.ContentSourceType.None then channels[key]=v end
    end
    return channels
end
local function hasSafeParts(model)
    for _,part in model:GetDescendants() do if part:IsA("BasePart") and (part.CanCollide or part.CanTouch or part.CanQuery) then return false end end
    return true
end
local function setupRobot()
    local entry=hero.decode(hero.models["BOT-01"],"LOD0",packet.sourceSha256,packet.joints)
    local template=Instance.new("Model");template.Parent=root
    local part=entry.part;part.Name="BOT-01";part.Parent=template
    local keys=surfaceKeys(part);local count=0;for _ in keys do count+=1 end;assert(count==5);robotEmission=keys.EmissiveMask
    local want={meshes={["BOT-01"]=part.MeshContent},channels=keys}
    robot=assert(native.prepare(template,want,"BOT-01"));robot.Parent=renderRoot
    robot:PivotTo(CFrame.new(1.4,2003,0)*CFrame.Angles(0,-.55,0))
    local actual=robot:FindFirstChild("ArmR",true);assert(actual and actual:IsA("Bone"));assert(hasSafeParts(robot))
    report.robot={source=packet.sourceSha256,pbr=count,triangles=part:GetAttribute("Triangles"),bones=#packet.joints,actualMesh=true}
    want.channels.NormalMap=Content.none;assert(native.prepare(template,want,"BOT-01")==nil)
    assert(robot.Parent==renderRoot)
end
local function setupAvatar()
    local wear=require(root.WorkwearInput);local template,offsets,close=wear(sourceRig);template.Parent=root
    local sample=assert(template:FindFirstChildWhichIsA("MeshPart"));local maps=surfaceKeys(sample)
    local originalChannelCount=0;for _ in maps do originalChannelCount+=1 end
    local includeEmission=true
    if includeEmission then
    assert(robotEmission and robotEmission~=Content.none);maps.EmissiveMask=robotEmission
    local pilotLook=game.AssetService:CreateSurfaceAppearanceAsync(maps)
    for _,part in template:GetChildren() do part:FindFirstChildOfClass("SurfaceAppearance"):Destroy();pilotLook:Clone().Parent=part end
    pilotLook:Destroy()
    end
    local expected={meshes={},channels=nil};local tally=0
    for _,m in template:GetChildren() do expected.meshes[m.Name]=m.MeshContent;expected.channels=expected.channels or surfaceKeys(m);tally+=1 end
    assert(tally==15)
    suit=assert(native.prepare(template,expected,"R15"));suit.Parent=renderRoot
    avatar=Instance.new("Model");avatar.Name="SyntheticDriver";avatar.Parent=renderRoot
    local rootC=sourceRig.HumanoidRootPart.CFrame
    local origin=CFrame.new(-2,2004,0)*CFrame.Angles(0,-.55,0)
    for name in expected.meshes do
        local body=sourceRig[name];local part=Instance.new("Part");part.Size=body.Size;part.Name=name
        part.CFrame=origin*rootC:ToObjectSpace(body.CFrame);part.Transparency=1
        part.CanCollide=false;part.CanQuery=false;part.CanTouch=false;part.Massless=true;part.Anchored=true;part.Parent=avatar
    end
    local parents={UpperTorso={"LowerTorso","Waist"},Head={"UpperTorso","Neck"}}
    for _,side in {"Left","Right"} do
        parents[side.."UpperArm"]={"UpperTorso",side.."Shoulder"}
        parents[side.."LowerArm"]={side.."UpperArm",side.."Elbow"}
        parents[side.."Hand"]={side.."LowerArm",side.."Wrist"}
        parents[side.."UpperLeg"]={"LowerTorso",side.."Hip"}
        parents[side.."LowerLeg"]={side.."UpperLeg",side.."Knee"}
        parents[side.."Foot"]={side.."LowerLeg",side.."Ankle"}
    end
    local motorCount=0
    for child,info in parents do
        local part0=avatar[info[1]];local part1=avatar[child]
        local a=sourceRig[info[1]]:FindFirstChild(info[2].."RigAttachment")
        local b=sourceRig[child]:FindFirstChild(info[2].."RigAttachment")
        assert(a and b,info[2].." rig attachments")
        local m=Instance.new("Motor6D");m.Name=info[2];m.Part0=part0;m.Part1=part1;m.C0=a.CFrame;m.C1=b.CFrame
        part1.Anchored=false;m.Parent=part0;motorCount+=1
        if child=="RightUpperArm" then drive=m end
    end
    assert(motorCount==14)
    assert(drive and drive.Part0);stepSuit=assert(native.bindCharacter(suit,avatar,offsets));assert(stepSuit());assert(hasSafeParts(suit))
    local ch=0;for _ in expected.channels do ch+=1 end
    report.survivor={limbs=tally,pbr=ch,originalLocalChannels=originalChannelCount,sourceRig=sourceRig.Humanoid.RigType.Name,rightShoulder=drive.Name,syntheticMotors=motorCount}
    root.Destroying:Once(close)
end
local ok,err=pcall(setupRobot);report.robotReady=ok;if not ok then report.robotError=tostring(err)end
ok,err=pcall(setupAvatar);report.avatarReady=ok;if not ok then report.avatarError=tostring(err)end
local t=Instance.new("BindableFunction");t.Name="Pose"
local base=suit and suit:FindFirstChild("RightUpperArm",true);local rest=base and base.CFrame
local conn
if stepSuit then conn=game.RunService.PreRender:Connect(stepSuit) end
root.Destroying:Once(function()if conn then conn:Disconnect()end;renderRoot:Destroy()end)
t.OnInvoke=function(deg)
    if robot then assert(native.robotArm(robot,CFrame.Angles(math.rad(deg),0,0)))end
    if drive then drive.Transform=CFrame.Angles(math.rad(deg),0,0)end
    for i=1,5 do game.RunService.Heartbeat:Wait() end
    if stepSuit then assert(stepSuit()) end
    local arm=robot and robot:FindFirstChild("ArmR",true)
    return http:JSONEncode({setup=report,robot=arm and select(1,arm.Transform:ToOrientation()),shoulder=drive and select(1,drive.Transform:ToOrientation()),shellAngle=base and math.deg(select(2,rest:ToObjectSpace(base.CFrame):ToAxisAngle())),shellShift=base and (rest.Position-base.Position).Magnitude,serverCommands=0})
end
t.Parent=root
