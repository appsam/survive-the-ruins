--!strict
local function smooth(t:number):number
	t=math.clamp(t,0,1)
	return t*t*(3-2*t)
end

-- Active time stops with the world. Both ends of the daylight interval meet the night at full darkness.
local function night(seconds:number):number
	local t=seconds%720
	return 1-smooth(math.min(t,540-t)/30)
end

local function slab(o:number,d:number,half:number,lo:number,hi:number):(number,number)
	if math.abs(d)<1e-7 then
		if math.abs(o)>half then return 1,0 end
		return lo,hi
	end
	local a,b=(-half-o)/d,(half-o)/d
	return math.max(lo,math.min(a,b)),math.min(hi,math.max(a,b))
end
local function crosses(x:number,y:number,z:number,dx:number,dy:number,dz:number,hx:number,hy:number,hz:number):boolean
	local lo,hi=slab(x,dx,hx,0,1)
	lo,hi=slab(y,dy,hy,lo,hi)
	lo,hi=slab(z,dz,hz,lo,hi)
	return lo<=hi
end
local function clockHours(seconds:number):number
	local within=seconds%720
	return if within<540 then 6+12*within/540 else (18+12*(within-540)/180)%24
end
return table.freeze({night=night,crosses=crosses,clockHours=clockHours})
