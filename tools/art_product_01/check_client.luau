-- Read-only LOCAL Studio Client QA. Separate detached image hosts from live HUD evidence.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService("RunService"):IsStudio())
local p=game.Players.LocalPlayer
local stage=p.PlayerScripts.Client.art.Pilot02
local entry=require(stage.Entry)
local book=require(stage.Registry)
assert(entry.enabled)
local loaded={}
local count=0
for k,row in book.rows do
    local uri="rbxassetid://"..row.assetId
    require(stage.ImageFetch).fetch(uri,function(ok)
        loaded[k]=ok
        count+=1
    end)
end
local limit=os.clock()+15
repeat task.wait(.05) until count==31 or os.clock()>=limit
local slot=Instance.new("ImageLabel")
local trial=Instance.new("Folder")
slot.Parent=trial
local images={}
for _,id in {"BOT-01","FAC-01"} do
    slot:SetAttribute("ContentId",id)
    entry.slot(slot,id)
    local detail=nil
    local release=entry.detail(id,function() return function() end end,function(uri) detail=uri end)
    local t=os.clock()+7
    repeat task.wait(.06) until detail and slot.ImageRectOffset==Vector2.new(if id=="BOT-01" then 640 else 384,if id=="BOT-01" then 256 else 896) or os.clock()>t
    images[id]={atlas=slot.Image,detail=detail,rect=tostring(slot.ImageRectOffset)}
    release()
end
trial:Destroy()
return game.HttpService:JSONEncode({profile="LOCAL native port, detached UI check",ok=loaded,count=count,images=images})
