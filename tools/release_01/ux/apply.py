"""Apply only to Client inside an offline v5 XML tree. No Studio or network."""
import csv, hashlib, json, re, sys, subprocess
from pathlib import Path
from xml.etree import ElementTree as ET
HERE=Path(__file__).resolve().parent
def read(name):return (HERE/name).read_text()
def sha(b):return hashlib.sha256(b).hexdigest()
def once(s,a,b):
    assert s.count(a)==1,(a[:100],s.count(a))
    return s.replace(a,b)
def guide():
    return 'local Guide=(function()\n'+read('Guide.luau').split('\n',1)[1]+'\nreturn newGuide()\nend)()\n'
def bootstrap(s):
    s=once(s,'local noticeIndex = 0',guide()+'local noticeIndex = 0')
    s=once(s,'local receipt = reply.result','Guide.event(commandName,payload,reply,os.clock())\n\tlocal receipt = reply.result')
    s=once(s,'if ownerChanged then\n\t\t\tprojection, meterSource','''if ownerChanged then
			Guide.reset()
			workSelection.focusedSite=nil
			projection, meterSource''')
    s=once(s,'if packet.kind ~= "DELTA" and (ownerChanged','''if not ownerChanged and previous and previous.fullSnapshot.runStatus=="ACTIVE" and current.fullSnapshot.runStatus=="ACTIVE"
			and not gap and not snapshotNeeded and current.fullSnapshot.hp<previous.fullSnapshot.hp then
			Guide.loss=previous.fullSnapshot.hp-current.fullSnapshot.hp
			Guide.incoming=os.clock()+.75
		end
		if packet.kind ~= "DELTA" and (ownerChanged''')
    s=once(s,'if gap and packet.kind == "DELTA" then','''if gap and packet.kind == "DELTA" then
		Guide.awaitId,workSelection.focusedSite,Guide.incoming,Guide.alertUntil=nil,nil,0,0''')
    s=once(s,'local workSelection = { service = false','local workSelection = { focusedSite = nil :: string?, service = false')
    s=once(s,'page, confirmReset = nextPage, false','''if nextPage=="Bag" and projection and activeSnapshot() then Guide.done.bag=true end
	if nextPage~="Loot" then workSelection.focusedSite=nil end
	Guide.awaitId=nil
	Guide.open=(Guide.open or 0)+1
	page, confirmReset = nextPage, false''')
    s=once(s,'local loot = data.loot\n\tlocal source =','''local loot = data.loot
	if workSelection.focusedSite and (not loot or (loot.siteId or loot.id)~=workSelection.focusedSite) then loot=nil end
	local source =''')
    s=once(s,'if part:GetAttribute("LootSiteId") or part:GetAttribute("NodeId") or part:GetAttribute("BarrierId")','if part:GetAttribute("CandidateKind")=="Outdoor" or part:GetAttribute("LootSiteId") or part:GetAttribute("NodeId") or part:GetAttribute("BarrierId")')
    s=once(s,'local function nearby(root: BasePart): Interaction?'+s.split('local function nearby(root: BasePart): Interaction?',1)[1].split('local function canAct()',1)[0],read('scan.luau')+'\n')
    s=once(s,'local function pickGround(position: Vector2)',read('hud.luau')+'\nlocal function pickGround(position: Vector2)')
    s=once(s,'local context = if contextual or preview then nextInteraction else nil','''if snapshotNeeded and not preview then message(tx("error.NOT_READY"));return end
	local liveRoot=rootPart()
	Guide.refreshHand()
	local context = if (contextual or preview) and liveRoot then nearby(liveRoot) else nil''')
    s=once(s,'if context and context.kind == "DROP" then\n\t\tsetPage("Loot")','''if context and context.kind == "DROP" then
		if not Guide.matches(projection,context.id) then message(tx("error.NOT_READY"));return end
		workSelection.focusedSite=context.id
		setPage("Loot")''')
    s=once(s,'''		requests.send("Loot.Open", { lootSiteId = context.id }, function(reply)
			if reply and reply.ok and page == nil then
				setPage("Loot")
			end
		end)''','''		Guide.open=(Guide.open or 0)+1
		local stamp=Guide.open
		Guide.awaitId=nil
		requests.send("Loot.Open", { lootSiteId = context.id }, function(reply)
			if not reply or not reply.ok or page or not activeSnapshot() or stamp~=Guide.open then return end
			Guide.awaitId,Guide.deadline=context.id,os.clock()+2
		end)''')
    s=once(s,'\t\thold.begin("ATTACK")','''		local reason=Guide.attackReason(projection)
		if not preview and reason and (contextual or reason=="error.EMPTY_QUICKSLOT" or reason=="ui.guide.use") then
			Guide.seek=os.clock()+7
			local hint=if reason=="error.EMPTY_QUICKSLOT" and not contextual and liveRoot and nearby(liveRoot) then "ui.tutorial.interact"
				elseif reason=="error.EMPTY_QUICKSLOT" then
				(if Guide.hasWeapon or Guide.hasTool then "ui.guide.slot" elseif Guide.usable then "ui.guide.use" else "ui.guide.find")
				else reason
			message(tx(hint))
			return
		end
		hold.begin("ATTACK")''')
    s=once(s,'nextInteraction = if root and canAct() then nearby(root) else nil','''Guide.refreshHand()
	nextInteraction = if root and canAct() then nearby(root) else nil
	if Guide.awaitId then
		if page or not root or not canAct() or not nextInteraction or nextInteraction.id~=Guide.awaitId then
			Guide.awaitId=nil
		elseif Guide.matches(projection,Guide.awaitId) then
			workSelection.focusedSite=Guide.awaitId
			setPage("Loot")
		elseif now>=Guide.deadline then
			Guide.awaitId=nil
			message(tx("error.NOT_READY"))
		end
	end
	Guide.refresh(root,nextInteraction,now)''')
    s=once(s,'local worldLabel=markTarget(if not build and not useItem then nextInteraction else nil,contextual)','''local caption=contextual
	if nextInteraction and not build and not useItem then
		local near=nextInteraction
		if near.kind=="LOOT" and Guide.blocked[near.id] and now<Guide.blocked[near.id] then
			caption=tx("error.COOLDOWN")
		elseif Guide.matches(projection,near.id) and projection and projection.loot then
			caption=tx(if #projection.loot.items>0 then "ui.common.take" else "ui.common.no.items.remain")
		elseif near.kind=="HARVEST" then
			caption=tx(if Guide.need(near.id) then "status.HARVEST" else "ui.guide.hold")
		end
		if not Input.TouchEnabled or Input.KeyboardEnabled then caption="[E] "..caption end
	end
	local worldLabel=markTarget(if not build and not useItem then nextInteraction else nil,caption)''')
    s=once(s,'caption.Position=UDim2.fromOffset(if left then -139 else 20,-19)','caption.Position=UDim2.fromOffset(if left then -148 else 20,-19)')
    s=once(s,'and y>63 and x<gui.AbsoluteSize.X-8 and y<gui.AbsoluteSize.Y-92','and y>104 and x<gui.AbsoluteSize.X-8 and y<gui.AbsoluteSize.Y-106\n\t\t\tand not (x>gui.AbsoluteSize.X-175 and y>gui.AbsoluteSize.Y-195)')
    s=once(s,'if key=="Harvest" then\n\t\t\t-- The complete resource name can need a third line at phone width.\n\t\t\ttext.Size=UDim2.new(1,-44,0,46)','''if key=="Harvest" then
			-- The route heading carries the verb. Retain the whole action on the control.
			control.AutomaticSize=Enum.AutomaticSize.None
			text.Text=contentName(kind)
			text.AutomaticSize,text.TextScaled=Enum.AutomaticSize.None,true
			text.Size=UDim2.new(1,-44,0,36)
			local constraint=Instance.new("UITextSizeConstraint")
			constraint.MinTextSize,constraint.MaxTextSize,constraint.Parent=12,14,text''')
    s=once(s,'local harvest = switchKeys("HarvestRoutes",4)','row(tx("status.HARVEST").."  →  "..tx("ui.common.storage"),nil,nil)\n\t\tlocal harvest = switchKeys("HarvestRoutes",4)')
    s=once(s,'if not ownerChanged and previous and previous.fullSnapshot.runStatus==','''if not ownerChanged and previous and current.fullSnapshot.selectedSlot~=previous.fullSnapshot.selectedSlot
			and not gap and not snapshotNeeded and projection and not page and current.fullSnapshot.runStatus=="ACTIVE" then
			local index=current.fullSnapshot.selectedSlot
			Guide.observe(projection,index)
			local item=Guide.hand
			if Guide.ref=="" then message(tx("error.EMPTY_QUICKSLOT"))
			elseif item then message(tx("ui.quickslot.caption",{slot=index,item=itemTitle(item)})) end
		end
		if not ownerChanged and previous and previous.fullSnapshot.runStatus==''')
    s=once(s,'local keyLegend=interact:FindFirstChild("Legend")','''if not worldLabel and nextInteraction and not build and not useItem then contextual=caption end
	local keyLegend=interact:FindFirstChild("Legend")''')
    s=once(s,'if not reply or not reply.ok or page or not activeSnapshot()', 'if not reply or not reply.ok or page or snapshotNeeded or not activeSnapshot()')
    return s
def translations():
    rows=list(csv.DictReader(read('guide.tsv').splitlines(),delimiter='|'))
    keys=[r['key'] for r in rows]
    assert len(set(keys))==len(keys)
    out={}
    for lang in rows[0]:
        if lang=='key':continue
        text={}
        for r in rows:
            v=r[lang]
            assert v and v.strip()==v and sorted(re.findall(r'{\w+}',v))==sorted(re.findall(r'{\w+}',r['en']))
            text['ui.guide.'+r['key']]=v
        out[lang]=text
    assert len(out)==12
    return out
def patch(source):
    out={'Bootstrap':bootstrap(source['Bootstrap'])}
    for lang,entries in translations().items():
        key='interface/localization/packs/'+lang
        assert 'ui.guide.' not in source[key]
        extra=''.join('\t["%s"] = %s,\n'%(k,json.dumps(v,ensure_ascii=False)) for k,v in entries.items())
        out[key]=once(source[key],'}\nreturn table.freeze(entries)',extra+'}\nreturn table.freeze(entries)')
    return out
def files():
    return {'Bootstrap':'Bootstrap.client.luau',**{'interface/localization/packs/'+k:'interface/localization/packs/'+k+'.luau' for k in translations()}}
def apply(root):
    def child(n,k):return next(i for i in n.findall('Item') if i.findtext("Properties/string[@name='Name']")==k)
    data={}
    for key in files():
        n=root
        for part in ('StarterPlayer/StarterPlayerScripts/Client/'+key).split('/'):n=child(n,part)
        data[key]=n.find("Properties/*[@name='Source']")
    source={k:v.text for k,v in data.items()}
    assert {k:sha(v.encode()) for k,v in source.items()}==json.loads(read('pins.json'))
    result=patch(source)
    for k,v in result.items():data[k].text=v
    return {k:sha(v.encode()) for k,v in result.items()}
if __name__=='__main__':
    tree=ET.parse(sys.argv[1])
    info=apply(tree.getroot())
    dest=Path(sys.argv[2])
    assert not dest.exists()
    tree.write(dest,encoding='utf-8')
    print(json.dumps(info,indent=2))
