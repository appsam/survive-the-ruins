--!strict
-- Presentation only. The server marker is the only destination. No extrapolation or gameplay writes.
local Motion = {}
local abs, min, clamp, sqrt = math.abs, math.min, math.clamp, math.sqrt
local function length(x:number,y:number,z:number):number
    return sqrt(x*x+y*y+z*z)
end

function Motion.new(x:number,y:number,z:number,time:number,stamp:number?)
    return {
        x=x,y=y,z=z, x0=x,y0=y,z0=z, tx=x,ty=y,tz=z,
        yaw=math.pi, goal=math.pi, speed=0, turn=0, error=0, seen=false,
        stamp=stamp, received=time, last=time, started=time, span=0,
    }
end
export type State = typeof(Motion.new(0,0,0,0,nil))

local function arrive(s:State,x:number,y:number,z:number)
    s.x,s.y,s.z=x,y,z
    s.x0,s.y0,s.z0=x,y,z
    s.tx,s.ty,s.tz=x,y,z
    s.span,s.speed,s.turn,s.error=0,0,0,0
end

-- dt is client elapsed time. stamp is an optional server sample time, never subtracted from client time.
function Motion.step(s:State,time:number,x:number,y:number,z:number,stamp:number?,
                     distance:number,impact:boolean,dead:boolean):number
    if time<s.last then return 0 end
    local dt=time-s.last
    s.last=time
    local ux,uy,uz=x-s.tx,y-s.ty,z-s.tz
    local step=length(ux,uy,uz)
    local moving=step>0.0001
    local cap=if impact then 0 elseif distance<=8 then 1.1 elseif distance<=18 then 2.75 else 9
    local age=time-s.received
    if dead or dt>0.45 or (moving and (step>14 or abs(uy)>5 or (age>2.6 and step>6))) then
        arrive(s,x,y,z)
        s.received=time
        s.stamp=stamp
        s.goal=s.yaw
        s.seen=false
        -- Bone time must still advance during death and network recovery.
        return dt
    end
    if moving then
        -- Coalesced replication can deliver the timestamp and position on different frames.
        local interval=age
        local previous=s.stamp
        if stamp and previous and stamp>previous and stamp-previous<=2.5 then
            interval=stamp-previous
        end
        if stamp and (not previous or stamp>previous) then s.stamp=stamp end
        s.received=time
        if ux*ux+uz*uz>0.000025 then s.goal=math.atan2(ux,uz) end
        -- A delayed 500 ms sample can arrive inside the nominal near tier. Avoid going
        -- stationary halfway through its interval unless the player is within combat reach.
        local limit=if distance<9 then .19 elseif distance<160 then .55 else 2
        -- A long idle gap isn't a cadence estimate. Stop on the last reported point.
        s.span=clamp(if not s.seen or age>limit*2.2 then min(.20,interval) else interval,.045,limit)
        s.seen=true
        s.started=time-min(dt,s.span*.45)
        -- Clip the segment origin once. Clipping every interpolated point alone can pin
        -- several consecutive frames to the edge when a delayed sample spans the cap.
        local ax,ay,az=s.x-x,s.y-y,s.z-z
        local g=length(ax,ay,az)
        local k=if g>cap then cap/g else 1
        s.x0,s.y0,s.z0=x+ax*k,y+ay*k,z+az*k
        s.tx,s.ty,s.tz=x,y,z
    end
    local oldX,oldZ=s.x,s.z
    -- Advance one presentation frame on receipt to avoid a dead frame at each sample boundary.
    local progress=if s.span>0 then clamp((time-s.started)/s.span,0,1) else 1
    local px=s.x0+(s.tx-s.x0)*progress
    local py=s.y0+(s.ty-s.y0)*progress
    local pz=s.z0+(s.tz-s.z0)*progress
    local ex,ey,ez=px-s.tx,py-s.ty,pz-s.tz
    local gap=length(ex,ey,ez)
    -- Tighten during contact. Never let a later frame move back toward an old sample.
    if not moving then cap=min(cap,s.error) end
    if gap>cap then
        local k=cap/gap
        px,py,pz=s.tx+ex*k,s.ty+ey*k,s.tz+ez*k
        gap=cap
    end
    s.x,s.y,s.z,s.error=px,py,pz,gap
    if dt<=0 then return 0 end
    local angle=math.atan2(math.sin(s.goal-s.yaw),math.cos(s.goal-s.yaw))
    local spin=clamp(angle,-math.pi*3.5*dt,math.pi*3.5*dt)
    s.yaw=math.atan2(math.sin(s.yaw+spin),math.cos(s.yaw+spin))
    s.turn=spin/dt
    local raw=min(30,length(px-oldX,0,pz-oldZ)/dt)
    s.speed+=(raw-s.speed)*(1-math.exp(-dt*20))
    if s.speed<0.02 then s.speed=0 end
    return dt
end

return table.freeze(Motion)
