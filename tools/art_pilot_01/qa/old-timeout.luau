local old=require("./LazyImage")
local waiting={}
local p=old.new({resolve=function(x)return x end,showSlot=function()end,showDetail=function()end,
    fetch=function(uri,_) table.insert(waiting,uri) end})
p.selectItem("BOT-01");p.selectItem("FAC-01")
assert(#waiting==1 and waiting[1]=="BOT-01")
print("REPRODUCED: second selection never dispatched while the first fetch has no completion.")
