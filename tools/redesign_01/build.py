"""Local vertical slice. Pass the frozen v7 XML and a new output path."""
import argparse, hashlib, json, re, subprocess, tempfile
import xml.etree.ElementTree as ET
from pathlib import Path
import level, accent, streets, terminal, junction

ROOT = Path(__file__).resolve().parent
V7 = '43fdfd111d02c8fa31fd9704b0c4938a007d3ec489768731371138b7571a6bee'
PINS = {'streets.py': '4e5bedc5e4238320e06552e2f3f87d20f0c1c5f7247fe6ddc452f39d9c1dbb4e', 'Traveler.client.luau': 'e24eb86290f07cf03ec1a802d89d6f7ddd5c6250c9825b6c954951f8726fb4d3', 'Finish.client.luau': 'e712568bacf47f1876862fdee6da80d6e8f7da25c789e8400a3fb116463db7ae',
        'accent.py':'0edd79d7649db49658659de90a3a01f76176514756472bc335a52a18be89a432','level.py':'d3661314fb988456a6c87fe6082fd5ed89403ee03d1eae9193ec3d4b2eb0039e',
        'MotionPose.luau':'75898940f534dc3ae07b2ad98b56e6b9fb46b6aaf378e3176503a4538efd373f',
        'Sense.client.luau':'504c345923911af1c52f816d69e4f131f3671c3f3dfcd67d7a3dc9fdc1200480'}


def sha(b):
    return hashlib.sha256(b).hexdigest()


def read(name):
    return (ROOT/name).read_text()


def sources(doc):
    out = {}
    for node in doc.iter("Item"):
        s = node.find("Properties/*[@name='Source']")
        if s is not None:
            k = node.findtext("Properties/string[@name='Name']")
            if k in out or not k:
                raise ValueError(k)
            out[k] = (node,s)
    return out


def change(s, old, new):
    if s.count(old)!=1:
        raise ValueError(old)
    return s.replace(old,new)


def bootstrap(s):
    s=change(s,'local choices: {RecipeInfo} = {}',"""if Guide.lookFor then
        for i,entry in visible do
            if entry.outputId==Guide.lookFor then
                recipeSheet=math.ceil(i/perSheet)
                selectedRecipe=entry.id
                break
            end
        end
        Guide.lookFor=nil
    end
    local choices: {RecipeInfo} = {}""")
    s=change(s,'local band=label(gui,"FieldGuide"',"""local readout=require("./FieldRead").bind(gui,artIn,function(id,bag)
        if not canAct() or placement or useItem then return end
        if bag then setPage("Bag");return end
        recipeCategory,workshopFilter=1,"Craft"
        Guide.lookFor=id
        setPage("Facilities")
    end)
    local band=label(gui,"FieldGuide" """.rstrip())
    s=change(s,'if name=="Loot.Open" then g.blocked','if name=="Loot.Open" then g.looted=p.lootSiteId;g.blocked')
    s=change(s,'g.done.find=true;g.seek=0','''g.done.find=true;g.seek=0
            player:SetAttribute("RDLastSite",g.looted)
            player:SetAttribute("RDPickup",(player:GetAttribute("RDPickup") or 0)+1)''')
    s=change(s,'Guide.destination={id=id,at=at','Guide.destination={loot=loot~=nil,id=id,at=at')
    s=change(s,'if not root or not state or not projection or snapshotNeeded or not canAct() or placement or useItem then',
             '''if not root or not state or not projection or snapshotNeeded or not canAct() or placement or useItem then
            readout.tick(nil,Guide,true,false)''')
    s=change(s,'local goal=Guide.goal(now,','readout.tick(root,Guide,false,reason==nil)\n\t\tlocal goal=Guide.goal(now,')
    a=s.index('\t\telseif Guide.foe then')
    b=s.index('\n\tend\nend\n\nlocal function pickGround',a)
    return s[:a]+'''        elseif Guide.foe then
            -- Health loss is observed independently of an attack request. Never award a hit on input.
            band.Visible=false
        elseif now<Guide.alertUntil then
            flash(tx(Guide.alert),true)
        elseif context and context.kind=="HARVEST" and not Guide.matches(projection,context.id) and Guide.need(context.id) then
            band.Visible=false
            readout.present(Guide.need(context.id),"[I]",top,mobile)
        else
            band.Visible=false
            local wood,scrap=0,0
            for _,item in Guide.items do
                if item.contentId=="MAT-01" then wood+=item.quantity end
                if item.contentId=="MAT-03" then scrap+=item.quantity end
            end
            if context then return end
            if goal=="night" or goal=="use" or goal=="repair" then
                if Guide.hint~=goal then Guide.hint,Guide.untilTime=goal,now+3 end
                if now<Guide.untilTime then flash(tx("ui.guide."..goal)) else Guide.seen[goal]=true end
                return
            end
            local icon,key=nil,nil
            if #Guide.items>=projection.bagCapacity then
                icon,key=if wood>=12 then "FAC-14" else "BAG-01",if wood>=12 then "[F]" else "[I]"
            elseif not Guide.done.build and wood>=16 and scrap>=6 then
                icon,key="FAC-01","[F]"
            elseif not Guide.done.store and wood>=12 then
                icon,key="FAC-14","[F]"
            elseif not Guide.hasWeapon and wood>=2 and #Guide.items<projection.bagCapacity then
                icon,key="MELEE-01","[F]"
            elseif Guide.hasWeapon and reason then
                for _,item in Guide.items do
                    local id=item.contentId or ""
                    if (id:match("^MELEE") or id=="TOOL-02") and (item.durability or 0)>0 then
                        icon,key=id,"[I]"
                        break
                    end
                end
            elseif wood>=8 and not Guide.done.build then
                icon,key="FAC-06","[F]"
            elseif Guide.done.build and not Guide.done.robot then
                icon,key="BOT-01","[F]"
            elseif #Guide.items>0 and not Guide.hasWeapon and wood<2 then
                icon,key="MELEE-01","[F]"
            end
            if icon then
                if Guide.rdIcon~=icon then Guide.rdIcon,Guide.rdAt=icon,now end
                if now-Guide.rdAt<6 then readout.present(icon,key,top,mobile) end
            else Guide.rdIcon=nil end
        end'''+s[b:]


def scene(s):
    s=change(s,'if visual.path or updateOther then','if visual.path or visual.kind=="hand" or updateOther then')
    s=change(s,'local path = v.path\n    local dt = 0','local path = v.path\n    local prepare=false\n    local dt = 0')
    s=change(s,'window.observed+=1','''-- Anticipate a visible closing movement. Only a server sequence starts ATTACK.
        local lead=({["ENEMY-WALKER"]=6.4,["ENEMY-RUNNER"]=7.4,["ENEMY-BRUTE"]=6.8})[v.key]
        if kind=="enemy" and lead and root and root:IsA("BasePart") and distance<=lead and hp and hp>0 then
            local towards=root.Position-pos
            local closing=Vector3.new(math.sin(path.goal),0,math.cos(path.goal)):Dot(towards)
            if closing>0 and now-path.received<.36 and path.seen and not contact then
                local district=Workspace:FindFirstChild("RuinsDistrict")
                if district and checkedDistrict~=district then
                    checkedDistrict=district
                    obstruction.FilterDescendantsInstances={district,entities}
                end
                prepare=distance>.01 and district~=nil and not Workspace:Raycast(pos,towards,obstruction)
            end
        end
        window.observed+=1''')
    return change(s,'elseif activity == "WORKING" and not combatBot then','elseif prepare then\n\t\tpose="PREPARE"\n\telseif activity == "WORKING" and not combatBot then')


def trace(c):
    # Observe the existing predicate, including failures excluded by broad phase. Do not change selection.
    c=change(c,'local hits, invalid = traceAttack(ports, read, player, stats)','''local hits, invalid = traceAttack(ports, read, player, stats)
    print("[RD01] trace",context.activeTimeMs,item.contentId,player.position[1],player.position[3],player.facing,
        stats.rangeStuds, if hits then #hits else -1,invalid or "OK")''')
    c=change(c,'if sweep then\n\t\t\tlocal x, y, z','''if sweep then
            print("[RD01] sweep",target.id,target.center[1],target.center[3])
            local x, y, z''')
    return c


def pursuit(s):
    source=read("StopAtContact.luau").split('return stopAtContact')[0]
    s=change(s,'local function moveAlong(',source+'\nlocal function moveAlong(')
    s=change(s,'local index = route.index\n\twhile index', '''local playerChase=route.target and route.target.role=="PLAYER"
        and (unit.definitionId=="ENEMY-WALKER" or unit.definitionId=="ENEMY-RUNNER" or unit.definitionId=="ENEMY-BRUTE")
    local index = route.index
    while index''')
    s=change(s,'if not inside(options, unit, nextPoint, invasion)', '''local clipped=false
        if playerChase and not waypoint.jump then
            local entry=stopAtContact(current,nextPoint,route.goal,2.4)
            if entry and options.map.lineClear(options.world,entry,route.goal,route.target.id) then
                nextPoint=entry
                clipped=true
            end
        end
        if not inside(options, unit, nextPoint, invasion)''')
    return change(s,'current = nextPoint\n\t\tbudget -=','current = nextPoint\n        if clipped then break end\n        budget -=')


def sun(s):
    # Keep the clock and true night. At entry only, avoid a full midnight grade on day one's 06:00 spawn.
    s=change(s,'local n=curve.night(t)','''local n=curve.night(t)
    local daybreak=math.clamp(1-t/70,0,1)
    if t<30 then n*=.19 end''')
    s=change(s,'grade.Saturation = -.045 - .065*n','grade.Saturation = .08 - .18*n')
    s=change(s,'grade.Saturation =','grade.Brightness = .02*daybreak\n    grade.Saturation =')
    return change(s,'Lighting.EnvironmentDiffuseScale=.45*(1-n)+.035*n','''Lighting.EnvironmentDiffuseScale=.45*(1-n)+.035*n
    if daybreak>0 then
        Lighting.OutdoorAmbient=Lighting.OutdoorAmbient:Lerp(Color3.fromRGB(176,171,158),daybreak)
        Lighting.Ambient=Lighting.Ambient:Lerp(Color3.fromRGB(115,122,124),daybreak)
    end''')


def look(s):
    s=change(s,'local distance=28','local distance=24')
    s=change(s,'local pinchStart=28','local pinchStart=24') if 'local pinchStart=28' in s else s
    s=change(s,'if obstructs(part,from,root+side*offset) then return building end',"""local ray=root+side*offset
                if obstructs(part,from,ray) or obstructs(part,from,ray-Vector3.yAxis*2.35) then return building end""")
    s=change(s,'if obstructs(p,camera.CFrame.Position,root.Position+side*offset) then',"""local ray=root.Position+side*offset
            if obstructs(p,camera.CFrame.Position,ray) or obstructs(p,camera.CFrame.Position,ray-Vector3.yAxis*2.35) then""")
    s=change(s,'local focus:Vector3?=nil','local focus:Vector3?=nil\nlocal lead=Vector3.zero')
    return change(s,'local target=root.Position+Vector3.yAxis','''-- Small look-ahead. Under a roof stay centred so that cutaway rays keep protecting the player.
    local v=if hum and not inside then hum.MoveDirection else Vector3.zero
    if subject~=root then lead=Vector3.zero end
    lead=lead:Lerp(v*1.65,1-math.exp(-6*dt))
    local target=root.Position+Vector3.yAxis+lead''')


def sense():
    s=change(read('Sense.client.luau'),'local function scan(character:Model,origin:Vector3,now:number)', 'local outline=require("./ReadThreat")\nlocal function scan(character:Model,origin:Vector3,now:number)')
    s=change(s,'local first=closest[1]', 'outline(closest)\n\tlocal first=closest[1]')
    s=change(s,'table.clear(closest)\n\ttable.clear(tracks)','table.clear(closest)\n\toutline(closest)\n\ttable.clear(tracks)')
    return change(s,'if first and now<first.closingUntil and first.range<14', 'if first and now<first.closingUntil and first.range<18')


def patch(doc):
    src=sources(doc)
    if len(src)!=118: raise ValueError('script count')
    old={k:n.text for k,(_,n) in src.items()}
    m=old['Main']
    m=m[:m.index('if not ownerReview and not ')]+'if not ownerReview then return end\n'+m[m.index('Players.CharacterAutoLoads=false'):]
    m=change(m,'local spawn = point(spawnLocation.Position', '''-- Separate local start. World anchors, recipes, enemy timing and inventory remain intact.
spawnLocation.Position=Vector3.new(-76,0,-32)
local spawn = point(spawnLocation.Position''')
    m=change(m,'local blocking = part.Anchored and part.CanCollide','''-- For the immutable transit decoration, subscribe lazily to geometry only if it becomes solid.
    if not part.CanCollide and (part:FindFirstAncestor("RD08") or part:FindFirstAncestor("RD_B01")
        or part:FindFirstAncestor("RD_B01_Streets") or part:FindFirstAncestor("RD_B01_Transit")
        or part:FindFirstAncestor("RD_B01_EastMerge")) then
        local link
        link=part:GetPropertyChangedSignal("CanCollide"):Connect(function()
            if part.CanCollide then
                link:Disconnect()
                geometryConnections[part]=nil
                watchGeometry(part)
            end
        end)
        geometryConnections[part]={link}
        return
    end
    local blocking = part.Anchored and part.CanCollide''')
    edits={'Night':sun(old['Night']),'EnemyService':pursuit(old['EnemyService']),'Camera':look(old['Camera']),'Main':m,'Scene':scene(old['Scene']),'Bootstrap':bootstrap(old['Bootstrap']),
           'MotionPose':read('MotionPose.luau'),'CombatService':trace(old['CombatService'])}
    for k,v in edits.items():src[k][1].text=v
    visual=level.apply(doc)
    visual['accent']=accent.apply(doc)
    visual['street']=streets.apply(doc)
    visual['terminal']=terminal.apply(doc)
    visual['junction']=junction.apply(doc)
    district=next(x for x in doc.iter("Item") if x.findtext("Properties/string[@name='Name']")=="RD_B01")
    obsolete=0
    for group in district.findall('Item'):
        for part in group.findall('Item'):
            if part.findtext("Properties/string[@name='Name']") in {"InlaidRut","BrokenReflector"}:
                group.remove(part)
                obsolete+=1
    visual['temporaryTrackRemoved']=obsolete
    if obsolete!=51:raise ValueError(obsolete)
    parent=next(p for p in doc.iter('Item') if src['Bootstrap'][0] in list(p))
    with tempfile.TemporaryDirectory() as t:
        dest=Path(t)
        (dest/'Data.luau').write_text(old['RuntimeData'])
        (dest/'ranges.luau').write_text("""for _,d in require("./Data").content.definitions do
    local c=d.stats.combat
    if c and c.rangeStuds and not c.ammoId then
        print(string.format('[%q]={%g,%s},',d.id,c.rangeStuds,tostring((c.maxTargets or 1)>1)))
    end
end""")
        limits=subprocess.check_output(['luau','ranges.luau'],cwd=t,text=True)
        if 'MELEE-01' not in limits:raise ValueError(limits)
    radius=re.search(r'enemyHitRadiusStuds = ([\d.]+)',old['VerticalWorld'])[1]
    rt=change(change(read('FieldRead.luau'),'__RANGE_ROWS__','{\n'+limits+'}'),'__RADIUS__',radius)
    for key,klass,s in [('TransitCover','LocalScript',read('Cover.client.luau')),('Traveler','LocalScript',read('Traveler.client.luau')),('Finish','LocalScript',read('Finish.client.luau')),('Departure','LocalScript',read('Departure.luau')),('ReadThreat','ModuleScript',read('ReadThreat.luau')),('Sense','LocalScript',sense()),('FieldRead','ModuleScript',rt)]:
        el=ET.SubElement(parent,'Item',{'class':klass,'referent':'RBX'+sha(key.encode())[:32].upper()})
        props=ET.SubElement(el,'Properties')
        ET.SubElement(props,'string',name='Name').text=key
        if klass=='LocalScript': ET.SubElement(props,'bool',name='Disabled').text='false'
        ET.SubElement(props,'ProtectedString',name='Source').text=s
    return {'before':{k:sha(old[k].encode()) for k in edits},'level':visual,'melee':limits.splitlines()}


def main(base,out):
    if sha(base.read_bytes())!=V7 or out.exists() or out.with_suffix('.json').exists():raise ValueError('use original v7 and a fresh destination')
    for f,h in PINS.items():
        if sha((ROOT/f).read_bytes())!=h:raise ValueError(f)
    doc=ET.parse(base).getroot()
    stats=patch(doc)
    scripts={k:n.text for k,(_,n) in sources(doc).items()}
    with tempfile.TemporaryDirectory() as t:
        for k,s in scripts.items():(Path(t)/(k+'.luau')).write_text(s)
        subprocess.run(['luau-compile','--null',*sorted(x.name for x in Path(t).glob('*.luau'))],cwd=t,check=True)
        out.parent.mkdir(parents=True,exist_ok=True)
        with out.open('xb') as f: ET.ElementTree(doc).write(f,encoding='utf-8')
    if scripts!={k:n.text for k,(_,n) in sources(ET.parse(out)).items()}:raise ValueError("script mismatch")
    stats.update(base=V7,sha256=sha(out.read_bytes()),scripts={k:sha(s.encode()) for k,s in sorted(scripts.items())})
    out.with_suffix('.json').write_text(json.dumps(stats,indent=2)+'\n')
    print(stats['sha256'],len(scripts),stats['level'])


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('base',type=Path)
    p.add_argument('out',type=Path)
    args=p.parse_args()
    main(args.base,args.out)
