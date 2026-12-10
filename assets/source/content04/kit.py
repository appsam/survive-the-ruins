"""Original modular silhouettes. Coordinates in studs, Y up, fronts toward +Z."""
from math import atan, degrees, hypot

PALETTE = {
    "chalk": "C7BEA7", "plaster": "AA9F88", "soot": "323C40", "slate": "455C61",
    "oxide": "AD6449", "brick": "835144", "iron": "627579", "glass": "88ACAB",
    "wood": "9C7857", "pine": "526F63", "moss": "78907A", "signal": "D7A353",
    "lamp": "C1E3CD", "skin": "829480", "fabric": "585D6B", "rubber": "454344",
}
KIT = {}
def model(name):
    parts = KIT[name] = []
    def add(label, pos, size, color, rotation=(0, 0, 0), solid=False):
        parts.append((label, pos, size, color, rotation, solid))
    return add

def building(kind, w, d):
    add = model(kind)
    house = kind == "HOUSE"
    high = 7.8 if house else 10
    color = {"HOUSE":"plaster","REPAIR_SHOP":"slate","WAREHOUSE":"iron","GROCERY":"plaster",
             "MEDICAL":"chalk","POLICE":"slate"}[kind]
    door = 15 if house else 16
    wing = (w - door) / 2
    add("Floor",(0,-.13,0),(w,.3,d),"chalk",solid=True)
    for side in (-1,1):
        add("SideWall",(side*(w-1)/2, high/2,0),(1,high,d),color,solid=True)
        add("FrontPier",(side*(wing+door)/2,high/2,d/2-.5),(wing,high,1),color,solid=True)
        add("WindowRecess",(side*(wing+door)/2,4.5,d/2+.03),(wing*.7,2.8,.2),"soot")
        add("WindowGlaze",(side*(wing+door)/2,4.55,d/2+.15),(wing*.58,2.2,.15),"glass")
        add("Sill",(side*(wing+door)/2,3.05,d/2+.2),(wing*.79,.35,.7),"chalk")
        add("WindowMullion",(side*(wing+door)/2,4.6,d/2+.32),(.3,2.4,.14),"slate")
        add("Corner",(side*(w/2-.45),high/2,d/2-.6),(1.3,high,1.5),"brick")
        add("Doorjamb",(side*(door/2+.2),high/2,d/2),(.55,high,1.1),"wood" if house else "iron")
        for n in range(4):
            add("ExposedBrick",(side*(w/2-1.15-n%2*1.3),1.1+(n//2)*.6,d/2+.03),(1.15,.45,.15),"brick")
    add("RearWall",(0,high/2,-d/2+.5),(w,high,1),color,solid=True)
    add("Lintel",(0,high-.3,d/2-.5),(door,.6,1),"wood",solid=True)
    if house:
        pitch = degrees(atan(3.8/(d/2+1)))
        for side in (-1,1):
            add("RoofSheet",(0,high+2,side*(d/2+1)/2),(w+2,.55,hypot(d/2+1,3.8)),"oxide", (side*pitch,0,0))
            for x in range(-14,16,4):
                add("RoofSeam",(x,high+2.3,side*(d/2+1)/2),(.15,.14,hypot(d/2+1,3.8)),"brick",(side*pitch,0,0))
        add("RoofRidge",(0,high+4.05,0),(w+2,.4,.85),"brick")
        add("RoofChimney",(-8,high+3,-4),(2.4,4.8,2.6),"brick")
        add("RoofChimneyCap",(-8,high+5.5,-4),(3,.5,3.1),"chalk")
        for x,z,width in ((8,6,4.8),(-12,-9,3.8),(11,9,2.5)):
            side=1 if z>0 else -1
            add("RoofPatch",(x,high+4.34-abs(z)*3.8/(d/2+1),z),
                (width,.17,3.1),"iron",(side*pitch,0,0))
        add("BoardedWindow",(-10,4.4,d/2+.46),(6,.5,.22),"wood",(0,0,-17))
        add("BoardedWindow",(-10,4.6,d/2+.51),(5,.38,.18),"wood",(0,0,20))
    else:
        add("RoofDeck",(0,high+.2,0),(w+1,.5,d+1),"iron")
        add("RoofCornice",(0,high+.65,d/2),(w+1,1,1.1),color)
        if kind in ("WAREHOUSE","REPAIR_SHOP"):
            for x in (-w*.27,0,w*.27):
                add("RoofMonitor",(x,high+1.3,-d*.12),(7,2.2,d*.48),"slate")
                add("RoofLight",(x,high+2.7,-d*.12),(7.8,.65,d*.5),"glass",(0,0,7))
        else:
            for x in (-3,3):
                add("RoofVent",(x,high+1.1,-d*.25),(4,1.5,3),"soot")
        sign = {"MEDICAL":"chalk","GROCERY":"moss","POLICE":"glass","REPAIR_SHOP":"signal","WAREHOUSE":"oxide"}[kind]
        add("Canopy",(0,high-.6,d/2+1),(door+4,.45,3.4),sign,(-7,0,0))
        add("Fascia",(0,high+.8,d/2+.8),(door+4,2,1),"soot")
        for i in range({"MEDICAL":1,"GROCERY":3,"POLICE":2,"REPAIR_SHOP":4,"WAREHOUSE":5}[kind]):
            add("BayMark",(-door/2+2+i*1.7,high+.8,d/2+1.4),(.75,1.45,.18),sign,(0,0,-20))
        for x in (-w*.37,w*.37):
            add("RoofDuct",(x,high+1,-d*.34),(3.3,1.8,4.8),"slate")
            for n in range(4):
                add("RoofLouvre",(x,high+2,-d*.34+n-.9),(2.6,.19,.28),"soot")
        for x in range(-int(w/2)+3,int(w/2),5):
            add("RoofFlashing",(x,high+.55,d*.34),(.18,.16,d*.25),"slate")
        for z in (-d*.3,0,d*.3):
            add("Column",(w/2,high/2,z),(1.25,high,1.15),"brick")
    for n in range(5):
        add("Watermark",(w/2+.035,high*.67-n*.32,-d*.3+n*.7),
            (.1,2+n*.63,.38),"iron" if not house else "wood")
    for x in (-w*.34,w*.33):
        add("InteriorShelf",(x,1.5,-d/2+2.1),(5,3,2.5),"wood",solid=True)
        add("ShelfBins",(x-.7,3.3,-d/2+2.1),(2.4,.7,1.8),"slate")

for kind,w,d in (("HOUSE",32,24),("GROCERY",40,32),("REPAIR_SHOP",56,40),
                  ("WAREHOUSE",56,40),("MEDICAL",40,32),("POLICE",40,32)):
    building(kind,w,d)

def bench(name, furniture=False):
    p=model(name)
    for x in (-2,2):
        for z in (-.85,.85):
            p("Leg",(x,1.3,z),(.4,2.6,.4),"iron")
    p("Top",(0,2.8,0),(5.2,.5,2.6),"wood",solid=True)
    if furniture:
        p("Back",(0,3.65,-1),(5.2,1.25,.35),"moss")
        p("Cushion",(0,3.15,.2),(4.9,.3,1.7),"pine")
    else:
        p("Pegboard",(0,4.1,-1.05),(4.9,2.1,.28),"slate")
        for i in range(4): p("Peg",(-1.6+i,4.2,-.85),(.25,.85,.2),"chalk")
        p("Vice",(1.4,3.35,.2),(1.25,.7,1),"oxide")
bench("FURNITURE",True)
bench("WORKBENCH")
p=model("STORAGE")
p("Shell",(0,1.6,0),(4.8,3.2,3),"slate",solid=True)
p("Lid",(0,3.35,0),(5.1,.4,3.2),"iron")
for x in (-1.7,1.7): p("Latch",(x,2.9,1.55),(.5,1,.3),"signal")
p=model("BARRICADE")
for x in (-2.3,2.3):
    p("Foot",(x,.25,0),(1,.5,3),"rubber",solid=True)
    p("Post",(x,1.7,0),(.55,3.2,.65),"iron")
for y in (1.5,2.9):
    p("Beam",(0,y,0),(6,.85,.55),"signal",solid=True)
    for x in (-2,0,2): p("Stripe",(x,y,.31),(.6,.73,.1),"soot",(0,0,-24))
p=model("WOOD")
p("Trunk",(0,2.8,0),(1.65,5.6,1.5),"wood",solid=True)
for i,(x,y,z,s) in enumerate(((-1.3,6,0,4.3),(1.35,6.7,.2,4.6),(-.3,8.7,-.4,4.2))):
    p("Crown",(x,y,z),(s,s*.83,s*.8),"moss" if i==2 else "pine",(12,i*29,18))
for name,colors in (("STONE",("iron","plaster")),("ORE",("slate","glass")),("SCRAP",("oxide","iron"))):
    p=model(name)
    p("Base",(0,.85,0),(4,1.7,3),"slate",(0,12,0),True)
    for i,(x,z) in enumerate(((-1.1,.5),(.6,-.7),(1.3,.7))):
        p("Seam",(x,1.7+i*.16,z),(1.6,2.5-i*.3,1.35),colors[i%2],(11,i*24,i*16-19))
p=model("WALKER")
for side in (-1,1):
    p("Boot",(side*.68,.48,.12),(1,.95,1.5),"rubber")
    p("Leg",(side*.63,1.62,0),(.92,1.8,.92),"slate",(side*8,0,side*4))
    p("Sleeve",(side*1.38,3.48,.18),(.83,1.48,1.1),"fabric",(-20,0,side*18))
    p("Forearm",(side*1.68,2.83,.81),(.65,.7,1.28),"skin",(-16,0,side*8))
p("Coat",(0,3.55,-.05),(2.05,2.42,1.4),"fabric",(-12,0,-5))
p("Scarf",(0,4.48,.2),(1.8,.52,1.53),"oxide",(-10,0,-5))
p("Head",(-.18,5.25,.47),(1.38,1.42,1.26),"skin",(-11,0,-12))
p("Brow",(-.18,5.53,1.08),(1.36,.23,.24),"pine",(0,0,-10))
p=model("WORKER")
for side in (-1,1):
    p("Tread",(side*1.5,.76,0),(.92,1.5,3.35),"rubber")
    for z in (-1,0,1): p("Hub",(side*1.99,.7,z),(.14,.65,.72),"iron")
p("Chassis",(0,1.6,0),(3.4,1.3,3.1),"signal")
p("Cab",(0,2.65,-.25),(2.55,1.5,1.9),"oxide")
p("Faceplate",(0,2.85,.79),(2.13,.75,.28),"soot")
for x in (-.52,.52): p("Optic",(x,2.87,.96),(.6,.36,.14),"lamp")
p("Mast",(-.83,3.8,-.7),(.18,1.4,.18),"iron")
p("Beacon",(-.83,4.5,-.7),(.45,.4,.45),"lamp")
p=model("SALVAGE_PIPE")
p("Shaft",(0,1.5,0),(.4,3,.4),"iron",(0,0,-8))
p("WrappedGrip",(-.13,.62,0),(.55,1.15,.53),"wood",(0,0,-8))
p("Elbow",(.41,3,0),(.86,.62,.57),"oxide")
p("Socket",(.78,2.84,0),(.41,.64,.52),"slate")
p=model("LAMP")
p("Foot",(0,.2,0),(2,.4,2),"iron",solid=True)
p("Post",(0,3.3,0),(.48,6.4,.48),"slate",solid=True)
p("Housing",(0,6.5,.55),(1.3,.55,2),"signal")
p("Lens",(0,6.13,.9),(.95,.22,1.15),"lamp")
