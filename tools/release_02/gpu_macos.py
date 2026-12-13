"""Apple GPU device-client time deltas, not a utilization counter for each GPU core."""
import csv,re,subprocess,time,sys,datetime
def sample():
    raw=subprocess.check_output(['/usr/sbin/ioreg','-r','-c','AGXDeviceUserClient','-l','-w0'],text=True)
    values={}
    for block in raw.split('+-o '):
        ident=re.search(r'"IOUserClientCreator"\s*=\s*"pid (\d+), (RobloxStudio|RobloxPlayer|RobloxMenuBar)"',block)
        if not ident:continue
        times=re.findall(r'"accumulatedGPUTime"\s*=\s*(\d+)',block)
        if times:values[ident.groups()]=values.get(ident.groups(),0)+sum(map(int,times))
    return values
prev={}
last=None
with open(sys.argv[1],'x') as f:
    w=csv.writer(f)
    w.writerow(['localISO','pid','process','monotonic_ns','accumulatedGPUTime','elapsed_ns','gpuTimeDelta','gpuTimePct'])
    for i in range(int(sys.argv[2])):
        values=sample();now=time.monotonic_ns()
        stamp=datetime.datetime.now().astimezone().isoformat(timespec='milliseconds')
        for k,v in values.items():
            diff=v-prev[k] if k in prev and v>=prev[k] else None
            w.writerow([stamp,*k,now,v,now-last if last else '',diff,round(100*diff/(now-last),4) if diff is not None else ''])
        f.flush()
        prev,last=values,now
        if i+1<int(sys.argv[2]):time.sleep(float(sys.argv[3]))
