"""Enable the local test adapter in a separate, unpublished PROTO-09 place."""

import sys
from pathlib import Path
from xml.etree import ElementTree as ET

if __name__ == "__main__":
    assert len(sys.argv) == 3, "usage: build_studio.py base.rbxlx fixture.rbxlx"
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
    marker = 'local fixture = script:GetAttribute("Proto09StudioFixture") == true'
    assert script.text.count(marker) == 1
    # The ordinary Rojo place leaves this server Script attribute unset.
    script.text = script.text.replace(marker, 'script:SetAttribute("Proto09StudioFixture", true)\n' + marker)
    place.write(target, encoding="utf-8")
