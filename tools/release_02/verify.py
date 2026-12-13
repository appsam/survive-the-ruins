"""Exercise the exact source of the offline DEV build. Never touches a running client."""
from assemble import find,sha,BASE
from pathlib import Path
import json,sys,tempfile,subprocess,re
from xml.etree import ElementTree as ET

def run(base,place,out,repo):
    assert sha(base.read_bytes())==BASE
    doc=json.loads(place.with_suffix('.json').read_text())
    assert sha(place.read_bytes())==doc['output']
    full={k:s.text for k,s in find(ET.parse(place).getroot()).items()}
    original={k:s.text for k,s in find(ET.parse(base).getroot()).items()}
    assert {k:sha(v.encode()) for k,v in full.items()}==doc['scripts']
    metrics=dict(place=doc['output'],cli=True,studio=False,player=False,unchanged=len([k for k,v in original.items() if full[k]==v]),names=len(full))
    for k in ['EnemyService','CombatService','VerticalWorld','RobotService','RuntimeData','InventoryService','MotionPose','Motion','PublicView' if 'PublicView' in full else 'VerticalView','Atlas','DetailPortrait','MemoryDataStore']:
        assert original[k]==full[k], k
    assert len(full)==118
    def body(txt,start,end):
        a=txt.index(start);return txt[a:txt.index(end,a)]
    for k in ['Main','Bootstrap','Effects','Camera','Scene','Night']:
        for token in ['Heartbeat:Connect','RenderStepped:Connect','BindToRenderStep(','PreSimulation:Connect']:
            assert original[k].count(token)==full[k].count(token),(k,token)
    with tempfile.TemporaryDirectory() as tmp:
        tmp=Path(tmp)
        def test(name,code):
            path=tmp/name
            path.write_text(code)
            result=subprocess.run(['luau',path.name],capture_output=True,text=True,cwd=tmp)
            if result.returncode:raise ValueError(name+' '+result.stderr[:480])
            metrics[name]=result.stdout.strip()
        for k,v in full.items():
            (tmp/(k+'.luau')).write_text(v)
        compile_all=subprocess.run(['luau-compile','--null',*sorted(p.name for p in tmp.glob('*.luau'))],cwd=tmp,capture_output=True,text=True)
        if compile_all.returncode:raise ValueError(compile_all.stderr[:750])
        metrics['compile']=compile_all.stdout.strip()
        for name in ['motion_spec.luau','joint_replay.luau']:
            test(name,(repo/'tools/release_01'/name).read_text())
        # Same heartbeat clock, synthetic state, same authoritative updates, no client input.
        for key,src in [('before',original),('after',full)]:
            heartbeat=body(src['Main'],'RunService.Heartbeat:Connect','for _, player in Players:GetPlayers()')
            writeback=body(src['Main'],'\t\thumanoid.Health = state.hp' if key=='before' else '\t\tif humanoid.Health ~= state.hp','\n\tend\nend')
            test(key+'_heartbeat.luau','''
local nextSavePoll=math.huge
local heartbeat
local RunService={Heartbeat={Connect=function(_,fn) heartbeat=fn end}}
local polls,publishes,writes=0,0,0
local world={context=function()return {phase="ACTIVE"} end}
local state={hp=100}
local values={Health=100,WalkSpeed=16}
local humanoid=setmetatable({},{__index=values,__newindex=function(_,k,v) values[k]=v;writes+=1 end})
local binding={closing=false,saving=false,nextPositionSample=math.huge}
binding.controller={world=function() return world end,speed=function()return 16 end,
 watchdog=function() polls+=1;if polls==250 then state.hp=83 end end}
local function publishView(entry)
 publishes+=1
 '''+writeback+'''
end
'''+heartbeat+'''
for i=1,600 do
 if i==305 then values.WalkSpeed=999 end
 heartbeat()
 assert(values.Health==state.hp and values.WalkSpeed==16)
end
assert(polls==600)
assert(publishes=='''+('1200' if key=='before' else '600')+''' and writes=='''+('2400' if key=='before' else '2')+''')
print("watchdog",polls,"publish",publishes,"writes",writes)
''')
        test('ui_lifecycle.luau','''
local clicksSent,connected,total=0,0,0
local function play(...) clicksSent+=1 end
local btn={Name="Bag",IsA=function(_,name)return name=="GuiButton"end}
local handlers={}
btn.Activated={Connect=function(_,f)
    total+=1
    connected+=1
    handlers[f]=true
    return {Disconnect=function()if handlers[f] then connected-=1;handlers[f]=nil end end}
end}
'''+body(full['Effects'],'local clicks:{','for _, obj in hud:GetDescendants()')+'''
for i=1,1000 do
 watchUi(btn);watchUi(btn)
 assert(connected==1)
 for f in handlers do f() end
 unwatchUi(btn);unwatchUi(btn)
 assert(not next(clicks) and connected==0)
end
assert(clicksSent==1000 and total==1000)
print("cycles",total,"feedback",clicksSent,"remaining",connected)
''')
        test('avatar.luau','''
local n=0
local shellState={CFrame=0}
local shell=setmetatable({},{__index=shellState,__newindex=function(_,k,v)n+=1;shellState[k]=v end})
local body={CFrame=1}
local bindings={{body=body,shell=shell,offset=2}}
local function tick()
'''+body(full['NativeVisual'],'        for _,b in bindings do\n            local target=','\n        return true')+'''
end
for i=1,600 do
 if i==100 then shellState.CFrame=0 end
 if i==500 then body.CFrame=2 end
 tick(); assert(shellState.CFrame==body.CFrame*2)
end
assert(n==3)
print("static frames 600 with external reset and move, writes",n)
''')
    out.write_text(json.dumps(metrics,indent=2)+'\n')
    print(metrics)
if __name__=='__main__':run(*map(Path,sys.argv[1:]),Path.cwd())
