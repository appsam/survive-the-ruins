"""Add local-only R16/R17 integration probes to a disposable Rojo place."""

import runpy
import sys
from pathlib import Path
from xml.etree import ElementTree as ET

here = Path(__file__).resolve().parent
repo = here.parents[2]
insert = runpy.run_path(str(here.parent / "core06" / "build_probe.py"))["insert"]

if __name__ == "__main__":
    assert len(sys.argv) == 3, "usage: build_studio.py base.rbxlx integration-studio.rbxlx"
    source, target = map(Path, sys.argv[1:])
    assert target.resolve() != source.resolve()
    place = ET.parse(source)
    server = place.find("Item[@class='ServerScriptService']/Item")
    assert server is not None
    main = next(item for item in server.findall("Item[@class='Script']")
                if item.findtext("Properties/string[@name='Name']") == "Main")
    script = main.find("Properties/ProtectedString[@name='Source']")
    if script is None:
        script = main.find("Properties/string[@name='Source']")
    assert script is not None and script.text
    marker = "type Binding ="
    assert script.text.count(marker) == 1
    script.text = script.text.replace(marker, '''task.spawn(require("./IntegrationNavigationProbe"), computePath,
        function() return navigationRevision end)

''' + marker)
    insert(server, "ModuleScript", "IntegrationNavigationProbe", here / "StudioNavigation.luau")
    insert(server, "Script", "IntegrationDropProbe", repo / "tests/unit/proto_integration/integration_spec.luau")
    place.write(target, encoding="utf-8")
