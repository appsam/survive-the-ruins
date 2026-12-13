"""Classify A03's recorded misses. Isolated service examples are not past hit telemetry."""
import json, re, math, sys, subprocess, tempfile, hashlib
from pathlib import Path
from collections import Counter
def run(a03):
    log=(a03/'evidence/after-join.log').read_text()
    source=Path('src/server/services/CombatService.luau').read_text()
    driver=(a03/'automation/growth_after_join.luau').read_text()
    records=re.findall(r'\[PROGRESSION\] (\d+) strike (\S+) (\S+) (\S+) ([\d.]+)',log)
    errors=[dict(seconds=int(t),selectedTool=weapon,clientType=name,code=code,clientDistance=float(d)) for t,weapon,name,code,d in records if code!='OK']
    assert Counter(i['code'] for i in errors)=={'INVALID_TARGET':7,'TIMEOUT':1,'INVALID_STATE':1}
    assert 'not active()' in driver and 'os.clock()+2' in driver and 'task.wait(.08)' in driver
    assert '519 end true defense observation ended' in log and '519 resuming' in log
    assert 'if now < state.nextAttackAt then return nil, "COOLDOWN"' in source
    assert 'if heldAction(state, context, selected) or state.reload then return { code = "INVALID_STATE" }' in source
    assert 'enemyHitRadiusStuds = 1.7' in Path('src/server/bootstrap/VerticalWorld.luau').read_text()
    code=source[source.index('local function contact('):source.index('local function attack(')]
    assert 'math.sin(facing)' in code
    pre='''local Value={finite=function(n) return n==n and math.abs(n)<math.huge end}
local SHOTGUN_HALF_ANGLE=0
'''
    tests='''
local function test(label,x,y,z,angle,wall,removed,expected)
    local ports={obstruction=function()return wall end,enemy={candidates=function()
        return if removed then {} else {{id="probe",center={x,y,z},radiusStuds=1.7}}
    end}}
    local hits,e=traceAttack(ports,{}, {position={0,0,0},facing=math.rad(angle)}, {damage=18,rangeStuds=4,maxTargets=1})
    local status=if hits and #hits==1 then "OK" else e
    assert(expected==status,label)
    print(label,status)
end
test("wall",0,0,-3,0,0.8,false,"BLOCKED")
test("behind",0,0,3,0,nil,false,"INVALID_TARGET")
test("beyond",0,0,-5.71,0,nil,false,"INVALID_TARGET")
test("height",0,1.8,-2,0,nil,false,"INVALID_TARGET")
test("removed",0,0,-3,0,nil,true,"INVALID_TARGET")
'''
    for i in errors:
        if i['code']!='INVALID_TARGET':continue
        d=i['clientDistance']
        i['flatHalfAngleDeg']=round(math.degrees(math.asin(1.7/d)),2)
        i['serverDiagnosis']='No confirmed target on server ray or stale selection. Exact target ID, occlusion and orientation unavailable.'
        tests+=f'test("aligned-{d}",0,0,-{d},0,nil,false,"OK")\ntest("offset-{d}",0,0,-{d},50,nil,false,"INVALID_TARGET")\n'
    with tempfile.TemporaryDirectory() as tmp:
        f=Path(tmp)/'replay.luau';f.write_text(pre+code+tests)
        simulated=subprocess.check_output(['luau',str(f)],text=True).splitlines()
    assert len(simulated)==19
    data=Path('docs/spec/data')
    loot=json.loads((data/'loot.json').read_text())
    group=next(i for i in loot['groups'] if i['group']=='TOOL')
    weight=next(e['weight'] for e in group['entries'] if e['contentId']=='TOOL-07')
    groupTotal=sum(e['weight'] for e in group['entries'])
    assert groupTotal==107 and weight==12
    probabilities={r['buildingType']:round(r['weights'][loot["groupOrder"].index("TOOL")]*weight/groupTotal,5) for r in loot['buildingWeights']}
    return dict(sourceSHA256=hashlib.sha256(source.encode()).hexdigest(),driverSHA256=hashlib.sha256(driver.encode()).hexdigest(),
       period='A03 post-rejoin',errors=errors,scope='CLI Luau, original contact/contacts/traceAttack bodies, mocked enemy and obstruction providers, same height unless noted. Not a recording of server decisions.',
       examples=simulated,tool07PctPerUnconditionedWeightedDraw=probabilities,
       base=dict(resumedHP=120,emptyBaseFirstHit=456699,storageLost=476628,barricadeLost=514077,
         repairAt120HP=dict(wood=1,wrenchWear=1,durationMs=2000)),
       timeout='The harness reports TIMEOUT on either local cancellation or a 2 s deadline. Same-second driver rollover. No proof of a transport outage.',
       invalidState='Possible unended Action.Begin after rollover, 1500ms action lease. No acknowledgement or token recorded. Cannot attribute definitively.')
if __name__=='__main__':print(json.dumps(run(Path(sys.argv[1])),indent=2))
