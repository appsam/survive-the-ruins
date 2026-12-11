--!strict
local Detail=require("../../../src/client/art/DetailPortrait")
local now=0
type Task = {when:number,fn:()->(),stop:boolean,seq:number}
local queue:{Task}={}
local seq=0
local function later(delay:number,fn:()->()):()->()
	seq+=1
	local t:Task={when=now+delay,fn=fn,stop=false,seq=seq}
	table.insert(queue,t)
	return function() t.stop=true end
end
local function advance(seconds:number)
	local goal=now+seconds
	while true do
		local nextTask:Task?=nil
		for _,t in queue do
			if not t.stop and t.when<=goal and (not nextTask or t.when<nextTask.when or (t.when==nextTask.when and t.seq<nextTask.seq)) then nextTask=t end
		end
		if not nextTask then break end
		now=nextTask.when
		nextTask.stop=true
		nextTask.fn()
	end
	now=goal
end
local attrs:{[string]:any}={}
local attempts:{number}={}
local count,maxResident,allowed=0,0,512
local reads:{[string]:number}={}
local c=Detail.cache({
	now=function() return now end,
	later=later,
	report=function(k,v) attrs[k]=v end,
	read=function(id)
		reads[id]=(reads[id] or 0)+1
		if id=="invalid" then return nil end
		return buffer.create(16)
	end,
	upload=function(_,edge)
		table.insert(attempts,edge)
		if edge>allowed then return nil end
		count+=1
		maxResident=math.max(maxResident,count)
		return {live=true}
	end,
	drop=function(img) assert(img.live);img.live=false;count-=1 end,
})
local function consumer()
	local visual:{image:any,edge:number}={image=nil,edge=0}
	local function draw(texture:any,edge:number)
		if texture then assert(texture.live) end
		visual.image,visual.edge=texture,edge
	end
	return visual,draw
end
local a,view=consumer()
local b,other=consumer()
local close=c.attach("MAT-01",view)
assert(count==0 and reads["MAT-01"]==nil)
advance(0)
assert(a.edge==512 and count==1 and attrs.DecodedBytes==0)
local original=a.image
close()
close=c.attach("MAT-01",other)
advance(0)
assert(b.image==original and count==1 and #attempts==1 and attrs.Reuses==1)
allowed=128
local close2=c.attach("ARM-01",view)
assert(b.edge==0 and count==0 and not original.live)
close() -- obsolete consumer may disappear after a different ID binds
advance(0)
assert(a.edge==128 and count==1 and table.concat(attempts,",")=="512,512,256,128")
allowed=256
advance(2)
assert(a.edge==256 and count==1)
allowed=512
advance(4)
assert(a.edge==512 and count==1 and maxResident==1)
close2()
advance(0)
assert(count==0 and attrs.SelectedId=="")
allowed=0
local closed=c.attach("MAT-02",view)
advance(0)
assert(a.edge==0 and count==0)
local failures=#attempts
closed()
advance(0)
for _=1,20 do
	closed=c.attach("MAT-02",view)
	advance(.02)
	closed()
	advance(0)
end
assert(#attempts==failures,"reopening bypassed cooldown")
closed=c.attach("MAT-02",view)
advance(1.5)
assert(#attempts==failures)
allowed=512
advance(.2)
assert(a.edge==512 and count==1,"visible fallback did not recover")
closed()
advance(0)
c.attach("invalid",view)
advance(200)
assert(reads.invalid==1 and count==0)
allowed=0
c.attach("deny-one",view)
advance(0)
local burst=#attempts
for i=1,18 do c.attach("navigated"..i,view);advance(.01) end
assert(#attempts==burst,"different selection IDs bypassed budget cooldown")
for i=1,18 do c.attach("unavailable"..i,view);advance(.46) end
assert(attrs.NegativeEntries==12)
local before=#attempts
advance(600)
assert(#attempts-before<50,"allocator retry storm")
c.destroy()
before=#attempts
advance(600)
assert(#attempts==before and count==0 and attrs.Allocations==attrs.Releases)
local e,m=Detail.displayEdges(456,400,128,16)
assert(e==128 and m==16)
e,m=Detail.displayEdges(456,400,0,nil)
assert(e==0 and m==48)
e,m=Detail.displayEdges(35,18,256,128)
assert(e==18 and m==18)
e,m=Detail.displayEdges(405,480,512,128)
assert(e==405 and m==48)
assert(not Detail.intersects(1,100,200,201,1,1,240,99))
assert(Detail.intersects(1,99,200,201,1,1,240,99))
print("detail_cache PASS: 512/256/128, single residency, same-ID reuse, close/switch/destroy, bounded retry, reopen and recovery, invalid source, compact limits")
