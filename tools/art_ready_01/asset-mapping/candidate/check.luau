--!strict
local Approval=require("./AssetApproval")
local Images=require("./LazyImage")
assert(Approval.resolve(nil,"group","experience")==nil)
assert(Approval.resolve({enabled=false,permissionVerified=false},"group","experience")==nil)
assert(Approval.resolve({enabled=true,permissionVerified=true,assetId="pending",assetOwnerId="group",universeId="experience"},"group","experience")==nil)
assert(Approval.resolve({enabled=true,permissionVerified=true,assetOwnerId="different",universeId="experience"},"group","experience")==nil)
local log: {string}={}
local completions: { (boolean)->() }={}
local pane=Images.new({
    resolve=function(k) return if k=="unregistered" then nil else "fixture/"..k end,
    showSlot=function(k) table.insert(log,"slot/"..(k or "closed")) end,
    showDetail=function(k,_) table.insert(log,"detail/"..k) end,
    fetch=function(uri,done) table.insert(log,"fetch/"..uri);table.insert(completions,done) end,
})
pane.selectItem("unregistered");assert(#completions==0)
pane.selectItem("A");pane.selectItem("B");pane.selectItem("C")
assert(#completions==1);completions[1](true)
assert(#completions==2 and log[#log]=="fetch/fixture/C")
pane.close();completions[2](true);assert(log[#log]=="slot/closed")
pane.selectItem("C");completions[3](false);assert(log[#log]=="fetch/fixture/C")
pane.selectItem("C");completions[4](true);completions[4](true)
local detail=0;for _,v in log do if v:match("^detail") then assert(v=="detail/C");detail+=1 end end
assert(detail==1)
print("PASS: pending registration, denied owner, no eager fetch, single in-flight, newest selection, close, failure, retry and duplicate completion.")
