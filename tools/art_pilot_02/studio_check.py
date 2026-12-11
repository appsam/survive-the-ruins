"""Emit one detachable client test chunk. Execution requires an assigned unpublished Studio Play."""
import argparse,json
from pathlib import Path
from build import HERE,sha
def generate(build):
    src={p.stem:p.read_text() for p in (build/'linked').glob('*.luau') if not p.name.endswith('.client.luau')}
    proof=json.loads((build/'link.json').read_bytes())
    assert len(src)==proof['linkedModules']
    for k,v in src.items():
        assert sha(v.encode())==proof['sources']['/StarterPlayer/StarterPlayerScripts/Client/art/Pilot02/'+k]
    src['Test']=(HERE/'tests/studio.luau').read_text()
    return '''assert(game:GetService("RunService"):IsStudio() and game.PlaceId==0 and game.GameId==0)
local http=game:GetService("HttpService")
local source=http:JSONDecode([====['''+json.dumps(src)+''']====])
local root=Instance.new("Folder")
local ok,result=pcall(function()
    for name,text in source do
        local m=Instance.new("ModuleScript");m.Name=name;m.Source=text;m.Parent=root
    end
    return require(root.Test)(root)
end)
root:Destroy()
if not ok then error(tostring(result)) end
result.clean=#root:GetChildren()==0
return http:JSONEncode(result)
'''
if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('build',type=Path);p.add_argument('out',type=Path)
    a=p.parse_args();a.out.write_text(generate(a.build))
