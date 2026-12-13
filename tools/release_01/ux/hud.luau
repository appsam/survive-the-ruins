do
	local band=label(gui,"FieldGuide","",UDim2.fromOffset(300,36),UDim2.new(.5,0,0,45))
	band.AnchorPoint=Vector2.new(.5,0)
	band.BackgroundTransparency,band.BackgroundColor3=.06,palette.ink
	band.TextWrapped,band.TextScaled,band.Visible=true,true,false
	band.Font=Enum.Font.GothamBold
	round(band,7)
	Instrument.edge(band,palette.muted,.42)
	local scale=Instance.new("UITextSizeConstraint")
	scale.MinTextSize,scale.MaxTextSize,scale.Parent=12,15,band
	local arrows={"↑","↗","→","↘","↓","↙","←","↖"}
	local function direction(v:Vector3):string
		local camera=Workspace.CurrentCamera
		if not camera or v.Magnitude<.01 then return "" end
		local p=camera.CFrame:VectorToObjectSpace(Vector3.new(v.X,0,v.Z))
		return arrows[1+math.round(math.atan2(p.X,p.Y)*4/math.pi)%8]
	end
	local function flash(text:string,danger:boolean?)
		if band.Text~=text then band.Text=text end
		band.TextColor3=if danger then Color3.fromRGB(255,181,149) else palette.paper
		band.Visible=true
	end
	local function threats(root:BasePart,now:number)
		if now<(Guide.checkAt or 0) then return end
		Guide.checkAt=now+.25
		Guide.foe=nil
		local camera=Workspace.CurrentCamera
		if not camera or not indexedEntities then return end
		local distance=15
		local nearest:BasePart?=nil
		for _,part in indexedEntities:GetChildren() do
			if not part:IsA("BasePart") then continue end
			if part.Name:match("^FAC%-") then
				if part.Name=="FAC-01" then Guide.done.build=true end
				if part.Name:match("^FAC%-1[456]$") then Guide.done.store=true end
				continue
			end
			if not (part.Name:match("^ENEMY%-") or part.Name:match("^BOSS%-")) then continue end
			local delta=part.Position-root.Position
			local health=part:GetAttribute("HP")
			if delta.Magnitude>=distance or type(health)~="number" or health<=0 then continue end
			local _,visible=camera:WorldToViewportPoint(part.Position)
			if visible and Guide.clear(root.Position,part.Position,part) then
				distance,Guide.foe,nearest=delta.Magnitude,delta,part
			end
		end
		local hp=if nearest then nearest:GetAttribute("HP") else nil
		if nearest and nearest==Guide.lastEnemy and type(hp)=="number" and Guide.enemyHP and hp<Guide.enemyHP then
			-- A real HP decrease, with no inference about attacker, reward or kill.
			Guide.enemyLoss=Guide.enemyHP-hp
			Guide.hitUntil=now+.55
		end
		if Guide.lastEnemy~=nearest then Guide.hitUntil=0 end
		Guide.lastEnemy,Guide.enemyHP=nearest,hp
	end
	function Guide.refreshHand()
		local current=ClientState.read()
		Guide.observe(projection,if current then current.fullSnapshot.selectedSlot else 0)
	end
	function Guide.refresh(root:BasePart?,context:Interaction?,now:number)
		local state=ClientState.read()
		if not root or not state or not projection or snapshotNeeded or not canAct() or placement or useItem then
			band.Visible=false
			return
		end
		local width=gui.AbsoluteSize.X
		local top=clock.Position.Y.Offset+clock.Size.Y.Offset+4
		local compact=width<640
		local w=math.min(392,math.max(156,width-360))
		if compact then w=math.max(150,width-212);top=math.max(top,89) end
		band.Position,band.Size=UDim2.new(.5,0,0,top),UDim2.fromOffset(w,if compact then 44 else 36)
		local full=state.fullSnapshot
		if not Guide.origin then Guide.origin=root.Position end
		if (root.Position-Guide.origin).Magnitude>=3 then Guide.done.move=true end
		threats(root,now)
		local mobile=Input.TouchEnabled and not Input.KeyboardEnabled
		local reason=Guide.attackReason(projection)
		local facing=direction(root.CFrame.LookVector)
		local goal=Guide.goal(now,mobile,world:GetAttribute("Day"),world:GetAttribute("ActiveSeconds"),full.hunger<=30,reason==nil)
		if now<Guide.incoming then
			flash("−"..formatNumber(Guide.loss).." HP",true)
		elseif Guide.foe then
			local cue=if now<Guide.hitUntil and Guide.lastEnemy then "−"..formatNumber(Guide.enemyLoss).." HP" elseif not reason then tx("ui.guide.face").." "..facing else tx(reason)
			flash(direction(Guide.foe).." "..tx("ui.guide.enemy").."  ·  "..cue,true)
		elseif now<Guide.alertUntil then
			flash(tx(Guide.alert),true)
		elseif context and context.kind=="HARVEST" and Guide.need(context.id) and Guide.destination and Guide.destination.id~=context.id and not Guide.done.find then
			local to=Guide.destination.at-root.Position
			flash(direction(to).." "..tx(Guide.destination.title).."  ·  "..tx("ui.guide.reach",{d=math.ceil(to.Magnitude),r=Guide.destination.limit}))
		elseif context and context.kind=="HARVEST" and not Guide.matches(projection,context.id) then
			local need=Guide.need(context.id)
			if need then flash(tx("ui.guide.need",{item=contentName(need)}))
			elseif Guide.hand and Guide.hand.durability==0 then flash(tx("error.DURABILITY_ZERO"),true)
			else flash(tx("ui.guide.hold")) end
		elseif context and context.kind=="LOOT" and Guide.blocked[context.id] and now<Guide.blocked[context.id] and Guide.destination then
			local to=Guide.destination.at-root.Position
			flash(direction(to).." "..tx(Guide.destination.title).."  ·  "..tx("ui.guide.reach",{d=math.ceil(to.Magnitude),r=Guide.destination.limit}))
		elseif goal=="move" or goal=="stick" then
			flash(tx("ui.guide."..goal))
		elseif goal=="find" and Guide.destination and (not context or context.kind=="REPAIR" or context.kind=="EXPLORE") then
			local to=Guide.destination.at-root.Position
			local hint=tx("ui.guide.reach",{d=math.ceil(to.Magnitude),r=Guide.destination.limit})
			flash(direction(to).." "..tx(Guide.destination.title).."  ·  "..hint)
		elseif goal and goal~="find" then
			if Guide.hint~=goal then Guide.hint,Guide.untilTime=goal,now+8 end
			if now>=Guide.untilTime then Guide.seen[goal]=true end
			if not Guide.seen[goal] then
				local key=if mobile then "" elseif goal=="bag" or goal=="slot" or goal=="use" then "[I] " elseif goal=="craft" or goal=="build" then "[F] " else ""
				flash(key..(if goal=="attack" then facing.." "..tx("ui.tutorial.attack") else tx("ui.guide."..goal)))
			else band.Visible=false end
		elseif not reason then
			flash(tx("ui.guide.face").." "..facing)
		else band.Visible=false end
	end
end
