"""Restore the missing empty Tags dictionary entry in a separate, frozen LOCAL copy."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import xml.etree.ElementTree as ET

# The handoff file is not a build dependency. The definition below is its exact byte sequence.
DONOR_SHA = "ba0d89664acf863b688a75db4ad8fb8ab878fa3f10824a4c74a39e13dff762a6"
ALLOWED = {
    "a227b3a2bc380a369a85d86800307a66fb45c3223f2bc4bc181fddb78e9c4121": "ART04-LOCAL",
    "bb8ce08b3be0582f3e4b68fb31da7b9b3666a66440f18284d7b8887580084ff7": "PILOT02-DISABLED",
}
KEY = "yuZpQdnvvUBOTYh1jqZ2cA=="
ENTRY = b'<SharedString md5="yuZpQdnvvUBOTYh1jqZ2cA=="></SharedString>'
END = b"</SharedStrings>"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def audit(data):
    root = ET.fromstring(data)
    tables = root.findall("SharedStrings")
    if len(tables) != 1:
        raise ValueError("expected one SharedStrings table")
    definitions = [v.attrib["md5"] for v in tables[0].findall("SharedString")]
    if len(definitions) != len(set(definitions)):
        raise ValueError("ambiguous definition")
    refs = Counter((v.attrib["name"], v.text) for v in root.iter("SharedString")
                   if "name" in v.attrib)
    missing = {k: n for k, n in refs.items() if k[1] not in definitions}
    sources = [digest((v.text or "").encode()) for v in root.iter() if v.get("name") == "Source"]
    return missing, sum(refs.values()), sources


def restore(data):
    missing, total, before = audit(data)
    if missing != {("Tags", KEY): 338} or data.count(END) != 1:
        raise ValueError("unexpected references or already repaired")
    result = data.replace(END, ENTRY + END, 1)
    unresolved, new_total, after = audit(result)
    if unresolved or before != after or total != new_total or result.replace(ENTRY, b"", 1) != data:
        raise ValueError("unexpected change")
    return result, total, len(after)


def prepare(src, out):
    data = src.read_bytes()
    original = digest(data)
    if original not in ALLOWED:
        raise ValueError("not a frozen LOCAL input")
    result, total, sources = restore(data)
    with out.open("xb") as dest:
        dest.write(result)
    if out.read_bytes() != result or src.read_bytes() != data:
        raise ValueError("file verification failed")
    return dict(input=original, output=digest(result), profile=ALLOWED[original],
                donor=DONOR_SHA, sharedReferences=total, unresolvedBefore=338,
                unresolvedAfter=0, sourcesUnchanged=sources, insertedBytes=len(ENTRY),
                engineTested=False)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("src", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    print(json.dumps(prepare(args.src, args.out), indent=2))
