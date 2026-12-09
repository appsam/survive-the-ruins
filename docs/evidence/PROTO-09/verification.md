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

## R18 · R19 독립 리뷰 보완

- **R18** 초기 접속, 재접속, 부활, 무료 초기화에서 동일한 서버 캐릭터 준비 장벽을 사용한다. 준비 전에는 활성 시간, 시뮬레이션, 일반 명령, 새 SESSION 공개를 보류한다. Roblox 어댑터가 위치·HP 및 고정 상태를 적용하고, ServerSession은 현재 준비 요청, Run/nonce/lease/epoch/phase를 다시 검증한다. 사망 상태의 복원은 사망 선택지를 바로 제공한다.
- **R18 검증** 5초 이상 지연, 실패 후 재시도, Lease 상실, 접속 종료, 오래된 완료 콜백을 검증했다. 부활 면역은 실제 활성 시작부터 4,999ms에 유효했고 5,000ms에 만료됐다. 부활권 중복 소비와 무료 초기화 경합도 차단됐다.
- **R19** 최초 승인 좌표는 영속 REVIVE 스탬프로 저장된다. 동일 ID에 다른 좌표를 지정하면 충돌한다. 저장 응답 유실과 재접속 시 승인 좌표를 그대로 재사용하며, 기존 무좌표 기록은 동일한 무좌표 재요청과 호환된다.
- **R19 검증** 잘못된 좌표에서 권리가 소모되지 않음, 응답 유실 후 동일 좌표 재시도 성공, 다른 좌표 충돌, 재접속 후 저장 횟수 증가 0건, 기존 무좌표 기록 재시도를 확인했다. 실제 제품 맵의 구역·전장 경계는 PROTO-10 범위다.

```sh
rojo build -o /tmp/proto09-fix.rbxlx
python3 tools/generate_data.py --check
python3 tools/validate_catalog.py
python3 tools/validate_world.py
python3 tests/integration/proto07/check_asset.py /tmp/proto09-fix.rbxlx
for suite in tests/unit/*/check*.py; do
  python3 "$suite" /tmp/proto09-fix.rbxlx
done
python3 tests/integration/proto09/build_studio.py /tmp/proto09-fix.rbxlx /tmp/STR-PROTO-09-FIX-QA.rbxlx --readiness
```

CORE-01~06, PROTO-01~09, R01~19와 기존 통합 기준 테스트를 통과했다. 47개 ModuleScript의 Luau 타입, 빌드, require 순환·누락 0건을 확인했다.

미게시 Studio Place에서 메모리 저장소와 모의 상품으로 검증했다. 서버 명령 컨텍스트에서 `game.ServerScriptService.Server.Main:SetAttribute("R18Arm", true)`를 실행했다. 최초 준비 실패 후 두 번째 Roblox 캐릭터 준비를 6.2초 지연했다. Play 중 LOADING 상태에서 활성 시간 고정 및 명령 차단, 준비 뒤 동일 Run과 새 nonce, HP 100을 확인했다. `[R18 STUDIO PASS]`와 Play 중지 후 `LEASE_RELEASED` 로그를 보존했다.

검증 영상 SHA-256 `7eab2ad362a22371d455e76698c20a495c95659e0f9b48a8731e93bbb30d0dd2`.
