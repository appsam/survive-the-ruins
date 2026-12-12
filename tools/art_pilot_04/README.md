# ART-PILOT-04

The UI integration checkout preserves the approved R01 and D history. The frozen UI expansion input, the separate Studio diagnostic and the private DEV version are distinct artifacts. See QA.md for remaining UI coverage.

## Offline reproduction

Run from the repository root. Set `OUT` to a scratch directory containing the review's evidence/ and ledger/ directories. Set `D` to the existing extracted STR-UI-EXPAND handoff. The large D archive and normal Place are intentionally external. Keep the original receipts immutable and use a working copy. The tools here do not upload assets.

```sh
python3 -B tools/art_pilot_04/qa.py "$D/statuses.csv" "$OUT/evidence"
python3 -B tools/art_pilot_02/build.py --repo . --local "$D/places/STR-UI-EXPAND-01-LOCAL.rbxlx" --out "$OUT/build/ui"
python3 -B tools/art_pilot_04/receipts.py "$OUT"
python3 -B tools/art_pilot_04/receipts.py "$OUT" --scope
python3 -B tools/art_pilot_04/audit.py "$OUT"
python3 -B tools/art_pilot_04/pack.py "$OUT" "$OUT/build/pilot"
```

The linker accepts the frozen ART04 and D expansion normal XML hashes only. The UI candidate uses typed preloads, with a disabled registry, zero permanent IDs and unchanged server sources. The DEV book is produced separately from 17 creation receipts, 18 child meshes, individual access checks and typed preload observations. Only render dependencies enter the 31-row book. The 4 GLB wrappers are import handles. Creator Dashboard access control is distinct from asset moderation. A same-owner Studio test does not certify live game privileges.

## Studio and product boundary

The generated prepare script is for the Server DataModel in a fresh owner-only Studio Play of the empty DEV. Display is a diagnostic for that Play's Client. They use imported MeshParts and SurfaceAppearances. No EditableMesh, synthetic asset IDs, product command response, or remote game mutation is used. Display validates detached templates and measures an isolated visual path even when Entry refuses product activation. It never substitutes a creator ID. The tools under probes/ are single-use measurements during that same Play, including a temporary non-gameplay handle and a delayed callback test. Stop Play to discard the fixture.

Draft is a one-time Edit assembly for the original blank unpublished DEV only. Do not replay against the saved version. It includes the module folder, filtered inert visual templates and PrivatePilot04 client. The release entry uses the actual game identity, disables on mismatch and never receives a Studio identity override. The native preview is owner-only, with no server code and no persistence. It stops when the character disappears or a second player joins. A fresh owner session is needed to retest. The pilot does not contain the expanded game, automatic growth, store or payment paths.

The visual test's 19 / 54 / 19 stud sequence checks retention with no approved LOD1. It cannot certify an actual LOD1 replacement. An injected delayed reply tests cancellation, not a Roblox permission denial. The arm pose is driven by the fixture. The normal automation loop is outside this test. Never distribute or grant the assets to a different universe.
