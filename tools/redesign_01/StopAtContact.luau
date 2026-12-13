--!strict
-- Clip only the final segment of a verified ordinary pursuit, along the route.
-- Do not offset a target across a wall or pull apart actors already in contact.
local function stopAtContact(a,b,p,radius:number)
    local dx,dy,dz=b.x-a.x,b.y-a.y,b.z-a.z
    local x,y,z=a.x-p.x,a.y-p.y,a.z-p.z
    local aa=dx*dx+dy*dy+dz*dz
    local cc=x*x+y*y+z*z-radius*radius
    local half=x*dx+y*dy+z*dz
    if aa<1e-8 or cc<=0 or half>=0 then return nil end
    local det=half*half-aa*cc
    if det<=0 then return nil end
    local u=(-half-math.sqrt(det))/aa
    if u<0 or u>=1 then return nil end
    return {x=a.x+dx*u,y=a.y+dy*u,z=a.z+dz*u}
end
return stopAtContact
