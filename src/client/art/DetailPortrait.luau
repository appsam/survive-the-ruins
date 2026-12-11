--!strict
-- One visible selection may have several GUI consumers during a panel rebuild.
type Image = any
type Paint = (Image?,number)->()
type Port = {
	now: ()->number, later: (number,()->())->(()->()),
	read: (string)->buffer?, upload: (buffer,number)->Image?, drop: (Image)->(),
	report: (string,number|string)->(),
}
type Entry = {id:string, views:{[Paint]:boolean}, image:Image?, edge:number, stop:(()->())?, idle:(()->())?}
type Failure = {at:number, delay:number, used:number, invalid:boolean}
local Detail = {}

function Detail.displayEdges(width:number,height:number,source:number,compactSource:number?):(number,number)
	local bounds=math.max(0,math.min(width,height))
	return math.min(bounds,source),math.min(bounds,48,compactSource or 48)
end

function Detail.intersects(left:number,top:number,right:number,bottom:number,x:number,y:number,w:number,h:number):boolean
	return math.max(left,x)<math.min(right,x+w) and math.max(top,y)<math.min(bottom,y+h)
end

function Detail.cache(p:Port)
	local current:Entry?=nil
	local failures:{[string]:Failure}={}
	local uses,allocations,releases,reuses=0,0,0,0
	local budgetReadyAt=0
	local function record(id:string,invalid:boolean)
		local prior=failures[id]
		local delay=if invalid then math.huge elseif prior then math.min(60,prior.delay*2) else 2
		uses+=1
		failures[id]={at=p.now()+delay,delay=delay,used=uses,invalid=invalid}
		local count,old,stamp=0,"",math.huge
		for key,v in failures do
			count+=1
			if v.used<stamp then old,stamp=key,v.used end
		end
		if count>12 then failures[old]=nil;count-=1 end
		p.report("NegativeEntries",count)
	end
	local function release(s:Entry)
		for view in s.views do view(nil,0) end
		if s.image then
			p.drop(s.image)
			s.image=nil
			releases+=1
			p.report("Releases",releases)
		end
		s.edge=0
		p.report("Edge",0)
	end
	local function retire(s:Entry)
		if s.idle then s.idle();s.idle=nil end
		if s.stop then s.stop();s.stop=nil end
		release(s)
		table.clear(s.views)
		current=nil
		p.report("SelectedId","")
	end
	local function schedule(s:Entry)
		local f=failures[s.id]
		if f and f.invalid then return end
		s.stop=p.later(math.max(0,math.max(budgetReadyAt,if f then f.at else 0)-p.now()),function()
			s.stop=nil
			if current~=s or not next(s.views) then return end
			local raw=p.read(s.id)
			if not raw then record(s.id,true);return end
			p.report("DecodedBytes",buffer.len(raw))
			if s.image then release(s) end -- Never hold two editable images, even during upgrade.
			for _,edge in {512,256,128} do
				local image=p.upload(raw,edge)
				if image then
					s.image,s.edge=image,edge
					allocations+=1
					p.report("Allocations",allocations)
					p.report("Edge",edge)
					for view in s.views do view(image,edge) end
					break
				end
			end
			raw=nil
			p.report("DecodedBytes",0)
			if s.edge==512 then
				failures[s.id]=nil
				local n=0
				for _ in failures do n+=1 end
				p.report("NegativeEntries",n)
			else
				if s.edge==0 then budgetReadyAt=p.now()+.45 end
				record(s.id,false)
				schedule(s)
			end
		end)
	end
	local function attach(id:string,paint:Paint):()->()
		local s=current
		if s and s.id~=id then retire(s);s=nil end
		if s then
			if s.idle then s.idle();s.idle=nil end
			reuses+=1
			p.report("Reuses",reuses)
		else
			local fresh:Entry={id=id,views={},image=nil,edge=0,stop=nil,idle=nil}
			s=fresh
			current=s
			p.report("SelectedId",id)
		end
		local entry=s :: Entry
		entry.views[paint]=true
		if not entry.stop and entry.edge<512 then schedule(entry) end
		paint(entry.image,entry.edge)
		return function()
			if current~=entry or not entry.views[paint] then return end
			entry.views[paint]=nil
			paint(nil,0)
			if not next(entry.views) then
				entry.idle=p.later(0,function()
					entry.idle=nil
					if current==entry and not next(entry.views) then retire(entry) end
				end)
			end
		end
	end
	return {attach=attach,destroy=function()
		if current then retire(current) end
		table.clear(failures)
	end}
end

type Binder = (any,string,any,any,any?)->()
local ready:Binder?=nil
local pending:{()->()}={}
function Detail.install(b:Binder)
	ready=b
	local initial=pending
	pending={}
	for _,invoke in initial do invoke() end
end
function Detail.bind(parent:any,id:string,size:any,position:any,artIn:any?)
	local b=ready
	if b then b(parent,id,size,position,artIn)
	else table.insert(pending,function()
		local installed=ready
		if parent.Parent and installed then installed(parent,id,size,position,artIn) end
	end) end
end
return Detail
