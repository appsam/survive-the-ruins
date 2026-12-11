"""Exercise the product HUD layout and incident sheet with headless GUI geometry/callback fixtures.

Usage: python3 check_hud_recovery.py REPO [BOOTSTRAP]
The fixture supplies Roblox value constructors and parents. Engine font shaping, input delivery
and AUTO-size measurement need Studio evidence and are outside these assertions.
"""
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve()
BOOTSTRAP = Path(sys.argv[2]) if len(sys.argv) == 3 else ROOT/'src/client/Bootstrap.client.luau'
source = BOOTSTRAP.read_text()
dials = (ROOT/'src/client/interface/HudDials.luau').read_text()
layout = source[source.index('local function arrangeHud()'):source.index('gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(arrangeHud)')]
badge = source[source.index("\tfunction Instrument.weaponReading"):source.index("\tfunction Instrument.socket")]
recovery = source[source.index('local RecoverySheet ='):source.index('local recipeScroll =')]
base = r'''
local UDim={new=function(s,o) return {Scale=s,Offset=o} end}
local UDim2={}
function UDim2.new(s,x,t,y) return {X=UDim.new(s,x),Y=UDim.new(t,y)} end
function UDim2.fromOffset(x,y) return UDim2.new(0,x,0,y) end
function UDim2.fromScale(x,y) return UDim2.new(x,0,y,0) end
local Vector2={new=function(x,y)return {X=x,Y=y}end,zero={X=0,Y=0}}
local function names()return setmetatable({},{__index=function(_,k)return k end})end
local Enum=setmetatable({},{__index=function()return names()end})
local Instance={new=function() return {} end}
local function round()end
local Instrument={};local cyan=1;local Color3={fromRGB=function()return 0 end};local ColorSequence={new=function()return {} end}
local function node(name,parent,size,pos)
 local o={Name=name, parent=parent, children={},Size=size or UDim2.fromOffset(0,0),Position=pos or UDim2.fromOffset(0,0),AnchorPoint=Vector2.zero}
 function o:FindFirstChild(k)return self.children[k]end
 function o:IsA(k)return k=="GuiObject" end
 function o:SetAttribute(k,v) self[k]=v end
 if parent then assert(not parent.children[name],name);parent.children[name]=o end
 return o
end
local gui=node('Gui');gui.AbsolutePosition=Vector2.zero
local status,clock,armorBand,toolbar=node('Vitals'),node('Clock'),node('Armor'),node('Tools')
local openBag,openFacilities,openMenu=node('Bag'),node('Facilities'),node('Menu')
for _,v in {openBag,openFacilities,openMenu} do for _,k in {'Legend','Glyph','Shortcut'} do node(k,v) end end
local bar,weaponBand,reload,action,interact,notice=node('Bar'),node('Weapon'),node('Reload'),node('Action'),node('Interact'),node('Notice')
action.AnchorPoint=Vector2.new(1,1);interact.AnchorPoint=Vector2.new(1,1)
node('Legend',action);node('Legend',interact)
for _,k in {'ToolMark','AmmoMark','Charge','Condition'} do node(k,weaponBand) end
local track=node('MagazineTrack',weaponBand);node('Load',track)
local slots={};for i=1,5 do slots[i]=node('Slot'..i) end
local palette={ink=1};local playerGui=node('PlayerGui');local touchGui=node('TouchGui',playerGui);local jump=node('JumpButton',touchGui);jump.AbsoluteSize=Vector2.new(54,54);local Input={TouchEnabled=false};local preview=nil
local function rect(o,p)
 local w=o.Size.X.Scale*p.w+o.Size.X.Offset;local h=o.Size.Y.Scale*p.h+o.Size.Y.Offset
 return {x=p.x+p.w*o.Position.X.Scale+o.Position.X.Offset-o.AnchorPoint.X*w,y=p.y+p.h*o.Position.Y.Scale+o.Position.Y.Offset-o.AnchorPoint.Y*h,w=w,h=h}
end
local function separated(a,b)return a.x+a.w<=b.x or b.x+b.w<=a.x or a.y+a.h<=b.y or b.y+b.h<=a.y end
local function inside(r,w,h)return r.x>=0 and r.y>=0 and r.x+r.w<=w and r.y+r.h<=h end
'''
layout_test = r'''
for _,viewport in {{1280,720},{1200,650},{850,550},{749,388},{749,330},{640,320},{375,650}} do
 for _,mode in {'mouse','touch','jump'} do
  local w,h=viewport[1],viewport[2]
  local touch=mode~='mouse'
  Input.TouchEnabled=touch;jump.Visible=mode=='jump';jump.AbsolutePosition=Vector2.new(w-72,h-82)
  reload.Visible=true;gui.AbsoluteSize=Vector2.new(w,h)
  arrangeHud();local canvas={x=0,y=0,w=w,h=h};local vitals,world,tools,belt=rect(status,canvas),rect(clock,canvas),rect(toolbar,canvas),rect(bar,canvas)
  assert(inside(vitals,w,h) and inside(world,w,h) and inside(tools,w,h) and inside(belt,w,h));assert(separated(vitals,world) and separated(world,tools) and separated(vitals,tools));assert(separated(vitals,belt))
  assert(vitals.y<=10 and vitals.h<=50 and world.h<=32);assert(math.abs(world.x+world.w/2-w/2)<=1)
  if not touch and w>=850 and h>=545 then assert(belt.x<40) else assert(math.abs(belt.x+belt.w/2-w/2)<=1)end
  local attack,use=rect(action,canvas),rect(interact,canvas)
  assert(inside(attack,w,h) and inside(use,w,h));assert(separated(attack,use) and separated(belt,attack));assert(math.min(attack.w,attack.h,use.w,use.h)>=44)
  local last=nil
  for _,nav in {openBag,openFacilities,openMenu} do local box=rect(nav,tools);assert(inside(box,w,h) and box.w>=44 and box.h>=44 and box.w==box.h);assert(not last or separated(last,box));assert(separated(box,attack) and separated(box,use));last=box end
  last=nil
  for _,slot in slots do local box=rect(slot,belt);assert(inside(box,w,h) and box.w>=44 and box.h>=44);assert(not last or separated(last,box));last=box end
  if jump.Visible then local button={x=jump.AbsolutePosition.X,y=jump.AbsolutePosition.Y,w=54,h=54};assert(separated(attack,button) and separated(use,button))end
  local load=rect(reload,canvas)
  for _,data in {{true,'15 / 19  +32','88 / 100',0.8},{true,'120 / 140  +12000','100 / 100',0},{false,'100 / 100',nil,1},{false,'12',nil,nil}} do
   Instrument.weaponReading(weaponBand,data[1],data[2],data[3],data[4]);local badge=rect(weaponBand,belt)
   assert(inside(badge,w,h) and inside(load,w,h) and separated(badge,load));assert(separated(vitals,badge) and separated(vitals,load));assert(badge.w<belt.w and badge.h<44)
   assert(weaponBand.children.Charge.Text==data[2] and weaponBand.children.Condition.Visible==(data[3]~=nil));assert(track.Visible==(data[4]~=nil))
  end
 end
end
print('PASS HUD 7 safe areas x 3 input/jump modes with 4 readouts; upper vital capsules, centered clock, 5 reachable slots, compact numeric displays, nav/action/jump separation')
'''
recovery_mock = r'''
local FieldPrint={ink=1,steel=2,paper=3,white=4,brass=5,mint=6,rust=7}
function FieldPrint.block(parent,name,size,pos,color) return node(name,parent,size,pos) end
function FieldPrint.text(parent,name,text,size,pos,font,color) local n=node(name,parent,size,pos);n.Text=text;return n end
function FieldPrint.button(parent,name,text,size,pos,bg,fg,cb)local n=node(name,parent,size,pos);n.Text=text;n.callback=cb;return n end
function FieldPrint.line()end
function FieldPrint.flow()end
'''
recovery_test = r'''
for _,w in {375,530,680,790} do
 for _,state in {'confirmed-right','confirmed-empty','pending-rights','unknown-rights','sending','failed','confirm'} do
  local calls={};local function call(k)return function()table.insert(calls,k)end end
  local p=node('Rows');p.AbsoluteSize=Vector2.new(w,312)
  local hasRight=state=='confirmed-right';local m={day='Day 31',survivalTime='14 321 s',rights=state,
    state=if state=='pending-rights' then 'PENDING' elseif state=='unknown-rights' then 'UNAVAILABLE' else 'CONFIRMED',
    note=if not hasRight then 'note' else nil, confirming=state=='confirm',pending=state=='sending',failed=state=='failed',
    tx=function(k)return k end,revive=if hasRight then call('revive') else nil,reviveText=if hasRight then 'use' else nil,reset=call('reset'),cancel=call('cancel')}
  RecoverySheet.draw(p,m)
  local sheet=p.children.RecoveryRecord;assert(sheet.children.IncidentTag.children.SurvivedTo.Text==m.day);assert(sheet.children.IncidentTag.children.ActiveTime.Text==m.survivalTime);assert(#calls==0)
  local route=sheet.children.RightsAndRecovery
  if state=='sending' then assert(sheet.children.Pending and not route)
  elseif state=='confirm' then
   assert(not route.children.ReviveTicket and not route.children.RestartSlip);local form=route.children.ConfirmRecovery;assert(form.children.ResetConsequences.Text=='ui.death.resetConsequences');local bottom=form.children.ResetActions
   assert(bottom.children.CancelNewRun.Size.Y.Offset>=44 and bottom.children.NewRun.Size.Y.Offset>=44)
   bottom.children.CancelNewRun.callback();bottom.children.NewRun.callback();assert(table.concat(calls,',')=='cancel,reset')
  else
   assert((sheet.children.Failure~=nil)==(state=='failed'));local pass=route.children.ReviveTicket;assert(pass.children.Rights.Text==state and (pass.children.Revive~=nil)==hasRight)
   if hasRight then assert(pass.children.Revive.Size.Y.Offset>=44);pass.children.Revive.callback();assert(calls[1]=='revive')end
   local reset=route.children.RestartSlip;assert(reset.children.ResetMeaning.Text=='ui.death.resetConsequences' and reset.children.NewRun.Size.Y.Offset>=44);reset.children.NewRun.callback();assert(calls[#calls]=='reset')
  end
 end
end
print('PASS incident report fixtures 4 widths x 7 rights/operation states; values, pending interlock, explicit choices and reset confirmation')
'''
with tempfile.TemporaryDirectory() as tmp:
    script=Path(tmp)/'check.luau'
    script.write_text('\n'.join([base,'local Dials=(function()',dials,'end)()',badge,layout,layout_test,recovery_mock,recovery,recovery_test]))
    subprocess.run([shutil.which('luau') or '/opt/homebrew/bin/luau',script],check=True)
