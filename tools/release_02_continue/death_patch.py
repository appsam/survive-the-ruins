"""D-only offline overlay, applied after the D02 EditableImage patch."""
from pathlib import Path
import hashlib, difflib, json, sys

BASE = '5c244100e61c54f1b0120a4efaecbb0ccaade6b715013f551491b7dc3efbc6eb'

def sha(s):
    return hashlib.sha256(s.encode()).hexdigest()

def apply(sources):
    s=sources["Bootstrap"]
    if sha(s)!=BASE:
        raise ValueError('Expected D02 v6 Bootstrap after the image overlay')
    def edit(a,b):
        nonlocal s
        if s.count(a)!=1:
            raise ValueError('Anchor drift '+a[:80])
        s=s.replace(a,b)
    edit('local recovery = { identity = "", pending', 'local recovery = { identity = "", purchaseRevision = nil :: number?, pending')
    edit('day: string, survivalTime: string, rights:', 'incident: string, revision: number, language: string, width: number,\n\t\tday: string, survivalTime: string, rights:')
    start=s.index('		local pass=column(route,"ReviveTicket"')
    stop=s.index('		local reset=column(route,"RestartSlip"',start)
    ticket=s[start:stop]
    edit(ticket,'		ticket(route,m,size)\n')
    anchor='	local function draw(parent: ScrollingFrame, m: Model)\n		local field=FieldPrint.block(parent,"RecoveryRecord"'
    edit(anchor,'''	local function ticket(route: Frame, m: Model, size: UDim2)
'''+ticket+'''	end

	local shown: Model? = nil
	local function draw(parent: ScrollingFrame, m: Model)
		-- Keep the focused/pressed reset control when only the entitlement feed advances.
		local fieldBefore=parent:FindFirstChild("RecoveryRecord")
		local prior=shown
		if fieldBefore and prior and prior.incident==m.incident and prior.language==m.language
			and prior.width==m.width and prior.day==m.day and prior.survivalTime==m.survivalTime
			and prior.confirming==m.confirming and prior.pending==m.pending and prior.failed==m.failed then
			prior.reset,prior.cancel=m.reset,m.cancel
			if m.pending or m.confirming then return end
			if prior.revision==m.revision and prior.state==m.state and prior.rights==m.rights
				and prior.note==m.note and prior.reviveText==m.reviveText then return end
			local route=fieldBefore:FindFirstChild("RightsAndRecovery")
			local pass=if route then route:FindFirstChild("ReviveTicket") else nil
			if route and route:IsA("Frame") and pass and pass:IsA("Frame") then
				local size=pass.Size
				pass:Destroy()
				ticket(route,m,size)
				prior.revision,prior.state,prior.rights=m.revision,m.state,m.rights
				prior.note,prior.reviveText=m.note,m.reviveText
				return
			end
		end
		if fieldBefore then fieldBefore:Destroy() end
		shown=m
		local function activateReset() if shown==m then m.reset() end end
		local function cancel() if shown==m then m.cancel() end end
		local field=FieldPrint.block(parent,"RecoveryRecord"''')
    edit('FieldPrint.white,m.cancel)','FieldPrint.white,cancel)')
    edit('FieldPrint.white,m.reset)','FieldPrint.white,activateReset)')
    edit('FieldPrint.ink,m.reset)','FieldPrint.ink,activateReset)')
    edit('''	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()''','''	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") and not (page=="Death" and child.Name=="RecoveryRecord") then
			child:Destroy()''')
    edit('			row(tx("ui.death.saving.death.state")', '''			local stale=list:FindFirstChild("RecoveryRecord")
			if stale then stale:Destroy() end
			confirmReset=false
			row(tx("ui.death.saving.death.state")''')
    edit('		local identity = current.sessionNonce .. "/" .. current.runId .. "/" .. deathId .. "/" .. tostring(revision)', '''		-- A storage renewal advances death.revision without creating a new incident.
		local identity = current.sessionNonce .. "/" .. current.runId .. "/" .. deathId''')
    edit('''			confirmReset = false
		end
		local function sameDeath(): boolean''','''			recovery.purchaseRevision = nil
			confirmReset = false
		elseif recovery.purchaseRevision and recovery.purchaseRevision ~= revision then
			recovery.pending, recovery.purchaseRevision = false, nil
		end
		local confirming = confirmReset
		local function sameDeath(): boolean
			if page ~= "Death" or authorityUnavailable() then return false end''')
    edit('			local sent = requests.send(name, payload, function(reply)\n				if recovery.identity ~= identity then return end','''			recovery.purchaseRevision = if name=="Payment.RequestRevive" then revision else nil
			local sent = requests.send(name, payload, function(reply)
				if recovery.identity ~= identity or (name=="Payment.RequestRevive" and recovery.purchaseRevision~=revision) then return end''')
    edit('		RecoverySheet.draw(list,{','''		RecoverySheet.draw(list,{
			incident=identity, revision=revision, language=locale, width=list.AbsoluteSize.X,''')
    edit('''				if not sameDeath() then return end
				if confirmReset then send("Run.NewGame"''','''				if confirming~=confirmReset or recovery.pending or not sameDeath() then return end
				if confirming then send("Run.NewGame"''')
    edit('cancel=function() confirmReset=false renderPanel() end,','cancel=function() if confirming and not recovery.pending and sameDeath() then confirmReset=false renderPanel() end end,')
    edit('return table.freeze({draw=draw})\nend)()\nlocal recipeScroll', 'return table.freeze({draw=draw,clear=function() shown=nil end})\nend)()\nlocal recipeScroll')
    edit('local function renderPanel()\n', 'local function renderPanel()\n\tif page~="Death" then RecoverySheet.clear() end\n')
    edit('local stale=list:FindFirstChild("RecoveryRecord")', 'RecoverySheet.clear()\n\t\t\tlocal stale=list:FindFirstChild("RecoveryRecord")')
    edit('if recovery.pending or not sameDeath() or (name ~= "Run.NewGame" and rightsState() ~= "CONFIRMED")', 'if recovery.pending or not sameDeath() or (name ~= "Run.NewGame" and (confirmReset or rightsState() ~= "CONFIRMED"))')
    return {**sources,"Bootstrap":s}

if __name__=="__main__":
    old=Path(sys.argv[1]).read_bytes().decode()
    new=apply({"Bootstrap":old})['Bootstrap']
    root=Path(__file__).resolve().parent
    (root/'Bootstrap.luau').write_bytes(new.encode())
    (root/'changes.patch').write_text(''.join(difflib.unified_diff(old.splitlines(True),new.splitlines(True),'a/Bootstrap.luau','b/Bootstrap.luau')))
    (root/'manifest.json').write_text(json.dumps({'before':BASE,'after':sha(new)},indent=2)+'\n')
