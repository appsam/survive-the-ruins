"""Field equipment and district inhabitants. Unit = stud; Y up and +Z forward."""
from dataclasses import dataclass, replace
from pathlib import Path
import json
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(ROOT / "assets/source/content04"))
from kit import KIT, PALETTE

COLORS = {**PALETTE, "fog": "A1BAAD", "mint":"8AD8CA", "gold":"C29353", "ink":"2D3548",
          "cream":"E2D4AF", "red":"B55F52", "teal":"447F78", "berry":"A86679", "bone":"D5C5A1"}
JOINTS = ("Body","Head","Left","Right","ArmL","ArmR")
THEMES = ("THEME-01","THEME-02","THEME-03")


@dataclass(frozen=True)
class Piece:
    label: str
    pos: tuple
    size: tuple
    color: str
    joint: str = "Body"
    rot: tuple = (0,0,0)
    form: str = "box"


def part(label,x,y,z,w,h,d,color,joint="Body",rot=(0,0,0),form="box"):
    return Piece(label,(x,y,z),(w,h,d),color,joint,rot,form)


def legacy(key):
    pieces=[]
    for label,pos,size,color,rot,_ in KIT[key]:
        joint="Body"
        if label in ("Head","Brow","Cab","Faceplate","Optic","Mast","Beacon"):
            joint="Head"
        elif label in ("Boot","Tread","Hub","Leg"):
            joint="Left" if pos[0]<0 else "Right"
        elif label in ("Sleeve","Forearm"):
            joint="ArmL" if pos[0]<0 else "ArmR"
        pieces.append(Piece(label,pos,size,color,joint,rot))
    return pieces


def scaled(parts,scale):
    def resize(x):
        return tuple(a*b for a,b in zip(x,scale))
    return [Piece(p.label,resize(p.pos),resize(p.size),p.color,p.joint,p.rot,p.form) for p in parts]


def wardrobe(theme,robot=False):
    # Three occupational silhouettes; optics, shoulder/asymmetric tool, waist and soles remain exposed.
    y = 2.9 if robot else 4.72
    width = 2.44 if robot else 1.55
    common=[]
    if theme=="THEME-01":
        common += [part("Rain hood",0,y+.43,-.14,width,1.02,1.52,"pine","Head",form="chamfer"),
                   part("Helmet brim",0,y+.47,.63,width+.24,.19,.7,"moss","Head"),
                   part("Survey lamp",-.42,y+.16,.71,.52,.36,.3,"lamp","Head")]
        for side in (-1,1):
            common.append(part("Split cape",side*.52,y-1.25,-.72,.98,1.55,.22,"pine","Body",(-11,0,side*6)))
    elif theme=="THEME-02":
        common += [part("Welding shield",0,y+.18,.58,width,1.12,.54,"oxide","Head",(8,0,0),"chamfer"),
                   part("Visor gasket",0,y+.29,.86,width*.83,.45,.09,"rubber","Head"),
                   part("Smoked lens",0,y+.31,.92,width*.65,.23,.07,"glass","Head"),
                   part("Shoulder guard",-1.02,y-1,0,1.1,.62,1.48,"signal","ArmL",(0,0,-14)),
                   part("Field pack",0,y-1.45,-1.02,1.32,1.62,.85,"slate","Body",form="chamfer"),
                   part("Cable spool",.53,y-1.4,-1.36,.56,.8,.65,"oxide","Body",form="round")]
    else:
        common += [part("Survey cowl",0,y+.3,-.2,width*1.1,1.05,1.42,"ink","Head",form="chamfer"),
                   part("Periscope",.65,y+.99,-.23,.24,1.04,.25,"gold","Head"),
                   part("Compass fin",-.83,y-.62,-.37,.29,.95,.89,"gold","Body",(0,0,20))]
        for side in (-1,1):
            common.append(part("Range lens",side*.37,y+.28,.64,.49,.49,.24,"gold","Head",form="round"))
            common.append(part("Glass",side*.37,y+.28,.8,.29,.29,.13,"mint","Head",form="round"))
            common.append(part("Coat tail",side*.68,y-2.3,-.62,.82,1.55,.23,"ink","Body",(-16,0,side*7)))
    return common


def player(theme):
    colors={"THEME-01":("pine","moss"),"THEME-02":("brick","oxide"),"THEME-03":("ink","slate")}
    coat,arm=colors[theme]
    pieces=[part("Field jacket",0,3.23,0,1.85,1.83,1.15,coat,form="chamfer"),
            part("Belt",0,2.48,.03,1.86,.28,1.21,"wood"),
            part("Buckle",0,2.48,.65,.46,.23,.14,"gold"),
            part("Face",0,4.55,.1,1.17,1.28,.99,"bone","Head",form="chamfer"),
            part("Neck scarf",0,4.12,.09,1.5,.31,1.17,arm,"Head")]
    for side,joint,limb in ((-1,"Left","ArmL"),(1,"Right","ArmR")):
        pieces += [part("Boot",side*.48,.34,.19,.81,.68,1.2,"rubber",joint,form="chamfer"),
                   part("Trouser",side*.47,1.48,-.02,.74,1.82,.79,"slate",joint),
                   part("Sleeve",side*1.2,3.36,0,.66,1.3,.78,arm,limb,(0,0,side*6)),
                   part("Glove",side*1.24,2.62,.07,.58,.66,.65,"wood",limb)]
    return pieces+wardrobe(theme)


def robot(number):
    dims=[(1,1,1),(1.25,1.06,1.27),(.95,1.18,.86),(1.04,1.24,.91),(1.45,1.2,1.42),(1.45,1.36,1.38)]
    parts=scaled(legacy("WORKER"),dims[number-1])
    shell=("signal","oxide","pine","slate","iron","ink")[number-1]
    parts=[replace(p,color=shell) if p.label=="Chassis" else p for p in parts]
    if number in (1,2,5):
        for side in (-1,1):
            joint="ArmL" if side<0 else "ArmR"
            if number==1:
                parts += [part("Grab arm",side*1.58,1.91,1.44,.43,.48,1.36,"oxide",joint,(-16,0,0)),
                          part("Gripper",side*1.39,1.63,2.11,.68,.3,.46,"iron",joint)]
            elif number==2:
                parts += [part("Lift arm",side*1.6,1.7,1.76,.44,1.27,1.64,"signal",joint,(-23,0,0)),
                          part("Bucket",side*.87,1.2,2.74,1.78,.86,1.04,"iron",joint,(-22,0,0))]
            else:
                parts += [part("Bore cradle",side*1.75,2.1,1.89,.77,.77,1.9,"oxide",joint),
                          part("Auger",side*1.75,1.89,3.02,.79,.79,1.05,"iron",joint,form="chamfer"),
                          part("Bore tip",side*1.75,1.8,3.72,.46,.46,.6,"chalk",joint,form="chamfer")]
    elif number==3:
        parts += [part("Guard shield",-1.76,2.13,1.21,1.16,2.15,.46,"slate","ArmL",(0,-12,-9),"chamfer"),
                  part("Ram",1.58,1.98,1.38,.77,.76,1.87,"oxide","ArmR",(-10,0,0))]
    elif number==4:
        parts += [part("Aim turret",0,4.04,-.34,2.18,.79,1.81,"slate","Head",form="chamfer"),
                  part("Projector",.48,4.1,1.14,.69,.54,2.29,"iron","ArmR"),
                  part("Spotter gimbal",-1.22,3.86,.57,.56,.71,.71,"iron","ArmL",form="chamfer"),
                  part("Spotter lens",-1.22,3.9,.98,.49,.43,.2,"mint","ArmL")]
    else:
        for side,joint in ((-1,"ArmL"),(1,"ArmR")):
            parts += [part("Bastion plate",side*1.96,2.43,1.05,1.27,2,1.29,"slate",joint,form="chamfer"),
                      part("Emitter",side*1.95,2.41,2.22,.8,.83,1.51,"iron",joint),
                      part("Amber strip",side*1.95,3.32,1.52,.77,.16,.39,"signal",joint)]
    return parts


def enemy(key):
    scale={"WALKER":(1,1,1),"RUNNER":(.75,1.05,.88),"BRUTE":(1.53,1.22,1.25),
           "SPITTER":(.91,1.07,1.23),"BREAKER":(1.23,1.15,1.06),
           "BOSS-A":(1.85,1.65,1.6),"BOSS-B":(1.7,1.78,1.55)}[key]
    parts=scaled(legacy("WALKER"),scale)
    clothes={"WALKER":"fabric","RUNNER":"brick","BRUTE":"wood","SPITTER":"pine","BREAKER":"slate",
             "BOSS-A":"oxide","BOSS-B":"ink"}[key]
    parts=[replace(p,color=clothes) if p.label in ("Coat","Sleeve") else p for p in parts]
    if key=="RUNNER":
        parts += [part("Runner hood",-.12,5.62,.38,1.18,1.25,1.35,"brick","Head",(-12,0,-6),"chamfer"),
                  part("Streamer",.66,3.4,-1.22,.32,.24,1.8,"oxide","Body",(-19,0,-6))]
    elif key=="BRUTE":
        for x in (-1.75,1.75): parts.append(part("Mantle",x,4.96,.16,1.65,1.14,1.7,"wood","ArmL" if x<0 else "ArmR",form="chamfer"))
    elif key=="SPITTER":
        parts += [part("Breather sac",0,4.12,-1.21,1.77,1.8,1.48,"moss","Body",form="orb"),
                  part("Muzzle mask",-.16,5.33,1.39,1.25,.68,.66,"pine","Head",form="chamfer")]
    elif key=="BREAKER":
        parts += [part("Breach block",1.98,3.39,1.26,1.49,1.54,1.48,"iron","ArmR",(0,0,-8),"chamfer"),
                  part("Shoulder pad",1.66,4.44,.23,1.55,.83,1.68,"oxide","ArmR")]
    elif key.startswith("BOSS"):
        for x in (-2.75,2.75):
            joint="ArmL" if x<0 else "ArmR"
            parts.append(part("Pauldron",x,6.55,.15,2.28,1.65,2.58,"signal" if key=="BOSS-A" else "ink",joint,(0,0,x*4),"chamfer"))
        if key=="BOSS-A":
            parts += [part("Borer",-3,4.5,2.1,1.6,1.64,2.4,"oxide","ArmL",(-16,0,0),"chamfer"),
                      part("Drill tip",-3,4.14,3.51,1.13,1.12,1.25,"iron","ArmL",(-16,0,0),"chamfer"),
                      part("Mining light",-.28,9.52,1.4,.98,.65,.55,"lamp","Head")]
        else:
            parts += [part("Command crest",-.24,10.35,.21,.57,1.7,2.31,"red","Head",(0,0,-6)),
                      part("Range visor",-.27,9.45,1.78,2.17,.49,.34,"mint","Head"),
                      part("Impact gauntlet",3.02,5.27,1.11,2.01,2.15,2.37,"gold","ArmR",form="chamfer")]
    return parts
