"""Small stdio bridge for scoped calls to an existing, explicitly assigned Studio."""
import json
from pathlib import Path
import select, subprocess, time

class Studio:
    def __init__(self):
        binary=Path('/Applications/RobloxStudio.app/Contents/MacOS/StudioMCP')
        self.p=subprocess.Popen([binary,'--stdio'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
        self.counter=0
        self.message('initialize',{'protocolVersion':'2024-11-05','capabilities':{},'clientInfo':{'name':'art-pilot-review','version':'1'}})
        self.message('notifications/initialized',{},False)

    def message(self,method,params,reply=True):
        self.counter+=1
        message={'jsonrpc':'2.0','method':method,'params':params}
        if reply:message['id']=self.counter
        self.p.stdin.write((json.dumps(message)+'\n').encode());self.p.stdin.flush()
        if not reply:return None
        until=time.monotonic()+65
        while time.monotonic()<until:
            if not select.select([self.p.stdout],[],[],1)[0]:continue
            line=self.p.stdout.readline()
            if not line:raise RuntimeError('StudioMCP closed')
            try: value=json.loads(line)
            except ValueError:continue
            if value.get('id')==self.counter:
                if 'error' in value:raise RuntimeError(value['error'])
                return value['result']
        raise TimeoutError(method)

    def call(self,name,**args):
        if name not in {'list_roblox_studios','execute_luau','screen_capture','video_capture'}:
            raise ValueError('Outside the non-focus test interface')
        if name!='list_roblox_studios' and not args.get('studio_id'):raise ValueError('Explicit studio_id required')
        result=self.message('tools/call',{'name':name,'arguments':args})
        if result.get('isError'):raise RuntimeError(str(result['content'])[:600])
        return result['content']
