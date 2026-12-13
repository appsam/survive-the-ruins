"""Offline, pinned D overlay. No writes to the source directory."""
import difflib
import hashlib
import json
from pathlib import Path

PINS = {
    "Atlas": "f825aaede8b020c72f68da0176159df2416e3d7a1888b14a810cb6ec15dd7aa5",
    "Bootstrap": "c75c579b011e9ea20e9e239aff29991b3d6d5dd93ea81c10842c547595531b0a",
    "DetailRenderer": "8a209f481379e22b1fd323834738cf6467e8946dd479a409873e976ee7e77a22",
}

LOCAL = ('game.GameId == 0 and game.PlaceId == 0 and game:GetService("RunService"):IsStudio()'
         ' and not game:GetService("RunService"):IsRunMode()')
SERVICE = 'local editableLocal = ' + LOCAL + '\nlocal assets = if editableLocal then game:GetService("AssetService") else nil'


def sha(text):
    return hashlib.sha256(text.encode()).hexdigest()


def once(text, anchor, replacement):
    if text.count(anchor) != 1:
        raise ValueError("Ambiguous v6 anchor " + anchor)
    return text.replace(anchor, replacement)


def apply(sources):
    out = dict(sources)
    for name, pin in PINS.items():
        if sha(out[name]) != pin:
            raise ValueError("Unexpected v6 source " + name)
    atlas = once(out["Atlas"], 'local assets = game:GetService("AssetService")', SERVICE)
    for anchor, guard in [
        ('local function load(icons: Instance)', '\n\tif not assets then return end'),
        ('local function recover(width:number,height:number,previousStep:number)', '\n\t\t\tif not assets then return end'),
        ('for _,step in scales do', '\n\t\t\t\t\tif not assets then break end'),
    ]:
        atlas = once(atlas, anchor, anchor + guard)
    out["Atlas"] = once(atlas, 'local low=task.delay', 'local low=editableLocal and task.delay')

    detail = once(out["DetailRenderer"], 'local assets=game:GetService("AssetService")', SERVICE)
    upload = 'local function upload(raw:buffer,edge:number):EditableImage?'
    detail = once(detail, upload, upload + '\n\tif not assets then return nil end')
    anchor = '\tlocal detach:(()->())?=nil'
    detail = once(detail, anchor, '''	local function attachLocal(): ()->()
		if editableLocal then return cache.attach(id,paint) end
		-- The registered transport attaches its fallback before resolving the URI.
		-- Keep the compact slot visible without starting a cache lease or retry.
		edge=0
		image.Image=""
		image.Visible,compact.Visible=false,true
		holder:SetAttribute("RegisteredDetail",nil)
		holder:SetAttribute("SourcePixels",0)
		fit()
		return function() end
	end
''' + anchor)
    detail = once(detail, 'registered.detail(id,function() return cache.attach(id,paint) end,', 'registered.detail(id,attachLocal,')
    out["DetailRenderer"] = once(detail, 'else detach=cache.attach(id,paint) end', 'else detach=attachLocal() end')

    start = '\t\tattempted = true\n\t\tlocal ok = pcall(function()\n\t\t\tlocal codec'
    out["Bootstrap"] = once(out["Bootstrap"], start, start.replace('local ok =', 'if not (' + LOCAL + ''') then
			panel:SetAttribute("FieldFinish","Native")
			return
		end
		local ok ='''))
    return out


if __name__ == "__main__":
    import sys
    src = Path(sys.argv[1]).resolve()
    root = Path(__file__).resolve().parent
    target = root / "patched"
    target.mkdir(exist_ok=True)
    old = {n: (src / (n + ".luau")).read_bytes().decode() for n in PINS}
    new = apply(old)
    diff = []
    for name, text in new.items():
        file = name + ".luau"
        (target / file).write_bytes(text.encode())
        diff.extend(difflib.unified_diff(old[name].splitlines(True), text.splitlines(True), 'a/'+file, 'b/'+file))
    (root / "changes.patch").write_text("".join(diff))
    (root / "manifest.json").write_text(json.dumps({"before": PINS, "after": {n: sha(s) for n,s in new.items()}}, indent=2)+'\n')
