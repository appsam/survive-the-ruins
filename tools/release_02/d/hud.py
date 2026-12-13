"""Pure edits to the pinned client script, before assembly."""
from hashlib import sha256

INPUT='6572a5e06b34645db7e7cea034bbcac4ffbdf650c59c00166a5bcd01b2614244'

def patch(source):
    if sha256(source.encode()).hexdigest()!=INPUT:
        raise ValueError('unexpected Bootstrap')
    def change(old,new):
        nonlocal source
        if source.count(old)!=1:raise ValueError(old[:64])
        source=source.replace(old,new)
    change('g.hitUntil,g.open=0,0','''g.hitUntil,g.open=0,0
		g.observed,g.observedSlot,g.observedRevision,g.sweep=nil,nil,nil,nil
		g.hand,g.items,g.ref=nil,{},nil''')
    change('function g.observe(data:any,slot:number)','''function g.sweepExpired(now:number)
		if not g.sweep or now<g.sweep then return end
		g.sweep=nil
		for id,deadline in g.blocked do
			if deadline<=now then g.blocked[id]=nil
			elseif not g.sweep or deadline<g.sweep then g.sweep=deadline end
		end
	end
	function g.observe(data:any,slot:number)
		-- An accepted GameplayView is replaced on publication. A slot can change via FULL alone.
		if g.observed==data and g.observedSlot==slot and (not data or
			(data.viewRevision~=nil and data.viewRevision==g.observedRevision and g.ref==data.quickslots[slot])) then return end
		g.observed,g.observedSlot,g.observedRevision=data,slot,if data then data.viewRevision else nil''')
    change('g.blocked[p.lootSiteId]=now+12','g.blocked[p.lootSiteId]=now+12\n\t\t\tif not g.sweep then g.sweep=now+12 end')
    change('nextScan = now + 0.1','nextScan = now + 0.1\n\tGuide.sweepExpired(now)')
    begin=source.index('\t\tlocal width=gui.AbsoluteSize.X',source.index('function Guide.refresh(root:'))
    end=source.index('\t\tlocal full=state.fullSnapshot',begin)
    old=source[begin:end]
    body=old[old.index('\t\tlocal compact='):]
    change(old,old[:old.index('\t\tlocal compact=')]+'''		if Guide.layoutWidth~=width or Guide.layoutTop~=top then
			Guide.layoutWidth,Guide.layoutTop=width,top
'''+''.join('\t'+line for line in body.splitlines(True))+'\t\tend\n')
    change('local function watchJump(candidate: Instance)','''local jumpLinks:{RBXScriptConnection}={}
	local watched:Instance?=nil
	local function unwatch()
		for _,link in jumpLinks do link:Disconnect() end
		table.clear(jumpLinks)
		watched=nil
	end
	local function watchJump(candidate: Instance)''')
    change('''		for _,property in {"AbsolutePosition","AbsoluteSize","Visible"} do
			candidate:GetPropertyChangedSignal(property):Connect(arrangeHud)
		end''','''		if candidate==watched then return end
		unwatch()
		watched=candidate
		for _,property in {"AbsolutePosition","AbsoluteSize","Visible"} do
			table.insert(jumpLinks,candidate:GetPropertyChangedSignal(property):Connect(arrangeHud))
		end
		table.insert(jumpLinks,candidate.Destroying:Once(function()
			if watched==candidate then unwatch() end
		end))''')
    change('playerGui.DescendantAdded:Connect(watchJump)','''local jumpAdded=playerGui.DescendantAdded:Connect(watchJump)
	script.Destroying:Once(function() jumpAdded:Disconnect();unwatch() end)''')
    change('original:GetPropertyChangedSignal("ImageContent"):Connect(function() skin.ImageContent = original.ImageContent end)','''local skinLink=original:GetPropertyChangedSignal("ImageContent"):Connect(function() skin.ImageContent = original.ImageContent end)
            skin.Destroying:Once(function() skinLink:Disconnect() end)''')
    return source
