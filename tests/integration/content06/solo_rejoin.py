"""Build a disposable Solo place and keep one LOCAL memory store across two Studio servers."""
import argparse
import json
import secrets
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from xml.etree import ElementTree as ET


def run(product: Path, target: Path):
    if target.exists():
        raise ValueError("Choose a fresh disposable path")
    rows = {}
    route = "/" + secrets.token_urlsafe(32)

    class Store(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_POST(self):
            if self.path != route:
                return self.send_error(404)
            n = int(self.headers.get("Content-Length", "0"))
            if not 0 < n <= 1048576:
                return self.send_error(400)
            req = json.loads(self.rfile.read(n))
            key = req["key"]
            revision, record = rows.get(key, (0, None))
            if "value" in req:
                if revision != req["revision"]:
                    return self.send_error(409)
                revision += 1
                record = req["value"]
                rows[key] = revision, record
            data = json.dumps(dict(revision=revision, value=record)).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    with HTTPServer(("127.0.0.1", 0), Store) as server:
        tree = ET.parse(product)
        root = tree.getroot()
        http = next((i for i in root if i.get("class") == "HttpService"), None)
        if http is None:
            http = ET.SubElement(root, "Item", {"class": "HttpService"})
            ET.SubElement(http, "Properties")
        props = http.find("Properties")
        enabled = props.find("*[@name='HttpEnabled']")
        if enabled is None:
            enabled = ET.SubElement(props, "bool", name="HttpEnabled")
        enabled.text = "true"
        module, = [i for i in tree.iter("Item") if i.get("class") == "ModuleScript"
                   and i.findtext("Properties/string[@name='Name']") == "MemoryDataStore"]
        src = module.find("Properties/*[@name='Source']")
        src.text = src.text[:src.text.index("	local rows:")] + """
    assert(game.PlaceId == 0 and game.GameId == 0 and game:GetService("RunService"):IsStudio())
    local http = game:GetService("HttpService")
    local function exchange(body)
        return http:JSONDecode(http:PostAsync("URL",http:JSONEncode(body),Enum.HttpContentType.ApplicationJson))
    end
    return {
        getFresh=function(key) return exchange({key=key}).value end,
        update=function(key,transform)
            local current=exchange({key=key})
            local value=transform(current.value,unixMs())
            if value then exchange({key=key,revision=current.revision,value=value}) end
            return value
        end,
        measure=Codec.jsonBytes,
    }
end
""".replace("URL", f"http://127.0.0.1:{server.server_port}{route}")
        main, = [i for i in tree.iter("Item") if i.get("class") == "Script"
                 and i.findtext("Properties/string[@name='Name']") == "Main"]
        host = main.find("Properties/*[@name='Source']")
        host.text += """
task.spawn(function()
    repeat task.wait(.1) until binding and binding.controller.world()
    script:SetAttribute("SoloWorld", binding.controller.world().context().worldId)
end)
"""
        tree.write(target, encoding="utf-8")
        print("LOCAL Solo store ready", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            print("LOCAL Solo store closed", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("product", type=Path)
    parser.add_argument("target", type=Path)
    args = parser.parse_args()
    run(args.product, args.target)
