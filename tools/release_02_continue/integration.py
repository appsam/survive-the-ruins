"""Client-only visual alignment. No new asset, input, damage, speed or position authority."""
import csv
import hashlib
from pathlib import Path
from ui_fix import once

BASE = Path(__file__).resolve().parent


def pinned(name,digest):
    b=(BASE/name).read_bytes()
    if hashlib.sha256(b).hexdigest()!=digest:
        raise ValueError(name)
    return b.decode()


def align(world, runtime):
    rows=list(csv.DictReader(pinned('axes.csv','f3a9759f8fd993feb21c6459d9a9429960eb47a151f54b3accf1f4390ddc5d0f').splitlines()))
    checked={r['geometry']:r['asset'] for r in rows if r['verdict']=='yaw180' and r['yaw180']==r['samples']}
    if len(checked)!=230 or len(rows)!=246:
        raise ValueError('missing imported orientation checks')
    lookup='local flipped: {[string]: string} = {\n'+''.join(
        '    ["'+key+'"]="'+value+'",\n' for key,value in sorted(checked.items()))+'}\n'
    world=once(world,'local World = {}','local World = {}\n'+lookup)
    lo=world.index('        if r==plan.bridge and r.geometry==')
    hi=world.index('            local c=r.center',lo)
    world=world[:lo]+'''        -- Reconcile only the verified asset and geometry pair, once per clone.
        -- The placement center is already in world coordinates.
        if flipped[r.geometry] and flipped[r.geometry]==plan.assets[r.geometry] then
'''+world[hi:]
    patch=pinned('DistantFurniture.patch','da9a5ff48dccd242a5a50bc115df83682791ca5835a2c992847eb5b251d83418')
    def block(sign):
        return ''.join(line[1:] for line in patch.splitlines(True)[3:] if line[0] in (' ',sign))
    world=once(world,block('-'),block('+'))
    # Only these three visual sections are owned by the separate facade host.
    if not {'109743989374122','72794888716830','115566679584714'} <= set(checked.values()):
        raise ValueError('not all facade sections verified')
    runtime=once(runtime,'primary.CFrame=CFrame.new(table.unpack(entry.center))*primary.CFrame.Rotation',
        '''-- All three pinned facade meshes import with reversed horizontal axes.
                local c=entry.center
                primary.CFrame=CFrame.new(c[1],c[2],c[3], -1,0,0, 0,1,0, 0,0,-1)''')
    return world,runtime


def scene(source):
    # The actor marker is the sole authority. Never interpolate a shortcut
    # through a solid wall when the last two server samples straddle a corner.
    source=once(source,'    gait: MotionPose.State?,','    gait: MotionPose.State?,\n    bindYaw: CFrame?,')
    source=once(source,'            local old=active[source]\n            if old and old.key==key then',
        '''            local body = v.bones[1]
            if v.mesh and model:GetAttribute("RegisteredPilot") and body and body:IsA("Bone") then
                -- The authored forward is +Z. The imported Body has a half-turn,
                -- but local proxies don't. Correct only the measured bind rotation.
                local bind=body.CFrame
                if bind.RightVector.X < -.9999 and bind.UpVector.Y > .9999 and bind.LookVector.Z > .9999 then
                    v.bindYaw=CFrame.Angles(0,math.pi,0)
                end
            end
            local old=active[source]
            if old and old.key==key then''')
    source=once(source,'v.gait=MotionPose.new(key)','v.gait=MotionPose.new(key,tostring(source:GetAttribute("EntityId") or ""))')
    source=once(source,'frame = CFrame.lookAt(foot, foot - v.heading)','frame = CFrame.lookAt(foot, foot - v.heading) * (v.bindYaw or CFrame.identity)')
    source=once(source,'update = function(v: Visual, now: number)', '''local obstruction = RaycastParams.new()
obstruction.RespectCanCollide = true
obstruction.FilterType = Enum.RaycastFilterType.Include
local checkedDistrict: Instance? = nil
local function blockedSample(path:Motion.State, goal:Vector3):boolean
    if path.tx==goal.X and path.ty==goal.Y and path.tz==goal.Z then return false end
    local from=Vector3.new(path.x,path.y,path.z)
    local travel=goal-from
    if travel.Magnitude<.5 then return false end
    local district=Workspace:FindFirstChild("RuinsDistrict")
    if not district then return false end
    if district~=checkedDistrict then
        checkedDistrict=district
        obstruction.FilterDescendantsInstances={district,entities}
    end
    return Workspace:Raycast(from,travel,obstruction)~=nil
end

update = function(v: Visual, now: number)''')
    source=once(source,'contact or now-v.hit<.10 or now-v.effectAt<.12,','contact or now-v.hit<.10 or now-v.effectAt<.12 or blockedSample(path,pos),')
    return source


def apply(sources):
    out=dict(sources)
    out['WorldNative'],out['Runtime']=align(out['WorldNative'],out['Runtime'])
    out['Scene']=scene(out['Scene'])
    out['MotionPose']=pinned('MotionPose.luau','b568a3c5697f36c92476e13bd218a0b6d2484c65d558d5d0b19f196ca11faf49')
    return out
