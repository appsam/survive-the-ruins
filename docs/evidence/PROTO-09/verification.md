# PROTO-09 death, revival, and free reset

Base `ebf1f94536c0ee03e3efcf862567cc8779af6a11` on `feature/proto-integration-base`.
Candidate branch `feature/proto-09-death-revive`.

## Contract verification

| Scope | Evidence |
| --- | --- |
| CT-08 | A failed lethal save freezes the original runtime with no public death choices. Retry publishes one DeathId. Receipt response loss exposes no new right until the writer confirms the save. A repeated PurchaseId grants the same single right. A concurrent reset loses to a committed revive. A receipt delivered after reset stays on the account. |
| CT-09 | Character and simulation freeze at death. Old command nonces, stale RunIds, and previous projections are rejected. Revive retains the Run and persisted world scopes, replenishes HP and hunger, and uses a server-validated location. The five-second active-time immunity deadline survives a fresh lease and reconnect. Free reset requires confirmation and starts with an empty bag. |
| CT-11 | The canonical generated content matches the approved data. Product sales remain disabled. The unpublished, isolated Studio fixture uses a server-side mock product map and memory storage. The ordinary Rojo place does not opt in to the fixture. |
| Regression | Rojo build, generated-data check, catalog and world validation, Luau analysis and compilation, all `tests/unit/*/check*.py` entry points, and the PROTO-07 asset check passed. The R16 engine-route evidence from the baseline is preserved. The integrated R17 persistence regression ran again. |

The survival and simulated lethal damage routes use the same PlayerService and
WorldSession transition as the existing combat contract. The full gameplay
domain hookup remains part of PROTO-10.

## Actual Studio Play

The local fixture was opened with game and place IDs 0. Server-triggered
synthetic damage used the normal damage and death planning path. The character
root anchored and active time stopped on the saved death. The HUD showed HP 0,
price tier 69 and the mock purchase label. Clicking the mock request changed
the button to use the confirmed right. Clicking use returned the character to
play. The next death showed tier 99. Clicking the free reset control first
opened its confirmation. Explicitly confirming reset closed the death panel
and started at DAY 1 with 100 HP and 100 hunger. Studio Stop returned a
`LEASE_RELEASED` record. The Studio tool's separate command environment did
not share the gameplay LocalScript module cache. The visual checks and server
phase evidence supplied the Studio result, and the contract test supplied exact
RunId, nonce, right consumption, and persistence assertions.

Gameplay window video, 43 seconds, 1400 × 580. SHA-256
`01b8fd5ab91de872aeafbce39225df0fd8acf172f6faf6048c9f887bcd5f5c12`.

## Reproduction

```sh
rojo build -o /tmp/proto09.rbxlx
python3 tools/generate_data.py --check
python3 tools/validate_catalog.py
python3 tools/validate_world.py
python3 tests/unit/proto09/check_death.py /tmp/proto09.rbxlx
python3 tests/integration/proto09/build_studio.py /tmp/proto09.rbxlx /tmp/STR-PROTO-09-A-QA.rbxlx
```

Open only the generated fixture in unpublished Studio Play. Run
`game.ServerScriptService.Server.Main.Proto09Damage:Fire(200)` from the
Server command context. Follow the on-screen mock purchase and revive actions.
Wait for five seconds of active game time before triggering the second lethal
event. Open free reset and confirm. Stop Play after saving the window evidence.
