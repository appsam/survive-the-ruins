# PROTO-10 R21 혼합 economy Studio 검증

```sh
rojo build default.project.json -o /tmp/str-r21-product.rbxlx
python3 tests/integration/proto10_mixed_charge/build_fixture.py --without-profile-overlay /tmp/str-r21-product.rbxlx /tmp/str-r21-economy.rbxlx
```

미게시 로컬 Place를 Play하고, 실제 서버에서 시나리오를 시작한다. 배치·설정·충전은 ServerSession의 실제 명령을 사용하며 적·로봇·시설·전력은 같은 VerticalWorld에서 처리된다. fixture는 배치 재료, 플레이어 위치와 시험용 적 위치를 준비하고 실제 소비 계획으로 로봇에 소량의 충전 여유를 만든다.

```luau
local fixture = assert(game:GetService("ServerScriptService"):FindFirstChild("Proto10EngineFixture", true))
assert(fixture:Invoke("r21-economy-1x"))
-- 완료 후: fixture:Invoke("log")
```

새 Play에서 `r21-economy-5x`를 실행한다. 1배는 실제 활성 시계를 사용하고 대기점의 임시 충돌체로 경로 실패와 재시도를 검사한다. 5배는 같은 맵에서 충돌체를 추가하지 않고 정상 충전과 복귀를 검사한다.

`r21-saved-exit`은 1배 시험 이후 과거 저장 형식의 빈 `UNDOCK` 경로를 준비하고 같은 로컬 저장소에서 다시 연다. `R21-saved-walk`는 새 세션, 같은 Run·로봇 아이템, 차단 해제 후 점프 없는 경로와 실제 에너지 소모를 기록한다.

- `R21-native`에서 기본 경로와 보행 경로의 원본 waypoint, 로봇 중심 높이, 끝점 오차, 실제 sweep 및 지형 버전을 비교한다.
- `R21-native-failure`와 `R21-reopened`는 위치·에너지·충전 요청을 보존하면서 예약 없이 대기하고, 장애물 제거 후 재시도했는지 확인한다.
- `R21-follow`, `R21-approach`와 `R21-exit`는 물리 이동과 이동 에너지 차감을 기록한다. `R21-settlement`는 각 전력 정산에서 배터리와 지급량 차이, 두 로봇의 정확한 완충과 슬롯 해제를 확인한다.
- `R21-defend-return`은 복귀한 BOT-03의 실제 적 HP 감소, `R21-harvest-return`은 BOT-01의 실제 채집 및 지정 보관함 입고를 확인한다. `R21-pass`는 각 시계의 경과 시간을 남긴다.

최종 합본은 `--without-profile-overlay`로 빌드한다. 이 옵션은 [공통 포트 통합 요청](PATCH_REQUEST.md)의 과거 비교용 경로 오버레이를 건너뛴다. 기존 충전 전용 fixture의 실행 절차는 [충전 전용 검증](../proto10_charge/README.md)에 있다.

## Studio 결과

| 시나리오 | 결과 |
| --- | --- |
| 승인 기준 합본 (기존 economy) | 원본 경로는 `Success`와 Jump `(-6.5, 0, 101)`을 반환했다. BOT-03은 충전 요청을 유지하면서 `LOW_ENERGY`, BOT-01은 충전 후 `NO_PATH`가 관측됐다. |
| R21 1배 | 19.88초 동안 활성 시간 19,866ms가 경과했다. 임시 장애물이 있는 동안 `NO_PATH`와 충전 요청·위치·에너지가 유지됐고, 지형 버전 103→104 이후 두 로봇이 차례대로 도킹했다. |
| R21 5배 | 16.20초 동안 활성 시간 80,915ms가 경과했다. 두 로봇의 정상 충전 및 복귀가 완료됐다. |

두 R21 실행에서 보행 우회 경로의 모든 구간이 실제 sweep을 통과했고 끝점 오차는 0이었다. Power 정산마다 배터리 생성·차감과 로봇 지급량이 일치했다. BOT-01은 100E, BOT-03은 150E에서 슬롯을 해제했다. BOT-01은 지정 보관함을 0→8개로 채웠고 BOT-03은 FOLLOW에서 이동한 뒤 DEFEND로 설정했고, 완충 후 DEFEND로 복귀해 적 HP를 60→40으로 감소시켰다.

기존 충전 전용 fixture의 정상 충전과 R20 이탈 차단 시나리오도 각각 통과했다. R20에서는 장애물을 제거하자 이탈 목적을 이어가 목재 입고까지 완료했다.
