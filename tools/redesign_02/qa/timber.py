"""Reproduce harvesting and building via MoveTo and public commands only, with one outdoor stone axe."""
from pathlib import Path
import subprocess,sys
from survival import assemble
def timber():
    src=assemble()
    a=src.index('local function survive()')
    b=src.index('local function play()',a)
    src=src[:a]+'''
local function survive()
    for _,step in {{-93,-39,true},{-115,-24},{-178,-25},{-202,-39}} do
        if not live() then break end
        if go(step[1],step[2]) and step[3] then loot() end
    end
    log("before trees",qty("TOOL-01"),qty("MAT-01"))
    if live() then timber() end
    if live() then camp() end
    if live() then log("materials",qty("MAT-01")) end
end

'''+src[b:]
    src=src.replace('fixture=false','fixture=true,seeded="Outdoor single stone axe, no free materials"')
    assert 'targetId=node[1],itemId' not in src
    return src
if __name__=='__main__':
    p=Path(sys.argv[1])
    with p.open('x') as f:f.write(timber())
    subprocess.run(['luau-compile','--null',str(p)],check=True)
