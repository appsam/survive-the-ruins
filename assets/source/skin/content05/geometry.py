"""Geometry shared by editable Blender originals, engine fallback Parts and atlas renders."""
import math
import json
from dataclasses import dataclass
from design import ROOT, THEMES, wardrobe, enemy, player, robot
from equipment import facility, goods

@dataclass
class Asset:
    key: str
    pieces: list
    family: str
    animated: bool = False

def designs():
    result=[]
    for row in json.loads((ROOT/"docs/spec/data/content.json").read_text())["definitions"]:
        group,digits=row["id"].split("-")
        n=int(digits)
        if group=="FAC": parts=facility(n)
        elif group=="BOT": parts=robot(n)
        else: parts=goods(group,n)
        result.append(Asset(row["id"],parts,group,group=="BOT"))
    for theme in THEMES:
        result.append(Asset(theme,player(theme),"PLAYER",True))
        for n in range(1,7):
            key=f"BOT-{n:02}"
            result.append(Asset(key+"_"+theme,robot(n)+wardrobe(theme,True),"BOT",True))
    rules=json.loads((ROOT/"docs/spec/data/rules.json").read_text())
    for row in rules["enemies"]+rules["bosses"]:
        key=row["id"]
        result.append(Asset(key,enemy(key.removeprefix("ENEMY-")),"ENEMY",True))
    return result

def rotate(pt,angles):
    x,y,z=pt
    a,b,c=(math.radians(value) for value in angles)
    y,z=y*math.cos(a)-z*math.sin(a),y*math.sin(a)+z*math.cos(a)
    x,z=x*math.cos(b)+z*math.sin(b),-x*math.sin(b)+z*math.cos(b)
    return (x*math.cos(c)-y*math.sin(c),x*math.sin(c)+y*math.cos(c),z)

def poly(piece):
    form=piece.form
    if form in ("chamfer","round","orb"):
        count=8 if form!="round" else 10
        rings={"chamfer":[(-.5,.76),(-.35,1),(.35,1),(.5,.76)],
               "round":[(-.5,1),(.5,1)],
               "orb":[(-.5,.27),(-.2,.94),(.17,1),(.5,.33)]}[form]
        vertices=[(math.cos((j+.5)*2*math.pi/count)*s*.5,y,math.sin((j+.5)*2*math.pi/count)*s*.5)
                  for y,s in rings for j in range(count)]
        faces=[tuple(range(count)),tuple(reversed(range(len(vertices)-count,len(vertices))))]
        for ring in range(len(rings)-1):
            base=ring*count
            for j in range(count):
                k=(j+1)%count
                faces.append((base+j,base+j+count,base+k+count,base+k))
    else:
        vertices=[(-.5,-.5,-.5),(.5,-.5,-.5),(.5,-.5,.5),(-.5,-.5,.5),
                  (-.5,.5,-.5),(.5,.5,-.5),(.5,.5,.5),(-.5,.5,.5)]
        if form=="blade":
            vertices[5]=(-.23,.5,-.28);vertices[6]=(-.23,.5,.28)
        faces=[(0,1,2,3),(4,7,6,5),(0,4,5,1),(1,5,6,2),(2,6,7,3),(3,7,4,0)]
    result=[]
    for point in vertices:
        local=rotate(tuple(a*b for a,b in zip(point,piece.size)),piece.rot)
        result.append(tuple(a+b for a,b in zip(local,piece.pos)))
    return result,faces

def joints(asset):
    # Named attachment landmarks are evaluated in bind space, independent of displayed world position.
    if not asset.animated:return {}
    def landmark(j,fallback):
        options=[p for p in asset.pieces if p.joint==j]
        if not options:return fallback
        obj=max(options,key=lambda p:p.size[0]*p.size[1]*p.size[2])
        x,y,z=obj.pos
        return (x,y+(obj.size[1]*.28 if j!="Head" else -.35),z)
    return {j:landmark(j,p) for j,p in {"Body":(0,2,0),"Head":(0,3,0),"Left":(-1,1,0),"Right":(1,1,0),
                                        "ArmL":(-1.2,2,0),"ArmR":(1.2,2,0)}.items()}
