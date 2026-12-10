"""Verify source rights ledger and every runtime region against the committed original PCM."""
from array import array
import hashlib
import json
import math
from pathlib import Path
import re
import sys
import wave

ROOT = Path(__file__).resolve().parents[3]
MANIFEST = json.loads((ROOT / "assets/manifest/content05-feedback.json").read_text())
CUES = json.loads((ROOT / "src/client/feedback/Cues.json").read_text())


def verify_sha(relative, expected):
    path = ROOT / relative
    assert hashlib.sha256(path.read_bytes()).hexdigest() == expected, relative
    return path


def read_pcm(path):
    with wave.open(str(path), "rb") as file:
        assert (file.getnchannels(), file.getsampwidth(), file.getframerate()) == (1, 2, 24_000), path
        return file.readframes(file.getnframes())


def check():
    assert MANIFEST["robloxAssetId"] is None
    verify_sha(MANIFEST["generator"], MANIFEST["generatorSha256"])
    bank = read_pcm(verify_sha(MANIFEST["bank"], MANIFEST["bankSha256"]))
    assert len(CUES) == len({x["sha256"] for x in MANIFEST["cues"].values()}) == 45
    assert CUES.keys() == MANIFEST["cues"].keys()
    effects = {x["visual"] for x in CUES.values() if "visual" in x}
    assert len(effects) == 11
    audio = (ROOT / "src/client/feedback/Effects.client.luau").read_text()
    router = (ROOT / "src/client/feedback/CueRouting.luau").read_text()
    assert effects == set(re.findall(r"^\s*(\w+)=preset\(", audio, re.M))
    cursor = 0
    peaks = []
    for key, cue in MANIFEST["cues"].items():
        assert '"' + key + '"' in audio + router, key
        clip = read_pcm(verify_sha(cue["source"], cue["sha256"]))
        runtime = CUES[key]
        first, end = cue["startFrame"], cue["endFrame"]
        assert cursor == first and end > first
        assert (first, end) == tuple(round(runtime[p] * 24_000) for p in ("start", "finish"))
        assert runtime.get("visual") == cue["visual"] and runtime["bus"] == cue["bus"]
        assert runtime["fallback"] == cue["fallback"] and runtime["fallbackSpeed"] == cue["fallbackSpeed"]
        assert bank[2 * first:2 * end] == clip
        cursor = end + 960
        assert bank[end * 2:cursor * 2] == bytes(1920)
        samples = array("h")
        samples.frombytes(clip)
        if sys.byteorder != "little":
            samples.byteswap()
        peak = max(abs(x) for x in samples)
        assert abs(samples[0]) < 4 and abs(samples[-1]) < 25
        assert 0.015 < (sum(x*x for x in samples)/len(samples))**.5/32768 < .35
        assert 0 < peak < 16_384
        peaks.append(20 * math.log10(peak / 32768))
    assert 2 * cursor == len(bank)
    print(f"PASS 45 distinct WAVs, 11 bound VFX, {cursor/24_000:.3f} s bank, "
          f"{max(peaks):.2f} dBFS max, exact sample regions and source hashes")


if __name__ == "__main__":
    check()
