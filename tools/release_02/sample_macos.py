"""Read-only macOS samples. RSS != physical footprint. Device GPU load is not attributed to an app."""
import csv,subprocess,time,re,sys,datetime
from pathlib import Path
def command(args):
    r=subprocess.run(args,capture_output=True,text=True,timeout=10)
    if r.returncode:raise RuntimeError(r.stderr[:64])
    return r.stdout
def proc():
    lines=command(['/bin/ps','-axo','pid=,ppid=,lstart=,time=,rss=,%cpu=,comm=']).splitlines()
    out=[]
    for line in lines:
        parts=line.split(None,10)
        if len(parts)!=11:continue
        pid,parent,*rest=parts
        name=Path(rest[-1]).name
        if name not in {'RobloxPlayer','RobloxStudio','RobloxCrashHandler','StudioMCP','RobloxMenuBar'}:continue
        out.append((pid,parent,name,' '.join(rest[:5]),rest[5],rest[6],rest[7]))
    return out
def gpu():
    raw=command(['/usr/sbin/ioreg','-c','AGXAccelerator','-r','-l','-w','0'])
    def val(name):
        x=re.search('"'+name+r'"=(\d+)',raw)
        return int(x[1]) if x else ''
    return [val(x+' Utilization %') for x in ['Device','Renderer','Tiler']]
if __name__=='__main__':
    path=Path(sys.argv[1])
    with path.open('x',newline='') as fh:
        writer=csv.writer(fh)
        writer.writerow(('localISO','pid','ppid','process','startLocal','cpuTime','rssKiB','cpuPercent','systemGpuPct','systemRendererPct','systemTilerPct'))
        for k in range(int(sys.argv[2])):
            t=datetime.datetime.now().astimezone().isoformat(timespec='seconds')
            g=gpu()
            for row in proc():writer.writerow([t,*row,*g])
            fh.flush()
            if k+1<int(sys.argv[2]):time.sleep(float(sys.argv[3]))
