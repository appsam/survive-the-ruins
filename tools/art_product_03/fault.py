"""Emit a Studio-only isolated test of the actual reveal/retirement code.
No collisions with existing map instances. Only mesh creation and camera intent are stubbed.
"""
from pathlib import Path
import sys

def emit(path):
    s=path.read_text()
    before=s.split('local function retain(')[0]
    body=s[s.index('local function release('):s.index('local function texture(')]
    visible=s[s.index('local function visible('):s.index('local function targets(')]
    target=s[s.index('local function newState(') if 'local function newState(' in s else s.index('local function update('):s.index('script.Destroying:Connect(')]
    assert visible.count('state.model.Parent=workspace')==1
    visible=visible.replace('state.model.Parent=workspace','''if fault=="hide" then error("forced hide") end
 state.model.Parent=workspace
 if fault=="mount" then error("forced mount") end''')
    return '''assert(game.PlaceId==0 and game.GameId==0 and game:GetService("RunService"):IsStudio())
local http=game.HttpService
local workspace=Instance.new("Folder")
local pack=Instance.new("Folder")
local script=Instance.new("Folder")
local resident,geometry,textures,retry={},{},{},{}
local generation=0
local pending
local fault
local map=Instance.new("Model",workspace)
local function group(k) local t=Instance.new("Folder",map); t.Name=k;return t end
group("Buildings");group("ResourceNodes")
local mark=Instance.new("Part",group("Terrain"));mark.Name="WornLine";mark.Transparency=.375
local roads={{0,0,12,12}}
local index={blocks={S01={roads=roads},S02={roads=roads}}}
local goals={}
local function targets()return goals end
local function build(state)
 state.count=1
 if fault=="bake" then error("forced build") end
 Instance.new("Part",state.model)
 return true
end
''' +body+visible+target+'''
local out={}
local function step(list,f)
 fault=f;goals=list;table.clear(retry);update()
end
local a={key="S01",mode="Optimized"}
local b={key="S02",mode="Distant"}
local lo={key="S01",mode="Distant"}
for _,f in {"bake","hide","mount"} do
 step({a})
 local old=resident.S01
 step({lo},f)
 out[f]={kept=resident.S01==old and old.model.Parent==workspace,masked=mark.Transparency==1,
  failed=script:GetAttribute("Error_S01")~=nil,children=#workspace:GetChildren()}
 step({lo})
 out[f].recovered=resident.S01.mode==lo.mode and script:GetAttribute("Error_S01")==nil
 step({})
 out[f].restored=mark.Transparency==.375
end
for _,first in {a,b} do
 step({a});step({a,b});step({first})
 local held=mark.Transparency==1
 step({})
 out[first.key]={held=held,restored=mark.Transparency==.375}
 mark.Transparency=.375
end
for _=1,200 do
 step({a});step({lo});step({lo,b});step({b});step({})
end
out.cycles=200
out.empty=#workspace:GetChildren()==1 and not next(resident) and not next(textures) and not next(geometry)
out.final=mark.Transparency
out.masked=script:GetAttribute("Masked")
workspace:Destroy();script:Destroy();pack:Destroy()
return http:JSONEncode(out)
'''
if __name__=='__main__':
    print(emit(Path(sys.argv[1])))
