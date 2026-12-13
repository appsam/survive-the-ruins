"""Route 08. Original transit wreck, roadside vegetation and sightline-safe collision cores."""
from copy import deepcopy
from hashlib import sha256
import math
from random import Random
from xml.etree import ElementTree as ET

from accent import child, field

PAINT, METAL, WOOD, GLOW, ROCK, GRASS = 272, 1088, 512, 288, 800, 1280


def apply(root):
    ws,=(i for i in root.iter("Item") if i.get("class")=="Workspace")
    if any(i.findtext("Properties/string[@name='Name']")=="RD08" for i in ws.findall("Item")):
        raise ValueError("duplicate platform")
    sample=child(child(child(ws,"RD_B01"),"SplitCanopy"),"Crossbar")
    seq=0
    rng=Random(819)
    def unique():
        nonlocal seq
        seq+=1
        return "RBX"+sha256(("route08/"+str(seq)).encode()).hexdigest()[:32].upper()
    def group(parent,name):
        m=ET.SubElement(parent,"Item",{'class':"Model",'referent':unique()})
        ET.SubElement(ET.SubElement(m,"Properties"),"string",name="Name").text=name
        return m
    root_model=group(ws,"RD08")
    model=group(root_model,"LastBus")
    bx,bz,heading=-91,-22.6,-.105
    def piece(label,p,size,tint,mat=PAINT,rz=0,ry=0,rx=0,disc=False,solid=False,alpha=0):
        m=deepcopy(sample)
        m.set("referent",unique())
        x,y,z=p
        pos=(bx+math.cos(heading)*x+math.sin(heading)*z,y,bz+math.cos(heading)*z-math.sin(heading)*x)
        u,v=math.cos(heading+ry),math.sin(heading+ry)
        a,b=math.cos(rz),math.sin(rz)
        c,d=math.cos(rx),math.sin(rx)
        basis=(u*a,-u*b*c+v*d,u*b*d+v*c,b,a*c,-a*d,-v*a,v*b*c+u*d,-v*b*d+u*c)
        for prop,val in {"Name":label,"CanCollide":solid,"CanQuery":solid,"CastShadow":alpha==0 and min(size)>.14,
                         "Material":mat,"shape":2 if disc else 1,"Color3uint8":0xFF000000|int(tint,16)}.items():
            field(m,prop).text=str(val).lower() if isinstance(val,bool) else str(val)
        for f,h in zip(field(m,"CFrame"),(*pos,*basis)):f.text=str(round(h,6))
        for f,h in zip(field(m,"size"),size):f.text=str(round(h,5))
        if alpha:ET.SubElement(m.find('Properties'),'float',name='Transparency').text=str(alpha)
        model.append(m)
        return m
    coal,glass,paint,trim,brass,red,oxid="26383b","18373e","22666b","d8d1ac","e5a443","b4462b","835039"
    piece("Chassis",(0,.85,0),(18.5,.93,6.44),coal,METAL)
    piece("Body",(0,2.13,0),(19.65,2.26,6.92),paint,METAL)
    piece("Belt",(0,3.24,0),(19.7,.43,6.95),brass)
    piece("Windows",(0,4.61,0),(19.45,2.46,6.75),glass)
    piece("Crown",(0,6,0),(19.6,.47,6.93),trim,METAL)
    piece("Roof",(-.16,6.34,0),(18.88,.34,6.53),"59908c",METAL)
    piece("Collision",(0,3.13,0),(19.57,6.18,6.88),coal,solid=True,alpha=1)
    for side in (-1,1):
        piece("Shade",(0,.178,side*1.65),(19.91,.035,3.24),"101919",alpha=.5)
        piece("Rail",(-.3,6.54,3*side),(18.4,.16,.17),oxid,METAL)
        piece("Band",(0,1.55,side*3.47),(19.6,.14,.09),trim)
        piece("Sash",(0,5.26,side*3.39),(19.5,.092,.12),coal,METAL)
        for i in range(9):
            x=-9.45+i*2.36
            piece("Mullion",(x,4.6,side*3.4),(.19,2.42,.15),trim,METAL)
            if i<8:
                piece("Sky",(x+1.17,5.6,3.396*side),(2.03,.32,.055),"476260")
        for x in (-6.38,6.38):
            for z,rad,t in [(3.32,2.55,"22262a"),(3.73,1.42,"555a55"),(3.82,.86,oxid),(3.88,.32,coal)]:
                piece("Hub",(x,1.29,z*side),(.71 if z==3.32 else .13,rad,rad),t,METAL,ry=math.pi/2,disc=True)
        for i in range(12):
            x=rng.uniform(-9.2,9.2)
            piece("Patina",(x,rng.uniform(1.66,3.05),side*3.485),(rng.uniform(.16,.95),rng.uniform(.08,.28),.04),
                  rng.choice([oxid,"467476","875a43","336264"]),METAL,rz=rng.uniform(-.2,.2))
        piece("Bumper",(side*9.88,1.32,0),(.48,.54,7.06),coal,METAL)
        for z in (-2.54,2.54):
            piece("LampGasket",(side*9.86,2.19,z),(.3,.88,1.1),coal)
            piece("Lamp",(side*10.04,2.19,z),(.06,.49,.68),("f3c076" if side>0 else red),GLOW if side>0 else PAINT)
        piece("Door",(side*3.28,3.25,3.52),(.22,4.75,.16),coal)
    piece("Nose",(9.82,4.36,0),(.16,2.07,6.63),"284851")
    piece("Windscreen",(9.94,4.37,0),(.115,2.2,.17),trim)
    piece("Marquee",(9.93,5.73,0),(.31,.66,5.91),coal)
    piece("LED",(10.1,5.73,0),(.05,.18,3.6),brass,GLOW)
    for n in range(4):
        piece("Intake",(9.87,1.79+.23*n,0),(.2,.127,3.06),coal)
    for i in range(2):
        piece("Wiper",(10.01,3.99,(i-.5)*3.25),(.1,.085,2.59),coal,rx=-.22)
    for n in (-1,1):
        piece("RearPost",(-9.69,4.51,3.32*n),(.3,2.6,.26),paint)
    for x in (-6.6,-3.3):
        piece("AC",(x,6.68,0),(3,.54,4.83),"a69c7e",METAL)
        piece("Rim",(x,7,0),(.19,2.38,2.38),coal,METAL,rz=math.pi/2,disc=True)
        for n in range(3):
            piece("Rotor",(x,7.13,0),(.21,.08,2.13),"728284",METAL,ry=math.pi*n/3+.37)
        piece("Cap",(x,7.22,0),(.16,.57,.57),oxid,METAL,rz=math.pi/2,disc=True)
    piece("RoutePanel",(4.4,6.55,0),(7.85,.11,5.34),paint)
    for x in (2.8,5.92):
        for sign in (-1,1):
            piece("RouteMark",(x+sign*1.06,6.629,0),(.43,.05,3.92),trim)
            piece("RouteMark",(x,6.629,sign*1.82),(2.21,.05,.45),trim)
        if x>5:piece("RouteMark",(x,6.635,0),(2.27,.06,.41),trim)
    for i in range(16):
        piece("Rust",(rng.uniform(-9.1,8.9),6.63,rng.choice((-1,1))*rng.uniform(2.48,3.1)),(rng.uniform(.28,1.1),.04,.15),oxid,METAL,ry=rng.uniform(-.4,.4))
    # Vegetation breaks up the rectilinear pavement and frames the walk without occupying the lot.
    sites=[(-109,-31,1),(-56,-32,.80),(-86,-15,.66),(-102,-10,.74),(-94.5,-63,.9),(-112,-77,1),(-94,-116,.83),(-93,-142,.7)]
    counts=[]
    for j,(bx,bz,k) in enumerate(sites):
        heading=rng.random()*6
        model=group(root_model,"Rowan%02d"%j)
        piece("Soil",(0,.176,0),(.04,k*4.4,k*4.4),"4f4336",GRASS,rz=math.pi/2,disc=True,alpha=.23)
        wood="594135"
        piece("Bark",(0,2.8*k,0),(.81*k,5.6*k,.78*k),wood,WOOD,solid=True)
        piece("BarkLight",(.05,2.4*k,.35*k),(.33*k,4.68*k,.13*k),"806145",WOOD)
        for sign in (-1,1):
            piece("Branch",(sign*1.04*k,4.84*k,0),(.43*k,3.42*k,.39*k),wood,WOOD,rz=-sign*.72)
            piece("Root",(sign*.58*k,.39,0),(1.49*k,.55,.58*k),wood,WOOD,rz=-sign*.3)
        for n,(x,y,z,d) in enumerate([(-2,6.8,0,4.6),(1.7,7.8,.8,5.4),(.7,7,-2.1,4.3),(-.3,9.35,-.2,4.4)]):
            q=rng.uniform(-.32,.32)
            palette=("485a33","778537","acb343") if j in (1,4,7) else ("214737","487147","688447") if j in (2,5) else ("814d26","b36128","df942f")
            piece("Bough",(x*k,(y-.7)*k,z*k),(1.05*k,d*k*.88,d*k*.88),palette[0],GRASS,rz=math.pi/2,disc=True)
            for layer,sz in enumerate((1,.95,.76)):
                piece("Foliage",((x+q*layer)*k,(y+layer*.71)*k,z*k),(d*k*sz,1.57*k,d*k*sz*.89),
                      palette[layer],GRASS,rz=q*.56,ry=n*.64+layer*.2,rx=.13*math.sin(n))
        for i in range(7):
            a=rng.random()*6.283
            r=rng.uniform(1,3.7)*k
            piece("LeafLitter",(math.sin(a)*r,.254,math.cos(a)*r),(rng.uniform(.28,.77),.045,.32),rng.choice(palette),PAINT,ry=a)
        counts.append(len(model)-1)
    # Faded charging bays, flush with the ground. No interaction or physical blocker in the build area.
    model=group(root_model,"MaintenanceYard")
    bx,bz,heading=-68,-52,0
    for i in range(4):
        for j in range(3):
            if (i,j) in [(3,0),(3,2)]:continue
            tile=rng.choice(["827d6b","877f70","75776b","898679"])
            piece("Bed",((i-1.5)*7.9,.008,(j-1)*7.8),(7.84,.12,7.74),tile,816)
    for x in (-14,-7,0,7):
        for z in (-7.5,7.5):
            piece("Paint",(x,.085,z),(.19,.025,5.7),"d0b574")
            piece("Stop",(x+1.27,.086,z+(-2.7 if z<0 else 2.7)),(2.72,.026,.23),"d0b574")
    # Salvage workshop floor pictogram. Two sockets, overhead antenna and linked conveyor.
    for x in (-8.2,5.9):
        piece("Bay",(x,.089,0),(.052,6.65,6.65),"355b56",PAINT,rz=math.pi/2,disc=True)
        piece("Visor",(x,.13,0),(3.44,.046,2.3),"c7bb88")
        for side in (-1,1):
            piece("Ear",(x+side*2.12,.135,0),(.46,.045,1.16),"c7bb88")
            piece("Sensor",(x+side*.75,.166,0),(.58,.047,.68),"355b56")
        piece("Spring",(x,.144,-1.66),(.23,.055,1.08),"c7bb88")
        piece("Beacon",(x,.15,-2.26),(.67,.05,.46),brass)
    for i in range(3):
        for j in (-1,1):
            piece("Chevron",(-3.05+1.95*i,.123,j*.47),(1.52,.06,.26),"cfb268",ry=j*.67)
    for i in range(13):
        piece("Scuff",(rng.uniform(-14,7),.19,rng.uniform(-9,9)),(rng.uniform(.8,2.6),.026,rng.uniform(.07,.25)),
              rng.choice(["574c3d","645c4d"]),ry=rng.random()*.28,alpha=.42)
    # Short, irregular grass fringe. Keep the sight line to the supply and every entrance open.
    for x,z in [(-51,-42),(-50,-47),(-49,-57),(-62,-65),(-83,-67),(-87,-54),(-88,-48),(-93,-53),(-91,-13),(-73,-14),(-69,-11),(-57,-17),(-86,-70),(-94,-83)]:
        piece("Moss",(x-bx,.111,z-bz),(.12,2.4,2.4),"777739",GRASS,rz=math.pi/2,disc=True)
        for i in range(5):
            spread=rng.uniform(.45,1.25)
            phi=i*math.pi*.4
            piece("Rush",(x-bx+math.sin(phi)*.63,spread*.42,z-bz+math.cos(phi)*.63),
                  (.26,spread,.42),rng.choice(["879443","99a747","606a32","aec155"]),PAINT,ry=phi,rx=.64)
    return {"root":root_model.get("referent"),"objects":seq,"solids":len(sites)+1,"trees":counts,"hash":sha256(ET.tostring(root_model)).hexdigest()}
