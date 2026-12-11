local mesh,proxy="GLB_MESHPART","NATIVE_PROXY"
local function last() return host:GetAttribute("LastMeshError") end
local function expect(id,lod,path)
    local model=assert(acquire.OnInvoke(id,1,lod))
    assert(model:GetAttribute("RenderPath")==path, id.."/"..tostring(lod))
    if path==mesh then
        local p=assert(model:FindFirstChild("Geometry"))
        if heroModule.Models:FindFirstChild(id) then
            assert(p:GetAttribute("MaterialPath")=="C04_PBR")
            assert(p:GetAttribute("Triangles")>0 and p:GetAttribute("PBRChannels")==5)
        end
    end
    return model
end
local function release(model) model:Destroy();flush() end
local function observe(stage,id,model)
    print("OBS",testCase,stage,id,model and model:GetAttribute("RenderPath") or "-",
        tostring(last() or "<unset>"),tally.meshAttempts,tally.images,tally.meshDrops,tally.parts,tally.partDrops)
end
assert(last()==nil)
if testCase=="same-key" then
    -- No idle template is available to evict on the first budget failure.
    mode.mesh="nil"
    local v=expect("MELEE-02",nil,proxy);observe("first-failure","MELEE-02",v);release(v)
    assert(last()=="editable mesh budget" and tally.meshAttempts==1)
    mode.mesh=nil
    clock+=.74;release(expect("MELEE-02",nil,proxy));assert(tally.meshAttempts==1)
    clock+=.02
    v=expect("MELEE-02",nil,mesh);observe("same-key-recovered","MELEE-02",v)
    assert(last()=="editable mesh budget" and tally.meshAttempts==2 and tally.meshes==1)
    local n=tally.parts;release(expect("MELEE-02",nil,mesh));assert(tally.parts==n)
    release(v)
elseif testCase=="different-key" then
    mode.mesh="denied"
    local v=expect("MELEE-02",nil,proxy);release(v)
    local a=assert(last());assert(a:find("Permission denied",1,true))
    mode.mesh=nil
    v=expect("MAT-02",nil,mesh);observe("other-key-succeeds","MAT-02",v)
    assert(last()==a);release(v)
    mode.bake=true
    v=expect("FAC-01","LOD0",proxy);observe("different-failure","FAC-01/LOD0",v);release(v)
    local b=assert(last());assert(b~=a and b:find("BAKE_DENIED",1,true));mode.bake=false
    clock+=30.01
    v=expect("MELEE-02",nil,mesh);observe("A-recovers-while-B-last","MELEE-02",v)
    assert(last()==b);release(v)
    v=expect("FAC-01","LOD0",mesh);observe("B-recovered-too","FAC-01/LOD0",v)
    assert(last()==b);release(v)
elseif testCase=="hero-image-and-lod" then
    mode.failImageAt=2
    local v=expect("BOT-01","LOD0",proxy);observe("partial-map-cleanup","BOT-01/LOD0",v);release(v)
    local diagnostic=assert(last());assert(diagnostic:find("editable image budget",1,true))
    assert(tally.images==1 and tally.imageDrops==1 and tally.meshAttempts==0)
    mode.failImageAt=nil
    -- A base/decode failure at one LOD does not block another LOD of that same ID.
    v=expect("BOT-01","LOD1",mesh);assert(v:GetAttribute("BindCount")==6)
    assert(v:GetAttribute("ProductMeshLOD")=="LOD1" and last()==diagnostic)
    assert(tally.skinBakes==1 and tally.meshes==tally.meshDrops and tally.styled==1)
    observe("sibling-lod-succeeds","BOT-01/LOD1",v);release(v)
    clock+=.8;release(expect("BOT-01","LOD0",proxy));assert(tally.skinBakes==1)
    clock+=29
    release(expect("BOT-01","LOD0",proxy));assert(tally.skinBakes==1)
    clock+=.21;v=expect("BOT-01","LOD0",mesh)
    assert(tally.skinBakes==2 and tally.imageAttempts==7 and tally.meshDrops==2)
    assert(v:GetAttribute("ProductMeshLOD")=="LOD0" and last()==diagnostic)
    observe("after-nonmesh-30s","BOT-01/LOD0",v);release(v)
    v=expect("FAC-01","LOD0",mesh);assert(v:GetAttribute("BindCount")==0)
    assert(tally.staticBakes==1 and tally.styled==1 and tally.meshDrops==3);release(v)
elseif testCase=="eviction" then
    -- With baked entries the transient EditableMesh is already destroyed.
    local a=expect("MELEE-02",nil,mesh);local idle=lastPart;release(a)
    clock+=1
    local b=expect("MAT-02",nil,mesh);local pinned=lastPart
    mode.mesh="once"
    local c=expect("FAC-01","LOD0",mesh)
    assert(idle.dead and not pinned.dead and tally.partDrops==1 and tally.meshAttempts==4)
    assert(tally.meshDrops==tally.meshes and last()==nil)
    observe("evicted-idle-not-pinned","FAC-01/LOD0",c)
    release(expect("MELEE-02",nil,mesh));assert(tally.meshAttempts==5)
    release(c);release(b)
elseif testCase=="input-invalidation" then
    assert(acquire.OnInvoke("UNKNOWN",1,"LOD0")==nil and last()==nil and tally.meshAttempts==0)
    local group=heroModule.Models:WaitForChild("FAC-01")
    local hash=group:WaitForChild("LOD0SHA");local original=hash.Value;hash.Value="bad-test-sha"
    local v=expect("FAC-01","LOD0",proxy);release(v)
    local diagnostic=assert(last());assert(diagnostic:find("C04 source SHA mismatch",1,true) and tally.meshAttempts==0)
    hash.Value=original;clock+=29.99;release(expect("FAC-01","LOD0",proxy))
    assert(tally.meshAttempts==0)
    clock+=.02;v=expect("FAC-01","LOD0",mesh);observe("corrected-metadata-after-cooldown","FAC-01/LOD0",v)
    assert(last()==diagnostic and tally.meshAttempts==1)
    -- Frozen content normally does not mutate. A hit does not revalidate changed source.
    hash.Value="bad-again";release(expect("FAC-01","LOD0",mesh));assert(tally.meshAttempts==1)
    release(v)
    mode.mesh="once";release(expect("MELEE-02",nil,mesh))
    assert(tally.partDrops==1)
    v=expect("FAC-01","LOD0",proxy);observe("after-eviction-revalidates","FAC-01/LOD0",v)
    assert(last():find("C04 source SHA mismatch",1,true));release(v)
elseif testCase=="part-failure" then
    mode.failPart=true
    local v=expect("BOT-01","LOD1",proxy);release(v)
    local diagnostic=assert(last());assert(diagnostic:find("PART_ALLOCATION_DENIED",1,true))
    assert(tally.skinBakes==1 and tally.meshDrops==1 and tally.parts==0)
    mode.failPart=false;clock+=30.01;v=expect("BOT-01","LOD1",mesh)
    assert(tally.parts==1 and tally.skinBakes==2 and tally.meshDrops==2 and last()==diagnostic)
    observe("part-allocation-recovered","BOT-01/LOD1",v);release(v)
else error(testCase) end
host:Destroy();flush()
assert(tally.partDrops==tally.parts and tally.meshDrops==tally.meshes and tally.imageDrops==tally.images,"owned resources at teardown")
print("PASS",testCase,tally.staticBakes,tally.skinBakes,tally.parts,tally.partDrops,tally.meshes,tally.meshDrops,tally.images,tally.imageDrops)
