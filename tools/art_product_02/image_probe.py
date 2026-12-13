"""Build an isolated image test from the exact renderer of the normal file."""
from pathlib import Path
from xml.etree import ElementTree as ET
import sys
from assemble import src,name,digest
from stage_dev import NORMAL

normal,out=map(Path,sys.argv[1:])
if not __debug__ or digest(normal.read_bytes())!=NORMAL or out.exists():
    raise ValueError("Use an approved normal file and a new output path")
script=Path(__file__).with_name("check_images.luau").read_text()
renderer,=[src(e).text for e in ET.parse(normal).iter('Item') if name(e)=="DetailRenderer"]
# The assistant command VM cannot use a binder installed in a different VM.
# Bind only the isolated test holder, with cache retirement tied to its lifetime.
for old,new in [
    ('require("./Pilot02/Entry")','require(art.Pilot02.Entry)'),
    ('require("./DetailPortrait")','renderer'),
    ('require("./FieldPlatePixels")','require(art.FieldPlatePixels)'),
    ('local art=script.Parent',''),
    ('script.Destroying','screen.Destroying')
]:
    assert renderer.count(old)==1
    renderer=renderer.replace(old,new)
script=script.replace("require(art.DetailPortrait)","require(art.DetailPortrait:Clone())")
script=script.replace("ImageAudit02","ImageProbe02").replace("AP02Images","AP02Detail")
script=script.replace("screen.DisplayOrder=9000","screen.DisplayOrder=9100").replace("task.delay(90","task.delay(65")
script=script.replace("task.spawn(function()","do\n"+renderer+"\nend\ntask.spawn(function()")
out.write_text(script)
