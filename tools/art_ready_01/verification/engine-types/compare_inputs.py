"""Shared checks for the exact frozen place, runner mirror and original entry points."""
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent
PLACE_SHA = "a227b3a2bc380a369a85d86800307a66fb45c3223f2bc4bc181fddb78e9c4121"
HERO = "StarterPlayer/StarterPlayerScripts/Client/art/MeshLibrary/HeroSurface04.luau"
HERO_SHA = "00cf19aaa63e57c59e45b0ea43002527d4d7c0d8a40bda1f14cbe744264768aa"

def digest(data):
    return sha256(data).hexdigest()

def check(value, message):
    if not value:
        raise ValueError(message)

def analysis_view(original):
    check(digest(original) == HERO_SHA, "unexpected module revision")
    directive, rest = original.split(b"\n", 1)
    check(directive == b"--!strict", "strict directive missing")
    prelude = (HERE / "HeroSurface04.engine.luau").read_bytes()
    view = directive + b"\n" + prelude + rest
    check(view[:len(directive)+1] + view[len(directive)+1+len(prelude):] == original, "source drift")
    return view
