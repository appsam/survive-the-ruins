"""UI-EXPAND-01. Feed exact product page functions into the existing Luau GUI fixture."""
import sys, subprocess, pathlib, tempfile
root=pathlib.Path(sys.argv[1])
boot=pathlib.Path(sys.argv[2]) if len(sys.argv)>2 else root/'src/client/Bootstrap.client.luau'
p=boot.read_text()
h=(root/'tests/integration/ui_design_05/check_bench.py').read_text()
src=h[h.index('local function pair('):h.index('local EquipmentSheetModel=')]
loc=(root/'src/client/interface/localization/Localization.luau').read_text()
src+=loc[loc.index('local languages:'):loc.index('local function regionLocale(')]
src+='local Collection=(function()\n'+(root/'src/client/interface/Collection.luau').read_text()+'\nend)()\n'
src+=r'''
local playerGui = Instance.new("Frame")
local list
local function setup(w,h)
 list=Instance.new("ScrollingFrame")
 list.Size=UDim2.fromOffset(w,h)
end
local function empty() setup(list.AbsoluteSize.X,list.AbsoluteSize.Y) end
local function child(p,n) return assert(p:FindFirstChild(n,true),n) end
local function tap(p,n) child(p,n).Activated:Fire() end
local function setPage(k) page=k end
local function row(t) local r=label(list,"Row",t,UDim2.fromOffset(40,40),UDim2.fromOffset(0,0));return r end
local function redraw()end
local function noop()end
local contentName=text
local FieldSwitchboard={rack=function()return noop end,rail=box,finish=noop}
local function switchKeys(name,limit)
 return function(caption,key,cb)
  local o=button(list,key,caption,UDim2.fromOffset(152,46),UDim2.fromOffset(0,0));o.Activated:Connect(cb)
 end
end
local sent={}
local requests={send=function(k,v) table.insert(sent,{k,v})end}
local projection
local preview=nil
local collectRobot=nil
local collectSelection={}
Instrument.chassis=noop; Instrument.punch=noop
palette.ink=1;palette.green=2;palette.amber=3
'''
for a,b in [('local function changeRow(','local RecoveryRights ='),('local choosingLanguage =','local collectSelection:'),('local function storageLabel(','local function chargerName('),('local function collectionPage(','local FieldSheets =')]:
 src+='\n'+p[p.index(a):p.index(b)]+'\n'
src+=r'''
for _,dim in {{701,244},{856,464},{460,216}} do
 local w,h=table.unpack(dim);setup(w,h)
 for _,choice in Localization.order do
  empty()
  settingsPage(redraw)
  tap(list,'Language')
  empty();settingsPage(redraw)
  local selected=playerGui:GetAttribute('Content05Language') or 'auto'
  assert(child(list,'Language_'..selected):FindFirstChild('SelectionLip'))
  local control=child(list,'Language_'..choice)
  assert(control.AbsoluteSize.X>=44 and control.AbsoluteSize.Y>=44)
  control.Activated:Fire()
  assert(playerGui:GetAttribute('Content05Language')==choice and not choosingLanguage)
 end
 playerGui:SetAttribute('Content05Quality','Auto')
 for _,level in {'Low','Medium','High','Auto'}do
  empty();settingsPage(redraw);tap(list,'Quality')
  assert(playerGui:GetAttribute('Content05Quality')==level)
 end
 for _,key in {'MasterVolume','EffectsVolume','AmbientVolume'}do
  for k=1,11 do
   empty();settingsPage(redraw);tap(child(list,key),'Lower')
   assert(playerGui:GetAttribute('Content05'..key)==math.max(0,100-10*k)/100)
  end
  for k=1,11 do
   empty();settingsPage(redraw);tap(child(list,key),'Raise')
   assert(playerGui:GetAttribute('Content05'..key)==math.min(10*k,100)/100)
  end
 end
 local data={robot={id='worker-'..w,definitionId='BOT-01'},collectOptions={enabled=true,producers={{definitionId='FAC-11',outputs={'MAT-01'}},{definitionId='FAC-13',outputs={'MAT-02','MAT-04'}}},storages={{id='internal1',definitionId='FAC-14'},{id='internal2',definitionId='FAC-14'}}}}
 projection=data
 page='Collect';empty();collectionPage(data,redraw)
 tap(list,'Producer');empty();collectionPage(data,redraw);tap(list,'Output');tap(list,'Storage')
 assert(page=='Destination');empty();collectionPage(data,redraw)
 local choices={}
 for _,k in list:GetChildren()do if k.Name=='ChooseStorage'then
  assert(not child(k,'Caption').Text:find('internal'))
  table.insert(choices,k)
 end end
 assert(#choices==2);choices[2].Activated:Fire();assert(page=='Collect')
 empty();collectionPage(data,redraw);tap(list,'ApplyCollect')
 local req=sent[#sent];assert(req[1]=='Robot.Configure' and req[2].robotId==data.robot.id and req[2].output==nil and req[2].resourceId=='MAT-04' and req[2].targetId=='FAC-13' and req[2].storageId=='internal2')
 local count=#sent; projection=nil;tap(list,'ApplyCollect');assert(#sent==count)
 empty();collectionPage(nil,redraw);assert(not list:FindFirstChild('ApplyCollect',true))
 for _,key in {'Map','Bag','Collect','Facilities','Settings','Records','Shop'}do empty();menuButton(key,key,nil);tap(list,key);assert(page==key) end
 print('PASS',w,h,'13 language selections, quality cycle, volume stops, route payload, stale apply guard, menu links')
end
'''
with tempfile.TemporaryDirectory() as tmp:
 path=pathlib.Path(tmp)/'validate.luau'
 path.write_text(src)
 subprocess.run(['luau',path],check=True)
