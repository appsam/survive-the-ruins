"""Enable the local test adapter in a separate, unpublished PROTO-09 place."""

import sys
from pathlib import Path
from xml.etree import ElementTree as ET

if __name__ == "__main__":
    assert len(sys.argv) in (3, 4), "usage: build_studio.py base.rbxlx fixture.rbxlx [--readiness]"
    source, target = map(Path, sys.argv[1:3])
    readiness = len(sys.argv) == 4
    if readiness:
        assert sys.argv[3] == "--readiness"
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
    if readiness:
        deadline = "local pendingEntry: Binding? = nil"
        marker = "prepareCharacter = function(request, complete)\n\t\t\ttask.defer(function()"
        fixture_event = "damage.Parent = script"
        assert script.text.count(deadline) == script.text.count(marker) == script.text.count(fixture_event) == 1
        script.text = script.text.replace(deadline, deadline + """
    local delayed = false
    local failOnce = false
    script:GetAttributeChangedSignal("R18Arm"):Connect(function()
        delayed, failOnce = true, true
        script.Proto09Damage:Fire(200)
    end)
""")
        script.text = script.text.replace(marker, """prepareCharacter = function(request, complete)
            if failOnce then
                failOnce = false
                warn("[R18 STUDIO] Injected preparation failure before character binding")
                complete(false)
                return
            end
            local delaySeconds = if delayed then 6.2 else 0
            delayed = false
            task.delay(delaySeconds, function()""")
        client = place.find("Item[@class='StarterPlayer']/Item[@class='StarterPlayerScripts']/Item")
        assert client is not None
        probe = ET.SubElement(client, "Item", {"class": "LocalScript", "referent": "RBXR18ReadinessProbe"})
        props = ET.SubElement(probe, "Properties")
        ET.SubElement(props, "string", {"name": "Name"}).text = "R18ReadinessProbe"
        ET.SubElement(props, "ProtectedString", {"name": "Source"}).text = (
            Path(__file__).with_name("StudioReadiness.client.luau").read_text(encoding="utf-8")
        )
    place.write(target, encoding="utf-8")
