"""Local review UI. Patch the hash-locked RD01 tree, not the live place."""
import subprocess,tempfile
import korean
from pathlib import Path
HERE=Path(__file__).resolve().parent
MODULES=['FieldActions','FloorItems','FieldStyle','FieldNotes','PocketPages','SurvivalKit']

def export_facts(source):
    with tempfile.TemporaryDirectory() as tmp:
        d=Path(tmp)
        (d/'RuntimeData.luau').write_text(source)
        (d/'CatalogSlice.luau').write_bytes((HERE/'CatalogSlice.luau').read_bytes())
        return subprocess.check_output(['luau','CatalogSlice.luau'],cwd=d,text=True)

def span(s,a,b,c):
    assert s.count(a)==1,(a,s.count(a))
    i=s.index(a)
    j=s.index(b,i+len(a))
    return s[:i]+c+s[j:]

KIT='''Guide.kit=require("./SurvivalKit").new({
    owner=script, gui=gui, interact=interact, action=action, vitals=status, guide=Guide, notice=notice,
    menu={openBag,openFacilities,openMenu}, tx=tx, art=artIn, name=contentName, send=requests.send,
    page=function()return page end, live=function()return not snapshotNeeded and activeSnapshot()end,
    view=function()return projection end, time=os.clock,
    slot=function()local v=ClientState.read() return if v then v.fullSnapshot.selectedSlot else 1 end,
    stats=function()local v=ClientState.read() return if v then v.fullSnapshot else nil end,
    word=function(ko:string,en:string) return if locale=="ko" then ko else en end,
    tip=message, stop=stopHold, close=function()setPage(nil)end,
    takeFocus=function()local id=Guide.lookFor Guide.lookFor=nil return id end,
    picked=function(id:string)Guide.looted=id end,
    workshop=function(id:string?)
        Guide.lookFor=id
        recipeCategory,workshopFilter=1,"Craft"
        setPage("Facilities")
    end,
    power=function()workshopFilter="Power" setPage("Facilities")end,
    access=function(which:string)
        if which=="Storage" then setPage("Bag")
        elseif which=="Station" then Guide.lookFor=nil workshopFilter="Craft" setPage("Facilities")
        else workshopFilter=which setPage("Facilities") end
    end,
    deploy=function(id:string)
        local root=rootPart()
        if root then
            local v=root.Position+root.CFrame.LookVector*6
            requests.send("Robot.Place",{robotItemId=id,position={v.X,v.Y,v.Z}})
        end
    end,
    preview=function(b:Projection.Build)
        clearPreview()
        placement,rotation=b,0
        setPage(nil)
    end,
})
'''

KEYS='''Guide.kit.wire(press)
-- The same key closes the sheet. E only interacts, primary attack is always separate.
do
    local cas=game:GetService("ContextActionService")
    local system=game:GetService("GuiService")
    local captured:{[InputObject]:boolean}={}
    local function handle(key:Enum.KeyCode,ev:InputObject)
        if page=="Death" then return end
        if key==Enum.KeyCode.I or key==Enum.KeyCode.Tab then
            setPage(if page=="Bag" then nil else "Bag")
        elseif key==Enum.KeyCode.F then
            if page=="Facilities" or page=="Recipes" then setPage(nil)
            else workshopFilter="Craft" setPage("Facilities") end
        elseif key==Enum.KeyCode.M then
            setPage(if page=="Menu" then nil else "Menu")
        elseif key==Enum.KeyCode.E then
            if page then setPage(nil) return end
            press(ev,true)
        elseif key==Enum.KeyCode.H and not page then
            Guide.kit.toggle()
        end
    end
    local function bind(_:string,phase:Enum.UserInputState,ev:InputObject):Enum.ContextActionResult
        if phase==Enum.UserInputState.End or phase==Enum.UserInputState.Cancel then
            if heldInput==ev then stopHold() end
            local used=captured[ev]
            captured[ev]=nil
            return if used then Enum.ContextActionResult.Sink else Enum.ContextActionResult.Pass
        end
        if Input:GetFocusedTextBox() or system.MenuIsOpen or page=="Death" then return Enum.ContextActionResult.Pass end
        if phase==Enum.UserInputState.Begin and not captured[ev] then
            captured[ev]=true
            handle(ev.KeyCode,ev)
        end
        return Enum.ContextActionResult.Sink
    end
    cas:BindActionAtPriority("RD02_FieldKeys",bind,false,Enum.ContextActionPriority.High.Value+5,
        Enum.KeyCode.E,Enum.KeyCode.I,Enum.KeyCode.Tab,Enum.KeyCode.F,Enum.KeyCode.M,Enum.KeyCode.H)
    Input.WindowFocusReleased:Connect(function()table.clear(captured)end)
    script.Destroying:Once(function()cas:UnbindAction("RD02_FieldKeys")end)
end
'''

def apply(src,sub):
    src['FieldFacts']=export_facts(src['RuntimeData'])
    for k in MODULES:src[k]=(HERE/(k+'.luau')).read_text()
    src["ko"]=korean.apply(src["ko"])
    src["ViewChanges"]=sub(src["ViewChanges"],'if fieldsChanged(prior,nextView,{"ground"}) then return true end','if fieldsChanged(prior,nextView,{"ground","storage"}) then return true end')
    s=src['Bootstrap']
    s=sub(s,'defaultPreference("Language", "auto")','defaultPreference("Language", "ko")')
    s=sub(s,'local function message(text: string)\n\tnoticeIndex += 1','''local function message(text: string)
    if text==tx("error.OK") or text=="" then return end
    if notice.Text==text then return end
    noticeIndex += 1''')
    s=sub(s,'task.delay(3, function()\n\t\tif index == noticeIndex then','task.delay(1.55, function()\n\t\tif index == noticeIndex then')
    s=sub(s,'notice.Size=UDim2.new(0,math.min(420,math.max(170,width-200)),0,34)\n\tnotice.Position=UDim2.new(.5,0,1,-m.bottom-slot-53)','''notice.Size=UDim2.fromOffset(math.clamp(width*.28,168,240),28)
    notice.AnchorPoint=Vector2.new(0,1)
    notice.Position=UDim2.new(0,margin,1,-m.bottom-slot-8)
    notice.TextScaled=true''')
    s=sub(s,'notice.ZIndex = 6','''notice.ZIndex = 6
    do
        local clip=Instance.new("UITextSizeConstraint")
        clip.MinTextSize,clip.MaxTextSize,clip.Parent=10,14,notice
        round(notice,7)
    end''')
    s=sub(s,'if choices and (not g.hand or not table.find(choices,g.hand.contentId)) then','if choices and (not g.hand or g.hand.durability==0 or not table.find(choices,g.hand.contentId)) then')
    s=sub(s,'openMenu.Activated:Connect(function()',KIT+'openMenu.Activated:Connect(function()')
    s=sub(s,'bagPage(data, renderPanel)\n\t\tFieldSheets.arrange(list)','''if not preview then Guide.kit.bag(list,data,renderPanel)
        else bagPage(data,renderPanel) FieldSheets.arrange(list) end''')
    s=sub(s,'local categoryByPrefix: {[string]: number} = { MELEE=2','''if not preview then
        Guide.kit.recipes(list,data,redraw,inset,entries,actions,placements,instant)
        return
    end
    local categoryByPrefix: {[string]: number} = { MELEE=2''')
    s=sub(s,'title.Text = if preview then tx("ui.common.target.sim", {target=sheetName}) else sheetName','''title.Text = if preview then tx("ui.common.target.sim", {target=sheetName}) else sheetName
    if not preview and page~="Death" then
        local suffix=if page=="Bag" then "I" elseif page=="Facilities" or page=="Recipes" then "F" elseif page=="Menu" then "M" else "E"
        close.Text=tx("ui.common.close")..(if Input.KeyboardEnabled then " ["..suffix.."]" else "")
    end''')
    s=sub(s,'function Guide.clear(origin:Vector3,at:Vector3,target:Instance):boolean','function Guide.clear(origin:Vector3,at:Vector3,target:Instance?):boolean')
    s=sub(s,'local ignore:{Instance}={target}','local ignore:{Instance}=if target then {target} else {}')
    s=sub(s,'local source=if data then data.loot else nil\n\treturn source~=nil and (source.siteId or source.id)==id','''if not data then return false end
    for _,source in data.ground or {} do
        if (source.siteId or source.id)==id and #source.items>0 then return true end
    end
    return false''')
    s=sub(s,'local matched=Guide.matches(projection,id)','''if projection and projection.spent and projection.spent[id] then return end
        local matched=Guide.matches(projection,id)''')
    s=sub(s,'if not available then cost+=30 elseif wrongTool then cost+=12 end','''if not available or (loot and not matched) then return end
            if wrongTool then cost+=12 end''')
    s=sub(s,'if (if node and not collect then range>limit else range>=limit) or not Guide.clear(origin,at,part) then return end','if range>limit or not Guide.clear(origin,at,part) then return end')
    s=sub(s,'local include: {Instance} = {map}\n\tlocal entities = world:FindFirstChild("Entities")','''local include: {Instance} = {map}
    local solid=Workspace:FindFirstChild("RD02B_Solids")
    if solid then table.insert(include,solid) end
    local entities = world:FindFirstChild("Entities")''')
    s=span(s,'local goal=Guide.goal(now,','local function pickGround(','''band.Visible=false
    end
end

''')
    s=sub(s,'Guide.incoming=os.clock()+.75','Guide.incoming=0\n            Guide.kit.damage(Guide.loss)')
    s=sub(s,'if ownerChanged then\n\t\t\tGuide.reset()','if ownerChanged then\n            Guide.kit.reset()\n\t\t\tGuide.reset()')
    s=span(s,'if context and context.kind == "DROP" then','\n\tif context then\n\t\thold.begin(','''if not preview and contextual and Guide.kit.contextual(context) then
        heldInput=nil
        return
    end
    if Guide.kit.act.using or Guide.kit.act.equipping then heldInput=nil return end''')
    s=sub(s,'if heldInput or not canAct() then','if heldInput or not canAct() or (not contextual and Guide.kit.act.using) then')
    s=sub(s,'if not preview and reason and (contextual or reason=="error.EMPTY_QUICKSLOT" or reason=="ui.guide.use") then',
    '''if not preview and reason and not contextual then
            heldInput=nil
            if Guide.hand and Guide.hand.usable then message(if locale=="ko" then "무기 없음  [I] 가방" else "No weapon  [I] Bag") return end
            if reason=="error.EMPTY_QUICKSLOT" or reason=="ui.guide.slot" or reason=="error.WRONG_EQUIPMENT" then
                if Guide.hasWeapon then
                    message(if locale=="ko" then "[I] 무기 장착" else "[I] Equip a weapon")
                else
                    message(if locale=="ko" then "[F] 막대기 만들기" else "[F] Craft a stick")
                end
            else message(tx(reason)) end
            return
        end
        if not preview and reason and contextual then''')
    s=sub(s,'action.InputBegan:Connect(function(input)',KEYS+'action.InputBegan:Connect(function(input)')
    s=span(s,'elseif key == Enum.KeyCode.M and page ~= "Death" then','elseif placement and input.UserInputType == Enum.UserInputType.MouseButton2 then','')
    s=sub(s,'elseif key == Enum.KeyCode.E then\n\t\tpress(input, true)\n\telseif input.UserInputType == Enum.UserInputType.MouseButton1 then','elseif input.UserInputType == Enum.UserInputType.MouseButton1 then')
    s=sub(s,'if slot and not page then\n\t\tselectSlot(slot)','if slot and not page and not Guide.kit.act.using then\n\t\tselectSlot(slot)')
    s=sub(s,'if page then return end\n\tif placement then clearPreview() end\n\tif activeSnapshot() then','if page or (Guide.kit and Guide.kit.act.using) then return end\n\tif placement then clearPreview() end\n\tif activeSnapshot() then')
    s=sub(s,'if Guide.ref=="" then message(tx("error.EMPTY_QUICKSLOT"))','if Guide.ref=="" then message(if locale=="ko" then "[I] 가방 열기" else "I  ·  Equip from bag")')
    s=span(s,'if Guide.awaitId then\n\t\tif page or not root','Guide.refresh(root,nextInteraction,now)','')
    s=span(s,'local caption=contextual\n\tif nextInteraction and not build','local glyph=if build then', '''markTarget(nil,"")
    local keyLegend=interact:FindFirstChild("Legend") :: TextLabel
    keyLegend.Visible=false
    ''')
    s=sub(s,'interact.Text = contextual\n\tend\n\tif build and root then','''interact.Text = contextual
    end
    Guide.kit.tick(root,nextInteraction,now,build,not snapshotNeeded)
    if build and root then''')
    s=sub(s,'Guide.kit=require("./SurvivalKit").new({','''Guide.closeHint=label(panel,"CloseKeys","",UDim2.fromOffset(138,26),UDim2.new(1,-334,0,15))
    Guide.closeHint.TextColor3=palette.paper
    Guide.closeHint.TextSize=13
    Guide.closeHint.Visible=false
    Guide.closeHint.ZIndex=10
    Guide.kit=require("./SurvivalKit").new({''')
    s=sub(s,'panel.Visible = page ~= nil','''panel.Visible = page ~= nil
    if Guide.closeHint then
        Guide.closeHint.Visible=page~=nil and page~="Death" and Input.KeyboardEnabled and gui.AbsoluteSize.X>=640
        local k=if page=="Bag" then "I" elseif page=="Facilities" or page=="Recipes" then "F" elseif page=="Menu" then "M" else ""
        Guide.closeHint.Text=(if k=="" then "E" else k.." / E").."   "..tx("ui.common.close")
    end''')
    src['Bootstrap']=s
    s=src["Sense"]
    s=sub(s,'if obj==layer or not obj:IsA("GuiObject")','if obj==layer or obj.Name=="HitVignette" or not obj:IsA("GuiObject")')
    s=span(s,'-- A brass bearing carries','local pinOffsets=', '''-- A small loose-item glint instead of the old container.
local supply=marker("Supply")
local needle=plate(supply,"Bearing",0,0,1,1,ink,0)
needle.BackgroundTransparency=1
local pointer=arrow(needle,-17,brass)
local core=plate(supply,"Glint",0,0,18,18,ink,45)
local lid=plate(core,"Rim",0,0,13,13,brass,0)
plate(lid,"Cut",0,0,9,9,ink,0)
local body=plate(core,"Dot",0,0,5,5,brass,0)
''')
    src["Sense"]=s
    # Decorative full-screen effects (the damage vignette and compass) also count as hit-test
    # results. Block placement hover only when a real control covers the world point.
    s=src["Bootstrap"]
    s=sub(s,'if #playerGui:GetGuiObjectsAtPosition(xy.X, xy.Y) == 0 then pickGround(xy) end','''for _,hit in playerGui:GetGuiObjectsAtPosition(xy.X,xy.Y) do
            local p:Instance?=hit
            while p and p~=playerGui do
                if p:IsA("GuiButton") or p:IsA("TextBox") or p:IsA("ScrollingFrame") then return end
                p=p.Parent
            end
        end
        pickGround(xy)''')
    s=sub(s,'if placementCard.Text ~= summary then placementCard.Text = summary end','''if Input.KeyboardEnabled and locale=="ko" then
            local status=if placementBlocked then "설치 불가" else "E 설치"
            summary=definition.."  "..formatNumber(rotation).."°"..string.char(10)..status.."    R 회전    우클릭 취소"
        end
        if placementCard.Text ~= summary then placementCard.Text = summary end''')
    src["Bootstrap"]=s
    # Teach tool requirements before the collision surface. Never relax the use distance.
    s=src["Bootstrap"]
    s=sub(s,'elseif node then 4 else 4.5','elseif node then 8 else 4.5')
    s=sub(s,'if not available or (loot and not matched) then return end','''if not available or (loot and not matched) then return end
            if node and not collect and range>4 then cost+=12 end''')
    s=sub(s,'if not preview and contextual and Guide.kit.contextual(context) then','if not preview and contextual and Guide.kit.contextual(context,liveRoot) then')
    src["Bootstrap"]=s
    # A hit, target removal or consumption can invalidate a previous server token.
    # Never silence a declined Begin; only retire stale keep-alive/end responses.
    s=src["ClientCommands"]
    s=sub(s,'-- USE retires its token on the server when the item finishes. A pulse or release can arrive afterward.\n\t\tlocal ignoredCode = if intent == "USE" then "INVALID_TARGET" else nil',
            '-- The server can end a token first after damage, completion or a vanished target.\n        local ignoredCode: Protocol.Code = "INVALID_TARGET"')
    src["ClientCommands"]=s
