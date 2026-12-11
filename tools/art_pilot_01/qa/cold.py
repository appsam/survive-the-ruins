"""Run Studio only inside the fixed offscreen macOS sandbox. Never open a foreground window."""
import argparse, collections, hashlib, json, os, plistlib, shutil, subprocess, tempfile, time
from pathlib import Path
from xml.etree import ElementTree as ET

def sha(p):
    with p.open('rb') as f:
        return hashlib.file_digest(f,'sha256').hexdigest()

def main():
    cli=argparse.ArgumentParser(); cli.add_argument('--ready',required=True,type=Path); cli.add_argument('--out',required=True,type=Path)
    args=cli.parse_args(); ready=args.ready.resolve(); out=args.out.resolve(); out.mkdir(exist_ok=True,parents=True)
    place=ready/'play/S01-ART04-LOCAL.rbxlx'
    lock=json.loads((ready/'kit/lock.json').read_text())
    assert sha(place)==lock['outputs']['normal']
    app=Path('/Applications/RobloxStudio.app/Contents'); results=[]
    with tempfile.TemporaryDirectory(prefix='art-pilot-cold-') as prefix:
        tmp=Path(prefix).resolve(); empty=tmp/'empty.rbxlx'; empty.write_text('<roblox version="4"></roblox>')
        base=tmp/'feature.rbxlx'
        subprocess.run([ready/'toolchain/rojo','build',ready/'kit/base/default.project.json','-o',base],check=True)
        assert sha(base)==lock['baseSHA256']
        copy=tmp/'frozen.rbxlx'; shutil.copyfile(place,copy)
        tree=ET.parse(copy); labels=collections.Counter(x.get('referent') for x in tree.iter('Item') if x.get('referent'))
        refs=[x.text for x in tree.iter('Ref') if x.text not in (None,'null','')]
        assert not refs,'Resolve references before diagnostic renumbering'
        seen=set();reserved=set(labels);changed=0
        for node in tree.iter('Item'):
            key=node.get('referent')
            if not key:continue
            if key in seen:
                new='RBXARTPILOT%08d'%changed;assert new not in reserved
                node.set('referent',new);changed+=1
            seen.add(key)
        diag=tmp/'unique.rbxlx';tree.write(diag,encoding='utf-8')
        for node in tree.iter('Item'):node.attrib.pop('referent',None)
        original=ET.parse(copy)
        for node in original.iter('Item'):node.attrib.pop('referent',None)
        assert ET.tostring(tree.getroot())==ET.tostring(original.getroot())
        del tree,original
        policy=tmp/'guard.sb'
        policy.write_text('(version 1)\n(allow default)\n(deny mach-lookup)\n(deny mach-register)\n(deny appleevent-send)\n(deny iokit-open)\n(deny network*)\n(deny process-fork)\n(deny file-write*)\n(allow file-write* (subpath "'+str(tmp)+'"))\n(allow file-write-data (literal "/dev/null"))\n(deny file-read* (subpath "'+str(Path.home())+'"))\n')
        env={'PATH':'/usr/bin:/bin','QT_QPA_PLATFORM':'offscreen','TMPDIR':str(tmp),'LANG':'en_US.UTF-8'}
        prefix=['/usr/bin/sandbox-exec','-f',str(policy)]
        subprocess.run([*prefix,'/usr/bin/true'],check=True,env=env)
        for label,path in [('no-document',None),('empty',empty),('feature-base',base),('frozen',copy),('unique-referents',diag)]:
            start=time.monotonic()
            proc=subprocess.Popen([*prefix,str(app/'MacOS/RobloxStudio'),'-platform','offscreen',*([str(path)] if path else [])],env=env,cwd=tmp,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,start_new_session=True)
            timedout=False
            try: raw=proc.communicate(timeout=18)[0]
            except subprocess.TimeoutExpired: timedout=True;proc.terminate();raw=proc.communicate(timeout=8)[0]
            results.append({'case':label,'sha256':sha(path) if path else None,'pid':proc.pid,'exit':proc.returncode,'elapsedSeconds':round(time.monotonic()-start,3),'timedOut':timedout,'stdioBytes':len(raw),'playWitness':False,'serverReadyObserved':b'[CORE06][LOCAL_FAKE] initialized' in raw})
        time.sleep(1)
        for f in sorted((Path.home()/'Library/Logs/DiagnosticReports').glob('RobloxStudio-*.ips'))[-32:]:
            try:d=json.loads(f.read_text().split('\n',1)[1]);row=next(r for r in results if r['pid']==d.get('pid'));frames=next(t['frames']for t in d['threads'] if t.get('triggered'))
            except (StopIteration,ValueError,KeyError):continue
            row['crash']={'exception':d.get('exception',{}).get('type'),'frames':[{'module':d['usedImages'][x['imageIndex']].get('name'),'offset':x.get('imageOffset'),'symbol':x.get('symbol')} for x in frames[:6]]}
        report={'studioVersion':plistlib.loads((app/'Info.plist').read_bytes())['CFBundleShortVersionString'],'restriction':'same ART-READY-01 fail-closed sandbox, private temporary directory, no desktop IPC, input, network or shared writes','duplicates':sum(v>1 for v in labels.values()),'renumberedOccurrences':changed,'nonNullRefs':len(refs),'onlyXMLReferentsDiffer':True,'controls':results}
        (out/'comparison.json').write_text(json.dumps(report,indent=2)+'\n');print([(x['case'],x['exit'],x['elapsedSeconds']) for x in results])
if __name__=='__main__':main()
