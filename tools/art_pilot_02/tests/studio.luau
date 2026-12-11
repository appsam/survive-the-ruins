--!strict
-- Invoked with a detached folder of exact production ModuleScripts. No workspace or permanent asset writes.
return function(root:Folder)
    assert(game:GetService("RunService"):IsStudio() and game.GameId==0 and game.PlaceId==0)
    local api=require(root.Entry)
    assert(not api.enabled and api.reason=="DISABLED")
    local scope=require(root.Scope)
    local appearance=require(root.Appearance)
    local fit=require(root.Layout).fit
    local host=require(root.PresentationHost)
    local native=require(root.NativeVisual)
    local images=require(root.ImageFetch)
    local files=require(root.SourceHashes)
    local manifest:any={profile="REGISTERED_PILOT",enabled=true,scopeApproved=true,rightsVerified=true,
        privateVerified=true,costRobux=0,rows={},target={ownerId="101",ownerType="User",universeId="202",placeId="303"}}
    local idx=0
    for k,v in scope.expected do
        idx+=1
        manifest.rows[k]={assetId=tostring(idx),enabled=true,ownerId="101",ownerType="User",universeId="202",
            kind=v,moderation="Approved",privacy="Restricted",permissionVerified=true,fileSHA256=files[k]}
    end
    local actual={creatorId=game.CreatorId,creatorType=game.CreatorType.Name,gameId=game.GameId,placeId=game.PlaceId}
    local illegal,reason=scope.open(manifest,actual,files)
    assert(illegal==nil and reason=="TARGET_MISMATCH")
    local test=assert(scope.open(manifest,{creatorId=101,creatorType="User",gameId=202,placeId=303},files))
    local queue,display={},{}
    local expired=0
    local transport={after=images.after,fetch=function(_uri,done)
        table.insert(queue,done)
        return function() expired+=1 end
    end}
    local product=require(root.Runtime).new(test,root,transport,.05)
    local function select(id)
        return product.detail(id,function()return function()end end,function(uri)table.insert(display,uri)end)
    end
    local close1=select("BOT-01");task.wait(.13)
    local close2=select("FAC-01")
    queue[1](true);queue[2](true)
    assert(expired==1 and #display==1 and display[1]=="rbxassetid://"..test.rows["ui.detail.FAC-01"].assetId)
    close1();close2();product.close()
    local function node(class,name,parent)
        local el=Instance.new(class)
        el.Name=name;el.Parent=parent
        return el
    end
    local rig=node("Model","LocalTestR15",root)
    local shell=node("Model","DetachedVisual",root)
    local count=0
    for name,info in fit do
        local part=node("Part",name,rig)
        part.Size=Vector3.new(table.unpack(info.size))
        part.CFrame=CFrame.new(count,10,0)
        local mesh=node("MeshPart",name,shell)
        mesh.Anchored=true;mesh.CanCollide=false;mesh.CanTouch=false;mesh.CanQuery=false
        count+=1
    end
    local handle=node("Part","Handle",node("Tool","Equipped",rig))
    local hat=node("Part","Handle",node("Accessory","Accessory",rig))
    local main=node("Part","HumanoidRootPart",rig)
    local face=node("Decal","face",rig.Head)
    local torso=rig.UpperTorso
    torso.LocalTransparencyModifier=.25
    local step,undo=appearance.character(shell,rig,fit)
    assert(step and undo and step() and count==15 and face.LocalTransparencyModifier==1)
    local before=shell.UpperTorso.CFrame
    torso.CFrame=CFrame.new(1,2,3)*CFrame.Angles(0,.78,.1)*torso.CFrame
    assert(step() and shell.UpperTorso.CFrame~=before)
    assert(handle.LocalTransparencyModifier==0 and hat.LocalTransparencyModifier==0 and main.LocalTransparencyModifier==0)
    assert(handle.CanCollide and torso.CanCollide and main.CanCollide)
    undo();assert(torso.LocalTransparencyModifier==.25 and face.LocalTransparencyModifier==0)
    local robot=node("Model","Robot",root)
    local p=node("MeshPart","BOT-01",robot)
    local body=node("Bone","Body",p)
    for _,key in {"Head","Left","Right","ArmL","ArmR"} do node("Bone",key,body) end
    local start=body.ArmR.Transform
    assert(native.robotArm(robot,CFrame.Angles(0,0,-.9)) and body.ArmR.Transform~=start)
    assert(native.robotArm(robot,start) and body.ArmR.Transform==start)
    local missing,why=appearance.prepare(robot,native.fromUris(host.appearance(test.profile,test.rows,test.target,"BOT-01")),"BOT-01")
    assert(not missing and (why=="SURFACE_COUNT" or why=="EXTRA_OR_HIDDEN_TEXTURE"),tostring(why))
    return {identity=actual,scopeRejected=reason,entry=api.reason,linkedKeys=idx,lateDiscarded=true,expired=expired,
        R15DetachedParts=count,poseFollowed=true,bodyRestored=true,accessoryAndToolPreserved=true,
        robotBones=6,armChangedAndRestored=true,missingPBRDenied=why,noAssetRequests=true,
        fixture="Empty MeshParts and bones, no skinned geometry, no raster measurement, mock transport, actual Studio timer"}
end
