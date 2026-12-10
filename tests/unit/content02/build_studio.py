"""Make a disposable Studio Play economy route. Production source and ordinary place stay intact."""
import sys
from pathlib import Path
from xml.etree import ElementTree as ET

folder = Path(__file__).resolve().parent

def script(tree, name):
    for item in tree.iter("Item"):
        props = item.find("Properties")
        if props is not None and props.findtext("string[@name='Name']") == name:
            for field in props:
                if field.get("name") == "Source":
                    return field
    raise KeyError(name)

def replace(field, old, new):
    assert field.text.count(old) == 1, old
    field.text = field.text.replace(old, new)

def build(source, target):
    assert source.resolve() != target.resolve()
    tree = ET.parse(source)
    main = script(tree, "Main")
    replace(main, 'local store = MemoryDataStore(unixMs)', 'local qaExtraMs = 0\nlocal store = MemoryDataStore(unixMs)')
    replace(main, 'return os.clock() * 1000 end', 'return os.clock() * 1000 + qaExtraMs end')
    replace(main, 'survival = true', 'survival = false')
    main.text += '\nlocal Power = require("./services/PowerService")\n' + (folder / "studio_route.luau").read_text()
    # Combat and hunger are isolated for the multi-day accelerated route. All resource, inventory,
    # recipe, facility, map/LOS, fuel, robot creation, and power code paths use the real server.
    replace(script(tree, "VerticalWorld"), 'local death, operation = enemy.step(context)\n\t\treturn death, operation', 'return nil, nil')
    tree.write(target, encoding="utf-8")

if __name__ == "__main__":
    build(*map(Path, sys.argv[1:]))
