"""Check evidence consistency. Engine results and camera/fixture probes are separate."""
from pathlib import Path
import json
import math
import statistics
import sys
from assemble import digest
from stage_dev import NORMAL

def review(folder):
    def read(name):
        return json.loads((folder/(name+".json")).read_bytes())
    assert read("authority")["sha"]==NORMAL
    doors=read("doors")
    assert len(doors)==66 and all(x["status"]=="Success" for x in doors.values())
    assert sum(x["loot"] for x in doors.values())==314
    frames={}
    for region,count in [("S",4),("A",3),("B",3)]:
        for n in range(1,count+1):
            key=f"{region}{n:02}"
            row=read(key)
            assert row['mode']=='Optimized' and row['shaded']==row['parts'] and not row['unsafe']
            assert len(row["frames"])==45 and row['viewport']!="1, 1"
            assert (folder/(key+".jpg")).stat().st_size>10000
            frames[key]=dict(p50=round(statistics.median(row["frames"]),2),
                             p95=round(sorted(row["frames"])[math.ceil(.95*len(row["frames"]))-1],2),
                             peakStudioMB=max(row["memory"]),drawMedian=statistics.median(row["draws"]),
                             triMedian=statistics.median(row["tris"]),sourceTriangles=row["faces"],
                             meshCount=row["parts"])
    sweep=read("seam")
    assert len(sweep)>60 and all(1<=s["count"]<=2 for s in sweep)
    hidden=read("tour")
    assert len(hidden)==20 and len({(x["block"],x["requested"]) for x in hidden})==20
    assert all(x['requested']==x['actual'] and x['parts']==x['surfaces'] and not x['unsafe'] for x in hidden)
    images=read("images")
    assert len({r['id'] for r in images})==50 and all(r["visible"] and r["source"]==512 and r["slot"]==128 for r in images)
    models=read("models")
    assert len({(r['id'],r['level']) for r in models})==124
    assert {r["id"] for r in models}==set(read("authority")["local"])
    for r in models:
        assert r["level"]==r["lod"] and not r["unsafe"] and r["visuals"]>0
        if r["id"].startswith("BOT-"):
            assert r["bones"]==6
    assert len(read("registered")["ok"])==31 and all(read("registered")["ok"].values())
    assert read("fixture135")["chain"].endswith("PASS nil")
    assert read("fixture135")["native"]["BOT-01"]["bones"]==6
    saved=read("rejoin")
    assert saved['sameRun'] and saved['sameWorld'] and saved["sameOwner"]
    assert saved["activatedAfter"]["sameTime"] and all(v["equal"] for v in saved['activatedAfter']['scope'].values())
    assert read("D2Stable")["active"]>=780 and read("D2Stable")["phase"]=="ACTIVE"
    assert "DEAD_PENDING" in (folder/"afterSave.log").read_text()
    assert "INSUFFICIENT_ITEMS" in (folder/"normalFinal.log").read_text()
    summary=dict(product=NORMAL,staticRoutes=2*sum(v["routesPerRadius"] for v in read("authority")["blocks"].values()),
                 doors=len(doors),loot=sum(x["loot"] for x in doors.values()),rendered=frames,
                 seamSamples=len(sweep),seamVisible=max(x["count"] for x in sweep),
                 seamPeakStudioMB=max(x["mb"] for x in sweep),hiddenFrameTimingExcluded=True,
                 residentCountsExcludeStaging=True,productImages=len(images),newNativeRegistrations=0)
    print(json.dumps(summary,ensure_ascii=False,indent=2))
if __name__=="__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    review(Path(sys.argv[1]))
