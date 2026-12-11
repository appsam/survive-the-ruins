import argparse,json,sys
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('--candidate',type=Path,required=True);p.add_argument('--out',type=Path,required=True);p.add_argument('--bridge',type=Path,default=Path(__file__).resolve().parent);p.add_argument('--id',required=True);a=p.parse_args()
sys.path.insert(0,str(a.bridge));from studiomcp import Studio
s=Studio();fn=lambda c:s.call('execute_luau',studio_id=a.id,datamodel_type='Client',code=c)[0]['text']
assert any(x['id']==a.id and x['mode']=='Play' and x['file']=='Hero03-After.rbxlx' and not x['persistedToCloud'] for x in json.loads(s.call('list_roblox_studios')[0]['text'])['studios'])
mods={f.stem:f.read_text() for f in a.candidate.glob('*.luau') if not f.stem.startswith('check_')}
try:
 code='''local shelf=Instance.new("Folder");shelf.Name="PilotNativeQATemporary";local all=game.HttpService:JSONDecode([==['''+json.dumps(mods)+''']==]);for name,src in all do local m=Instance.new("ModuleScript");m.Name=name;m.Source=src;m.Parent=shelf end
local result
local status,err=pcall(function()
 local H=require(shelf.PresentationHost);local R=require(shelf.RegisteredVisual);local G=require(shelf.DependencyGate);local timer=require(shelf.ImageFetch).after
 local transport={};local pending={};local timeout=0;local shown={}
 function transport.fetch(uri,done)table.insert(pending,done);return function()timeout+=1 end end
 transport.after=timer
 local target={ownerType="Group",ownerId="1",universeId="2"};local testRow={assetId="3",kind="Image",enabled=true,permissionVerified=true,ownerType="Group",ownerId="1",universeId="2"}
 local views=assert(H.nativeImages("REGISTERED_PILOT",{["ui.detail.BOT-01"]=testRow,["ui.detail.FAC-01"]=testRow},target,{showSlot=function()end,showDetail=function(id)table.insert(shown,id)end},transport,.05))
 views.selectItem("BOT-01");task.wait(.15);views.selectItem("FAC-01");assert(#pending==2);pending[1](true);pending[2](true);assert(#shown==1 and shown[1]=="FAC-01");views.close()
 local f=Instance.new("Folder");f.Parent=shelf;local m=Instance.new("Model");m.Parent=f
 local v=R.new("REGISTERED_PILOT",{},target,f,1);local denied=false;v.selectVisual("BOT-01",m,CFrame.identity,nil,function(ok,why)denied=(not ok and why=="UNAPPROVED_RESOURCE")end);assert(denied);assert(m.Parent==f);v.close()
 result={productModules=8,expired=timeout,lateIgnored=true,lastVisible=shown[1],inactiveCatalogDenied=true,modelParentPreserved=true,networkCalls=0,measuredDeadlineS=.05,placeId=game.PlaceId,universeId=game.GameId,scope="real task timer, published IDs disabled, injected local transport"}
end);shelf:Destroy();if not status then error(tostring(err))end;return game.HttpService:JSONEncode(result)'''
 data=json.loads(fn(code));data['productModules']=len(mods);a.out.write_text(json.dumps(data,indent=2)+'\n');print(data)
finally:s.p.stdin.close();s.p.wait(timeout=8)
