"""Synthesize original mono, 24 kHz one-shots; export a sample-accurate segmented audio bank."""
import array
import hashlib
import json
import math
import random
import sys
import wave
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
HZ = 24_000
# cue, voice, duration, starting Hz, ending Hz, transient count, bus, native fallback, visual
SCORE = """
ui_open       chime .14 420 660 2 UI slider -
ui_close      chime .13 550 310 2 UI slider -
ui_switch     click .08 880 630 1 UI slider -
ui_error      buzz  .18 160 105 2 UI getup -
equip         metal .20 740 365 2 Effects getup -
slot_tick     click .06 630 830 1 UI slider -
pickup        chime .17 490 900 3 Effects slider glint
stow          latch .24 270 180 2 Effects getup -
drop          knock .22 163 66 2 Effects land dust
rummage       rasp  .43 360 170 4 Effects steps -
step_concrete knock .13 220 95 1 Ambient steps -
step_earth    rasp  .16 132 76 1 Ambient land dust
wind_day      wind  1.30 310 430 1 Ambient falling -
wind_night    wind  1.58 96 188 1 Ambient falling -
metal_creak   hinge .63 408 176 1 Ambient getup -
melee         swish .23 510 135 1 Effects jump slash
ranged        blast .19 460 72 1 Effects explosion muzzle
reload        latch .43 690 265 3 Effects getup -
survivor_hit  knock .21 200 65 2 Effects land impact
enemy_hit     thud  .17 170 70 1 Effects land impact
boss_hit      thud  .31 115 48 2 Effects land impact
collapse      debris .67 270 62 5 Effects explosion rubble
wood_cut      knock .23 465 155 2 Effects land splinters
stone_chip    metal .21 940 420 2 Effects getup chips
scrap_strike  metal .35 555 210 3 Effects getup sparks
ore_chip      metal .38 1170 650 2 Effects getup chips
craft_start   latch .31 260 485 3 Effects getup -
craft_claim   chime .42 370 785 3 Effects slider glint
craft_cancel  latch .16 420 170 2 Effects getup -
build_ready   knock .42 295 95 3 Effects land rubble
repair        rasp  .34 780 1160 3 Effects steps sparks
fuel          pour  .48 215 125 4 Effects water -
lamp_on       chime .12 795 1060 1 Effects slider -
lamp_off      click .12 510 250 1 Effects slider -
robot_place   thud  .44 245 86 3 Effects land dust
robot_config  chime .24 505 755 3 Effects slider -
robot_start   motor .56 96 370 1 Effects getup servo
robot_stop    motor .38 316 75 1 Effects getup -
tread         latch .26 148 120 3 Effects steps dust
drill         motor .53 175 278 4 Effects getup chips
charge_start  motor .53 195 510 1 Effects slider charge
charge_end    chime .32 690 480 2 Effects slider -
cargo         latch .30 280 380 3 Effects getup glint
gate_open     debris .95 155 55 6 Effects explosion rubble
down          thud  .53 125 47 2 Effects land -
""".strip()

FALLBACK = {"slider":"volume_slider.ogg", "getup":"action_get_up.mp3", "land":"action_jump_land.mp3",
            "jump":"action_jump.mp3", "explosion":"impact_explosion_03.mp3", "water":"impact_water.mp3",
            "steps":"action_footsteps_plastic.mp3", "falling":"action_falling.ogg"}

def synth(seed, voice, duration, start, end, repeats):
    """Each voice is an envelope over original oscillators and deterministic filtered noise."""
    rng = random.Random(seed)
    count = round(duration*HZ)
    samples = []
    phase = low = medium = 0.
    onsets = [duration*.68*j/max(1,repeats-1) for j in range(repeats)]
    for i in range(count):
        t = i/HZ
        u = t/duration
        f = start*(end/start)**u
        phase += math.tau*f/HZ
        white = rng.uniform(-1,1)
        low += .035*(white-low)
        medium += .22*(white-medium)
        bright = white-medium
        loud = sum(math.exp(-max(t-o,0)*(10 if repeats==1 else 23)/duration) *
                   min(1,max(t-o,0)/.0025) for o in onsets if t>=o)
        soft = math.sin(math.pi*u)**1.5
        tone = math.sin(phase)
        if voice=="chime":
            # Relay/contact resonances with staggered notes, rather than a long musical chord.
            signal = loud*(tone+.32*math.sin(phase*2.01)+.14*math.sin(phase*3.97))
        elif voice=="click":
            signal = loud*(.75*bright+.5*tone)
        elif voice=="buzz":
            signal = loud*(tone+.3*math.sin(phase*3)+.15*math.sin(phase*5))
        elif voice=="metal":
            signal = loud*(.5*tone+.4*math.sin(phase*2.73)+.22*math.sin(phase*4.25)+bright*.43)
        elif voice=="latch":
            signal = loud*(medium*2.5+.6*math.sin(phase*1.7)+low*2)
        elif voice=="knock":
            signal = loud*(.7*tone+.38*math.sin(phase*1.51)+medium*1.7)
        elif voice=="thud":
            signal = loud*(tone+1.2*low)+soft*low*.45
        elif voice=="wind":
            signal = soft*(2.8*low+.11*math.sin(phase+2.8*math.sin(phase*.27)))
        elif voice=="hinge":
            signal = soft*(.23*tone+medium*(.45+.7*math.sin(phase*.55))+.1*math.sin(phase*2.88))
        elif voice=="motor":
            signal = soft*((.45*tone+.18*math.sin(phase*2)+.08*math.sin(phase*3)) *
                           (.62+.38*math.sin(phase*.17))+medium*.36)+.1*loud*bright
        elif voice=="swish":
            signal = soft*(medium*2+low*3)*(1-u*.65)
        elif voice=="blast":
            signal = loud*(white*.8+tone)+math.exp(-u*7)*low*2
        elif voice=="debris":
            signal = loud*(low*3+medium*1.25+.46*tone)+soft*low*.7
        elif voice=="pour":
            signal = soft*(low*1.8+medium*.6+tone*.21*math.sin(phase*.29))
        elif voice=="rasp":
            signal = loud*(bright*.44+low*2.8)+soft*medium*(.4+.35*math.sin(phase*.17))
        else:
            raise ValueError(voice)
        samples.append(signal*min(1,t/.002,(duration-t)/.012))
    peak = max(abs(s) for s in samples)
    pcm = array.array("h",(round(14_650*s/peak) for s in samples))
    if sys.byteorder!="little":
        pcm.byteswap()
    return pcm.tobytes()

def wav(path, raw):
    with wave.open(str(path),"wb") as out:
        out.setparams((1,2,HZ,0,"NONE","not compressed"))
        out.writeframes(raw)

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    clips=HERE/"cues"
    clips.mkdir(exist_ok=True)
    bank=bytearray()
    cues={}
    for index,line in enumerate(SCORE.splitlines()):
        key,voice,length,lo,hi,pulses,bus,fallback,preset=line.split()
        assert key not in cues
        pcm=synth(index+82,voice,float(length),float(lo),float(hi),int(pulses))
        start=len(bank)//2
        bank.extend(pcm)
        finish=len(bank)//2
        bank.extend(bytes(2*int(.04*HZ)))
        path=clips/(key+".wav")
        wav(path,pcm)
        # Stock clips share source material. Transpose by the authored voice's register and contour.
        fallback_speed = round(min(1.9, max(.57, (float(lo)/360)**.34*(float(hi)/float(lo))**.13)), 3)
        cues[key]=dict(startFrame=start,endFrame=finish,bus=bus,fallback=FALLBACK[fallback],fallbackSpeed=fallback_speed,
                       visual=None if preset=="-" else preset,source=str(path.relative_to(ROOT)),sha256=digest(path))
    bank_path=HERE/"district-feedback.wav"
    wav(bank_path,bank)
    # JSON modules with a null field would silently drop its key in Studio; set optional fields only when used.
    routes={key:{"start":row["startFrame"]/HZ,"finish":row["endFrame"]/HZ,"bus":row["bus"],
                 "fallback":row["fallback"],"fallbackSpeed":row["fallbackSpeed"],**({"visual":row["visual"]} if row["visual"] else {})}
            for key,row in cues.items()}
    target=ROOT/"src/client/feedback/Cues.json"
    target.parent.mkdir(parents=True,exist_ok=True)
    target.write_text(json.dumps(routes,indent=2)+"\n")
    manifest=dict(creator="appsam / Session D",provenance="Original additive/noise synthesis, deterministic seed per cue",
                  sampleRate=HZ,channels=1,bits=16,robloxAssetId=None,
                  bank=str(bank_path.relative_to(ROOT)),bankSha256=digest(bank_path),
                  generator=str(Path(__file__).resolve().relative_to(ROOT)),generatorSha256=digest(Path(__file__)),
                  rights="Original project audio. No third-party sample is included in the WAVs.",
                  engineFallback="When no authorized bank URI is available, stock rbxasset://sounds files are referenced in-place. No stock audio bytes are redistributed.",
                  vfx="Original local primitive burst shapes. No downloaded textures or asset IDs.",cues=cues)
    (ROOT/"assets/manifest/content05-feedback.json").write_text(json.dumps(manifest,indent=2)+"\n")
    print(f"{len(cues)} cues; {len(bank)//2/HZ:.3f} s mono bank")

if __name__=="__main__":
    main()
