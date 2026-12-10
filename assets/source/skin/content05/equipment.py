"""Small readable profiles for canonical loot, tools and facilities."""
from design import part as p, legacy


def hand(id, n):
    if id=="BOSS" and n<3:
        return [p("Core",0,.72,0,1.3,1.5,1.3,"slate",form="chamfer"),
                p("Window",0,.8,.66,.7,.65,.13,"mint" if n==1 else "signal"),
                p("Cap",0,1.59,0,.84,.26,.84,"gold",form="round")]
    if id=="MELEE" and n==2: return legacy("SALVAGE_PIPE")
    wood=id in ("MELEE","TOOL") and n<5
    handle=[p("Grip",0,.66,0,.38,1.32,.38,"wood" if wood else "rubber",form="round"),
            p("Shank",0,1.83,0,.28,1.52,.29,"wood" if wood else "iron",form="round")]
    motif=(
        {1:"axe",2:"axe",3:"pick",4:"pick",5:"mallet",6:"pry",7:"wrench",8:"driver"} if id=="TOOL" else
        {1:"staff",2:"pipe",3:"bat",4:"cleaver",5:"knife",6:"cleaver",7:"bat",8:"spear",9:"mallet",10:"coil"} if id=="MELEE" else
        {3:"auger",4:"mallet"}
    )[n]
    size=1.25 if n in (4,6,9) else 1
    if motif=="axe": handle+= [p("Poll",0,2.55,0,.62,.52,.54,"iron"),p("Edge",.46,2.39,0,.83,.87,.29,"slate" if n==1 else "iron",rot=(0,0,-12),form="chamfer")]
    elif motif in ("pick","pry"): handle += [p("Beak",.38,2.46,0,1.25 if motif=="pick" else .65,.28,.3,"iron",rot=(0,0,-16)),p("Tip",.91 if motif=="pick" else .59,2.24,0,.26,.58,.28,"chalk",rot=(0,0,-24))]
    elif motif=="mallet": handle += [p("Head",0,2.61,0,1.43*size,.71*size,.65*size,"oxide" if id=="BOSS" else "iron",form="chamfer"),p("Collar",0,2.3,0,.48,.5,.59,"signal")]
    elif motif in ("cleaver","knife","spear"):
        width={"cleaver":.69,"knife":.39,"spear":.46}[motif]
        height=1.7 if motif!="knife" else .95
        handle=handle[:1] if motif!="spear" else handle
        neck=1.38 if motif!="spear" else 2.6
        handle.extend([p("Hilt",0,neck,0,.66,.14,.36,"wood"),p("Blade",width*.13,neck+height/2,0,width*size,height,.16,"iron",form="blade")])
    elif motif=="wrench":
        for side in (-1,1): handle.append(p("Jaw",side*.25,2.71,0,.27,.69,.37,"iron",rot=(0,0,-side*19)))
    elif motif in ("auger","driver","coil"):
        handle.append(p("Motor",0,1.83,0,.72,.93,.81,"oxide",form="chamfer"))
        for i in range(3):handle.append(p("Bit",0,2.45+i*.25,0,.5-i*.09,.2,.5-i*.09,"iron" if motif!="coil" else "mint",form="round"))
    elif motif in ("bat","staff"):handle.append(p("Tip",0,2.69,0,.52 if motif=="bat" else .34,1.67,.48,"wood" if n<4 else "iron",form="round"))
    return handle


def launcher(n):
    if n<3:
        pts=[p("Grip",0,1,0,.33,1.1,.33,"wood")]
        horizontal=n==2
        for side in (-1,1):
            pts.append(p("Limb",side*.68 if horizontal else .26,1 if horizontal else 1+side*.93,.08,
                         1.2 if horizontal else .2,.23 if horizontal else 1.2,.25,"wood",rot=(0,side*12 if horizontal else 0,0 if horizontal else side*18)))
        if horizontal: pts.append(p("Rail",0,1.11,.1,.38,.36,1.95,"iron"))
        return pts
    lengths=(1.45,1.55,1.95,2.67,2.63,2.85,3.5)
    l=lengths[n-3]
    parts=[p("Grip",-.18,.49,-.02,.48,.89,.39,"wood" if n in (4,6,9) else "rubber",rot=(0,0,-16)),
           p("Casing",0,.99,0,l*.58,.55,.54,"slate",form="chamfer"),
           p("Front",l*.46,1.09,0,l*.54,.28,.33,"iron")]
    if n==4: parts.append(p("Drum",0,1,.12,.63,.52,.45,"iron",form="chamfer"))
    if n>=5:
        parts.extend([p("Butt",-l*.47,.91,-.01,.96,.47,.49,"wood" if n==6 else "rubber",form="chamfer"),
                      p("Housing",.23,.63,0,.46,.55 if n!=6 else .28,.37,"iron")])
    if n in (8,9):parts.append(p("Sight",.04,1.43,0,.72 if n==9 else .28,.25,.3,"ink"))
    return parts


def goods(group,n):
    if group in ("TOOL","MELEE","BOSS"): return hand(group,n)
    if group=="RANGED": return launcher(n)
    if group=="AMMO":
        if n<=2:return [p("Stalk",x,.91,.1, .13,1.75 if n==1 else 1.13,.13,"wood") for x in (-.25,.04,.31)]+[
            p("Feather",x,.31,.1,.23,.41,.24,"chalk" if n==1 else "oxide",form="blade") for x in (-.25,.04,.31)]
        return [p("Bundle",0,.63,0,.95,.39,.63,("wood","slate","oxide","pine")[n-3])] + [
            p("Round",x,.68,0,.23,1.6 if n<3 else .69+.06*n,.25,"iron" if n<3 else "gold",form="round")
            for x in (-.34,0,.34)]
    if group=="FOOD":
        colors=["mint","brick","wood","signal","red","oxide","bone","brick","gold","cream","pine","chalk","berry","oxide","moss","slate"]
        c=colors[n-1]
        if n in (5,6,7,8,9): return [p("Food",0,.6,0,1.24,.98,1,"red" if n==5 else c,form="orb" if n in (5,6,7) else "chamfer"),
                                       p("Detail",.14,1.08,0,.15,.31,.18,"wood") if n==5 else p("Cut",.05,.77,.45,.78,.12,.15,"cream")]
        if n in (13,14,15):return [p("Can",0,.74,0,.91,1.38,.91,c,form="round"),p("Lid",0,1.46,0,.96,.11,.96,"iron",form="round"),p("Label",0,.73,.45,.57,.48,.1,"cream")]
        return [p("Parcel",0,.54,0,1.35,1.05 if n%3==0 else .72,.64,c,form="chamfer"),
                p("Paper band",.17,.55,0,.36,1.08 if n%3==0 else .75,.69,"cream")]
    if group=="MED":
        if n in (1,2,4):
            return [p("Roll",0,.67,0,.86,1.16,.86,"chalk",form="round"),
                    p("Band",0,.74,0,.9,.29,.9,"teal",form="round"),
                    p("Dispenser",.12,1.36,0,.62,.26,.44,"slate") if n==4 else p("Pad",0,.35,.42,.48,.42,.28,"cream")]
        return [p("Kit",0,.72,0,1.51,1.13,.69,"teal" if n==6 else "oxide",form="chamfer"),
                p("Vertical",0,.71,.37,.18,.66,.08,"cream"),p("Horizontal",0,.71,.39,.62,.19,.08,"cream")]
    if group in ("ARMOR","BAG","SHOE"):
        if group=="SHOE":
            return [p("Sole",0,.15,.08,.93,.27,1.62,"rubber"),p("Upper",0,.47,.03,.86,.51,1.38,"wood" if n%2 else "slate",form="chamfer"),
                    p("Cuff",0,.7,-.38,.83,.29+n*.07,.7,"iron" if n>3 else "fabric")]
        size=1+n*.09
        c=("pine","wood","slate","ink")[(n-1)%4]
        parts=[p("Shell",0,.83*size,0,1.48*size,1.62*size,.71*size,c,form="chamfer"),
               p("Pocket",0,.69*size,.42*size,1.19*size,.68*size,.24,"wood" if group=="BAG" else "iron")]
        for x in (-.48,.48): parts.append(p("Strap",x*size,1.49*size,.12,.23,.75,.65,"rubber"))
        if group=="ARMOR":
            if n>2:
                for x in (-.34,.34):
                    parts.append(p("Lamella",x,.96,.58*size,.56,.78,.16,"iron" if n<6 else "ink",rot=(0,0,x*19)))
            if n>=6:
                for x in (-1.02,1.02):parts.append(p("Shoulder",x,1.65,.06,.61,.47,.93,"iron",form="chamfer"))
        else:
            for i in range(n):
                parts.append(p("Pouch",(-.55+i*.54)*size,.44,.59*size,.44,.52,.3,"wood",form="chamfer"))
        return parts
    if group=="FUEL":return [p("Can",0,.74,0,1.34,1.43,.67,"oxide",form="chamfer"),p("Handle",.14,1.51,0,.69,.22,.29,"rubber"),p("Cap",-.44,1.49,0,.32,.19,.36,"iron",form="round")]
    if group=="MAT":
        c={1:"wood",2:"iron",3:"slate",4:"soot",5:"oxide",6:"bone",7:"wood",8:"rubber",9:"chalk",10:"glass",12:"cream"}[n]
        if n in (2,4,5,10):return [p("Shard",-.18,.47,0,1,.84,.87,c,rot=(12,24,8),form="orb"),p("Flake",.45,.38,.12,.64,.55,.65,c,rot=(9,55,17),form="orb")]
        if n==1:return [p("Timber",x,.39+i*.14,0,.48,.53,1.76,"wood",rot=(0,i*12-9,0),form="chamfer") for i,x in enumerate((-.32,.18))]
        if n==12:return [p("Flask",0,.68,0,.71,1.11,.6,c,form="chamfer"),p("Nozzle",0,1.36,0,.34,.41,.34,"oxide",form="round")]
        return [p("Fold",0,.28+i*.14,0,1.41,.17,1.03,c,rot=(0,i*13,0)) for i in range(3)]
    if group=="PRC":
        c={1:"wood",2:"iron",4:"slate",5:"wood",6:"iron",8:"rubber",10:"glass"}[n]
        if n in (5,8):return [p("Winding",0,.38+i*.17,0,1.16,.21,1.16,c,form="round") for i in range(3)]+[p("Spool hole",0,.84,0,.46,.05,.46,"soot",form="round")]
        if n==6:return [p("Rail",x,.37,0,.22,.39,1.44,c) for x in (-.56,.56)]+[p("Brace",0,.37,z,1.22,.39,.22,c) for z in (-.63,.63)]
        return [p("Stack",0,.25+i*.21,0,1.56,.18,.97,c,rot=(0,i*8,0)) for i in range(3)]
    if group=="MEC":
        if n in (3,5,9):
            pts=[p("Hub",0,.41,0,1.14,.62,1.14,"rubber" if n==9 else "iron",form="round"),
                 p("Axle",0,.77,0,.52,.16,.52,"soot",form="round")]
            if n==3:
                for angle in (0,45,90,135):pts.append(p("Teeth",0,.4,0,1.48,.37,.31,"iron",rot=(0,angle,0)))
            return pts
        if n==6:return [p("Motor case",0,.66,0,1.23,1.02,1.36,"teal",form="chamfer"),p("Shaft",0,.68,.84,.36,.36,.5,"iron")]
        if n==7:return [p("Gearbox",0,.64,0,1.32,1.05,.91,"oxide",form="chamfer"),p("Mount",-.52,.32,.45,.57,.38,.54,"iron")]
        if n==8:return [p("Cylinder",0,.62,0,.64,1.19,.68,"signal",rot=(0,0,28),form="round"),p("Piston",-.36,1.29,0,.31,.79,.31,"iron",rot=(0,0,28),form="round")]
        if n==11:return [p("Case",0,.42,0,1.41,.57,1.02,"wood")]+[p("Component",x,.79,0,.23,.49,.24,"gold",form="round") for x in (-.4,0,.4)]
        return [p("Machining",0,.51,0,1.22,.74,.9,"slate",form="chamfer"),
                p("Axle",.32,.86,0,.53,.56,.53,"iron",form="round"),
                p("Service plug",-.37,.88,.12,.27,.25,.27,"signal")]
    if group=="ELE":
        if n==1:return [p("Spool",0,.51,0,.82,.87,.82,"oxide",form="round"),p("Plate",0,.95,0,1.2,.15,1.2,"wood",form="round"),p("Wire end",.52,.13,.06,.82,.1,.13,"oxide")]
        if n in (3,9):
            count=2 if n==3 else 3
            return [p("Cell",(i-(count-1)/2)*.54,.77,0,.56,1.33,.56,"teal" if n==3 else "ink",form="round") for i in range(count)]+[p("Bus bar",0,1.45,0,count*.53,.12,.32,"gold")]
        if n==4:return [p("Housing",0,.59,0,1.21,.85,.72,"slate",form="chamfer"),p("Optics",0,.67,.42,.68,.62,.3,"mint",form="chamfer")]
        if n==6:return [p("Module",0,.62,0,1.33,1.01,.88,"slate",form="chamfer")]+[p("Heat fin",x,1.2,0,.13,.16,.76,"iron") for x in (-.48,-.16,.16,.48)]
        return [p("Board",0,.27,0,1.39,.31,.97,"teal"),p("Core",-.1,.52,-.04,.65,.27+n*.035,.55,"rubber",form="chamfer"),
                p("Contact",.47,.51,.09,.23,.24,.66,"gold"),p("Cell",-.39,.52,.24,.25,.21,.32,"mint")]
    raise ValueError((group,n))


def facility(n):
    if n<=5:
        pts=legacy("WORKBENCH")
        if n>=2:
            pts+=[p("Machine",-1.1,3.42,0,1.47,.92,1.41,"teal" if n==4 else "slate",form="chamfer"),
                  p("Instrument",-1.14,4.04,.12,.52,.43,.72,"mint" if n==4 else "iron")]
        if n in (3,5): pts += [p("Lift",1.16,4,-.64,.36,2,.37,"signal"),p("Boom",.69,4.92,-.61,1.34,.32,.37,"iron")]
        return pts
    if n<=8:
        pts=legacy("BARRICADE")
        if n>6:pts += [p("Shield",0,1.94,0,4.3,1.92,.44,"slate" if n==7 else "iron",form="chamfer")]
        if n==8:pts += [p("Buttress",x,1,-.6,.65,2,1.1,"rubber",rot=(-19,0,0)) for x in (-1.6,1.6)]
        return pts
    if n<=10:
        pts=[p("Pedestal",0,.4,0,3,.8,3,"slate",form="chamfer")]
        if n==9: pts += [p("Swivel",0,1.36,0,1.42,1.14,1.42,"iron",form="round"),p("Turret",0,2.21,0,1.8,.83,2,"oxide",form="chamfer"),p("Emitter",.37,2.3,1.49,.5,.52,1.4,"iron")]
        else:
            for side in (-1,1):
                pts.append(p("Insulator",side*.81,1.57,0,.46,2.11,.46,"iron"))
                for y in (1.6,2.12,2.64):pts.append(p("Coil",side*.81,y,0,.84,.25,.84,"glass",form="round"))
        return pts
    if n in (14,15,16):
        pts=legacy("STORAGE")
        if n==14:pts[0]=p("Crate",0,1.6,0,4.8,3.2,3,"wood")
        if n==16:pts += [p("Upper bin",0,4.25,0,4.48,1.4,2.77,"slate",form="chamfer"),p("Lock",0,4.26,1.4,1,.38,.13,"lamp")]
        return pts
    if n==21:return legacy("LAMP")
    pts=[p("Skid",0,.33,0,4.4,.66,3.4,"soot",form="chamfer")]
    if n==18:
        pts += [p("Pedestal",0,1.37,0,.55,2.1,.58,"iron"),p("Collector",0,2.95,0,5.3,.23,3.49,"ink",rot=(16,0,0))]
        for x in (-1.75,0,1.75):pts.append(p("Panel rail",x,3.11,0,.1,.11,3.52,"glass",rot=(16,0,0)))
    elif n==20:
        for side in (-1,1):pts+=[p("Charge arm",side*1.71,1.45,.21,.64,2.15,2.27,"teal"),p("Contact",side*1.65,2.59,.4,.48,.18,1.47,"mint")]
    elif n in (17,19):
        for x in (-.9,.9):pts+=[p("Reservoir",x,1.58,0,1.44,2.1,2.58,"oxide" if n==17 else "teal",form="chamfer"),
                                  p("Terminal",x,2.74,-.4,.47,.28,.47,"gold",form="round")]
        if n==17:pts.append(p("Exhaust",1.56,2.7,-1,.47,2.09,.47,"iron",form="round"))
    else:
        pts += [p("Engine",-1,1.99,-.2,1.73,2.7,2.2,"oxide",form="chamfer"),
                p("Feed bed",.82,1.08,.2,1.75,.7,2.8,"iron")]
        if n==11:
            pts += [p("Log",.87,1.91,.34,1.07,.96,2.61,"wood",form="chamfer")]
        elif n==12:
            pts += [p("Hopper",.79,2.14,-.47,2.1,1.7,1.56,"slate",form="chamfer")]
        else:
            pts += [p("Derrick",.76,2.9,-.48,.62,4.61,.69,"signal"),p("Drill beam",.78,4.79,.34,.78,.62,2.4,"slate"),p("Bore",.79,3.31,1.2,.59,2.17,.59,"iron",form="round")]
    return pts
