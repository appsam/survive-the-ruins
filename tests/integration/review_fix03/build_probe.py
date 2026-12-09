"""Inject the R08 packet fault and R09 consumer fault into a disposable CORE-06 probe Place."""

import runpy
import sys
from pathlib import Path
from xml.etree import ElementTree as ET

here = Path(__file__).resolve().parent
repo = here.parents[2]
insert = runpy.run_path(str(here.parent / "core06" / "build_probe.py"))["insert"]


def inject(main: ET.Element) -> None:
    source = main.find("Properties/ProtectedString[@name='Source']")
    if source is None:
        source = main.find("Properties/string[@name='Source']")
    assert source is not None and source.text
    text = source.text
    marker = "local controller = ServerSession.new({"
    publish = "publish = function(sync) if player.Parent == Players then stateSync:FireClient(player, sync) end end,"
    assert text.count(marker) == 1 and text.count(publish) == 1
    text = text.replace(
        'local Environment = require("./bootstrap/Environment")',
        'local ReviewProtocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")\n'
        'local Environment = require("./bootstrap/Environment")',
    )
    text = text.replace(
        marker,
        "local dropped: ReviewProtocol.SessionSync? = nil\n\tlocal droppedOnce = false\n"
        "\tlocal receipts = 0\n\t" + marker,
    )
    source.text = text.replace(
        publish,
        """publish = function(sync)
			if player.Parent ~= Players then return end
			if sync.kind == "SESSION" and not droppedOnce then
				dropped, droppedOnce = sync, true
				print("[R08 STUDIO] injected first SESSION drop")
				return
			end
			stateSync:FireClient(player, sync)
			local stale = dropped
			if stale and sync.kind == "SESSION" and sync.generation > stale.generation then
				dropped = nil
				stateSync:FireClient(player, stale)
				stateSync:FireClient(player, stale.snapshot)
				print("[R08 STUDIO] injected delayed old SESSION and FULL")
			end
		end,
		onCommit = function(receipt)
			receipts += 1
			print("[R09 STUDIO] live receipt", receipts, "revision", receipt.revision)
			if receipts == 2 then error("injected receipt consumer error") end
		end,""",
    )


if __name__ == "__main__":
    assert len(sys.argv) == 3, "usage: build_probe.py build/core06-studio-probe.rbxlx build/review03-studio.rbxlx"
    source, target = map(Path, sys.argv[1:])
    assert source.resolve() != target.resolve(), "use a separate disposable output Place"
    place = ET.parse(source)
    root = place.getroot()
    server = root.find("Item[@class='ServerScriptService']/Item")
    client = root.find("Item[@class='StarterPlayer']/Item[@class='StarterPlayerScripts']/Item")
    assert server is not None and client is not None
    main = next(script for script in server.findall("Item[@class='Script']")
                if script.findtext("Properties/string[@name='Name']") == "Main")
    inject(main)
    insert(server, "Script", "Review03Probe", repo / "tests/unit/review_fix03/review03_spec.luau")
    insert(client, "LocalScript", "Review03ClientProbe", here / "StudioProbe.client.luau")
    place.write(target, encoding="utf-8")
