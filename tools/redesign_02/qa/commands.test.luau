--!strict
-- Use the actual dispatch and action modules. Replace transport and time, never run in the place.
local Facts:any=require("./FieldFacts")
local Notes=require("./FieldNotes")
local new=require("./FieldActions").new
local Commands=require("./ClientCommands")
local function find(t:any,id:string)
    for _,v in t do if v.id==id then return v end end
    return nil
end
local t=0
local feedback={}
local sent={}
local function now()return t end
local function send(v:any)table.insert(sent,v)end
local function say(text:string)table.insert(feedback,text)end
local function w(k:string,e:string)return k end
local function n(id:string)return id end
local view:any
local hp,hunger=90,68
local slot=1
local page="Bag"
local cmd=Commands.new(function()return view end,send,say,now,nil)
local api:any={stop=function()end,time=now,tip=say,send=cmd.send,tx=n,word=w,name=n,
    page=function()return page end,close=function()page="HUD"end,
    live=function()return view~=nil end,
    stats=function()return {hp=hp,hunger=hunger} end,
    view=function()return view end,
    slot=function()return slot end,picked=function()end}
local a=new(api,Facts)
local function reset()
    t=0
    page="Bag"
    view={v=1,runId="run",sessionNonce="s1",quickslots={"","","","",""},items={},ground={}}
    cmd.reset()
    a.clear()
    table.clear(sent)
    table.clear(feedback)
end
local function reply(i:number,code:string,result:any?)
    local q=sent[i]
    assert(q)
    return cmd.receive({seq=q.seq,v=q.v,runId=q.runId,sessionNonce=q.sessionNonce,ok=code=="OK",code=code,result=result,stateRevision=i}::any)
end
local consumables,toolNames,count=0,0,0
for id,f in Facts do
    local x=Notes.get(id,f,w,n)
    local e=Notes.get(id,f,function(_:string,en:string)return en end,n)
    assert(#x>0 and #e>0 and x~=id and not x:find("적격"))
    count+=1
    if f.nodes then toolNames+=1 end
    if not f.useMs then continue end
    consumables+=1
    reset()
    local food={id="eat",contentId=id,quantity=2,usable=true}
    view.items={food}
    assert(a.use(food) and page=="HUD")
    assert(not a.use(food) and #sent==1)
    assert(sent[1].command=="Action.Begin" and sent[1].payload.intent=="USE" and sent[1].payload.itemId=="eat")
    assert(reply(1,"OK",{actionToken="serve"}))
    local events=1
    while t<f.useMs/1000-.09 do
        t+=.05
        a.tick(t)
        if #sent>events then
            events+=1
            assert(sent[events].command=="Action.KeepAlive" and sent[events].payload.actionToken=="serve")
            reply(events,"OK")
        end
    end
    assert(events>1 and food.quantity==2)
    view.items={{id="eat",quantity=1,usable=true,contentId=id}}
    t+=.25
    a.tick(t)
    assert(a.using==nil and #sent==events,"must not End after completed")
    reset()
    view.items={food}
    hp,hunger=100,100
    assert(not a.use(food) and #sent==0)
    hp,hunger=80,85
    assert(a.use(food))
    assert(a.cancel())
    reply(1,"OK",{actionToken="early"})
    assert(#sent==2 and sent[2].command=="Action.End")
    reset()
    view.items={food}
    assert(a.use(food))
    reply(1,"OK",{actionToken="t"})
    assert(a.cancel() and #sent==2)
    reset()
    view.items={food}
    assert(a.use(food))
    view=table.clone(view)
    view.sessionNonce="s2"
    a.tick(1)
    assert(not reply(1,"OK",{actionToken="late"}))
    assert(#sent==1 and not a.using)
end
assert(count==137 and consumables==22 and toolNames==6)
print("PASS descriptions for",count,"definitions in Korean and English. 6 approved harvesting tools. Single presses, full meters, in-flight/cancel and stale session x",consumables)
reset()
local it={id="p",quantity=1,contentId="TOOL-05",durability=85}
view.items={it}
view.quickslots[1]="preserve"
assert(a.equip(it,nil,true))
assert(sent[1].payload.index==2 and #sent==1)
assert(not a.equip(it,nil,true))
reply(1,"OK")
assert(sent[2].command=="Inventory.SelectQuickslot" and sent[2].payload.index==2)
reply(2,"OK")
assert(page=="HUD")
reset()
view.items={it}
assert(a.equip(it,4))
reply(1,"INVALID_TARGET")
assert(#sent==1 and a.equipping==nil)
reset()
local p={items={it},id="generation1"}
view.ground={p}
assert(a.take(p,it) and not a.take(p,it))
reply(1,"OK",{acceptedQuantity=1})
assert(not a.take(p,it))
view.ground={{items={it},id="generation2"}}
assert(not a.take(p,it))
print("PASS compatible quickslot placement, racing requests, failed bind, stale loot generations, duplicate taps.")
reset()
local hold=Commands.hold(cmd,now)
hold.begin("ATTACK",nil,nil)
reply(1,"OK",{actionToken="attack"})
t=.55
hold.tick()
assert(#sent==2 and sent[2].command=="Action.KeepAlive")
local num=#feedback
reply(2,"INVALID_TARGET")
hold.release()
assert(#sent==2 and #feedback==num,"a retired token should not retry End or warn twice")
hold.begin("ATTACK",nil,nil)
reply(3,"INVALID_TARGET")
assert(#feedback==num+1 and feedback[#feedback]=="INVALID_TARGET","Begin denials must still be visible")
print("PASS ended token no End or spurious alert. Genuine Begin refusal preserved.")
