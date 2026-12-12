"""Collect handoff exceptions. The CSV describes coverage, not additional passes."""
import argparse
import csv
import hashlib
import json
from pathlib import Path


def build(source: Path, out: Path):
    with source.open(encoding="utf-8-sig", newline="") as f:
        rows = list(csv.DictReader(f))
    ids = {(r["REF03 id"], r["상태 index"]) for r in rows}
    if len(rows) != 92 or len(ids) != 92 or len({g for g, _ in ids}) != 16:
        raise ValueError("UI expansion baseline drift")
    exceptions = []
    counts = dict(shared=0, cli=0, overlap=0)
    for r in rows:
        shared = "공유·부분" in r["검사 구분"]
        cli = any("판정 보류" in r[p] for p in ("PC Studio", "iPhone Studio"))
        counts["shared"] += shared
        counts["cli"] += cli
        counts["overlap"] += shared and cli
        if shared or cli:
            exceptions.append([r["REF03 id"], r["상태 index"], r["REF03 화면명"],
                               r["REF03 상태명"], int(shared), int(cli),
                               r["PC Studio"], r["iPhone Studio"], "OPEN"])
    if counts != dict(shared=17, cli=14, overlap=7) or len(exceptions) != 24:
        raise ValueError("QA scope changed, review source classifications")
    out.mkdir(parents=True, exist_ok=True)
    with (out / "ui-qa.csv").open("w", encoding="utf-8-sig", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["group", "index", "screen", "state", "sharedPartial", "cliOnly",
                         "PC", "mobileStudio", "status"])
        writer.writerows(exceptions)
    summary = dict(counts, unique=len(exceptions), source=source.name,
                   sha256=hashlib.sha256(source.read_bytes()).hexdigest(),
                   revision="cdf308596b73d95be1ef85516d4e49b97039c267",
                   screens=16, states=92, allStatesVerified=False)
    (out / "ui-coverage.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    build(args.source, args.out)
