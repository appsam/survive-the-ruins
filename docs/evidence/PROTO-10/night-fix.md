# STR-PROTO-10-NIGHT-FIX 검증 기록

기준 `ea4fde073d8e6d7d0736aeb7c89749eafa3443ac`. `feature/proto-10-vertical-slice`의 C/D 병합 이력과 기존 LOCAL 8마리 프로필을 기준으로 검증했다.

## 출입구 배치와 공격

| 미게시 Studio fixture | 확인 결과 |
| --- | --- |
| 배치 수정 전 | S01-BL02 출입구 중심 (-40, 52), 실제 폭 12 studs, 격자 4 studs. 문턱 직전 행 z=50의 x=-46, -42, -38, -34 네 칸은 모두 `BLOCKED`, 목재 차감 0. 앞마당 행 z=46에서는 첫째·셋째가 배치되고 인접한 둘째·넷째가 거부됐다. |
| 배치 수정 후 | 실제 평면 지지점과 부피 판정에 footprint 안쪽 0.01 stud를 적용한다. 배치 격자, 시설 크기, 시설끼리의 겹침 규칙과 수량은 유지한다. 문턱 행의 4개를 차례로 배치했다. 3개에서 43개 시험 통로 중 3개가 열려 있었고 보행 경로도 유효했다. 4개에서 43개 모두 닫히고 Roblox 비점프 경로도 `NoPath`였다. 중복 셀과 파밍 가구 충돌은 `BLOCKED`, 차감 0을 유지했다. |
| 창 공격 | 활성 창과 같은 캐릭터·서버 방향에서 거리 5, 횡편차 0인 공격이 적중해 HP 60→38. 똑같은 방향과 열린 시야에서 거리 5.24, 횡편차 2.50인 적은 충돌 반경 1.70을 벗어나 `INVALID_TARGET`이었다. 측벽, 사거리 밖, 후방 및 빈 손도 각각 무효였다. 지난 Run의 개별 요청에는 당시 조준·장애물 상태가 기록되지 않았다. |
| 렌치 파밍과 제작 | 기존 정비소 `S01-BL05-CONTAINER-03`의 정상 파밍 롤에서 렌치가 나왔고 `Loot.Take`로 실제 가방에 내구도 79짜리 1개가 들어갔다. 다른 롤은 렌치를 포함하지 않았다. 제작 대안은 기계 제작대(기본 제작대에서 목재 8·고철 20·기어 4, 30초)와 렌치(고철 10, 15초)다. |
| 방어 비용 | 목재 바리케이드 하나에 목재 8, 문턱 네 개에 32가 실제 차감됐다. 별도 수리 fixture에서는 준비용 렌치와 합성 피해를 사용했다. 실제 수리 명령으로 HP 176→200, 목재 1개와 렌치 내구도 1을 소모했다. |

수정은 `Main.server.luau`의 배치 경계에 한정했다. 정본 데이터, 무기 방향과 공격선, 장비 유효 조건, 비용·피해·리젠 수치는 수정하지 않았다.

## 회귀

```sh
rojo build default.project.json -o /tmp/str-night-check.rbxlx
python3 tools/generate_data.py --check
python3 tools/validate_catalog.py
python3 tools/validate_world.py
python3 tests/integration/proto07/check_asset.py /tmp/str-night-check.rbxlx
for suite in tests/unit/*/check*.py; do python3 "$suite" /tmp/str-night-check.rbxlx || exit 1; done
python3 tests/integration/proto10_mobile/check_client.py /tmp/str-night-check.rbxlx
python3 tests/integration/proto10_mobile/check_trace.py
find src assets/source -name '*.luau' -print0 | xargs -0 luau-compile >/dev/null
luau-compile tests/integration/proto10/EngineFixture.luau >/dev/null
```

T1 기존 20개 단위 검사와 승인된 모바일 검사 2개, 생성물 검사, Luau 분석 및 Rojo 일반 빌드 통과. require 그래프 ModuleScript 51개, 순환과 미해결 각 0건.

## R21 공통 경로 요청 검토

C의 `Robot.Ports.requestWalkPath` 선택 포트와 서버 전용 `ROBOT_WALK` 제안을 기준 코드에서 대조했다. `PathQueue.Compute`와 `WorldService.requestScopedPath`의 뒤쪽 선택 인수로 넘기면 현재 기본 호출을 유지할 수 있다. `VerticalWorld`의 로봇 구성에만 주입하고 기존 큐의 단일 용량, 타임아웃, 취소, R16 세션·지형·대상 재검증을 그대로 사용해야 한다. Main의 `AgentCanJump = false`는 해당 프로필에만 적용되어야 한다. 반환 지면 waypoint를 로봇 중심으로 변환한 뒤 실제 Blockcast와 복귀·입고에 성공하는 결과가 별도 R21 검토 입력이다. NIGHT-FIX에서는 공유 포트 변경이나 C 브랜치 통합을 수행하지 않았다.

후속 C 후보 `fa14115d2b2ee72aabbec733269491752979b402`의 원격 일치 및 정확한 오버레이 코드를 확인했다. 기존 큐의 계산 함수에 선택 인수가 전달되고 적의 기본 프로필에는 인수가 전달되지 않는다. 실제 평지에서 Y=0→3과 로봇 swept 검증을 통과한 결과는 C의 오버레이 빌드 기준이다. 제품 합본에는 오버레이 없이 1배/5배 충전 및 만기·취소·이전 권위 결과 폐기를 재검증하는 항목이 남는다. [R21 PATCH_REQUEST](https://github.com/appsam/survive-the-ruins/blob/fa14115d2b2ee72aabbec733269491752979b402/tests/integration/proto10_mixed_charge/PATCH_REQUEST.md)

## 일반 Play 결과

두 Run 모두 초기 가방 0/12에서 시작했다. 실제 PC Studio의 Humanoid 이동과 제품 RemoteEvent를 사용했다. 정상 Run의 서버 관찰기는 상태와 요청을 읽기만 했고, 준비물 지급, 강제 시간 변경, 무적 또는 안전지대는 사용하지 않았다.

- 첫 Run은 창을 확보하기 전에 정비소와 창고를 길게 수색했다. 낮 142.552초에 사망했다. 다음 Run에서는 창을 먼저 제작하고 수색을 확인된 정비소 컨테이너와 가까운 주택으로 줄였다.
- 준비 Run은 307초에 창을 제작했고, 재채집과 복구 공급으로 목재 48을 모았다. 531초에 문턱 네 칸에 목재 32를 써 실제로 배치했다. 밤 시작 시 HP 90, 예비 목재 16과 고철 6을 보유했다. 렌치는 준비 Run의 정비소 컨테이너와 주택 파밍에서 나오지 않았다.
- 540.041, 600.239, 660.037초에 각각 새 침공 적 6마리가 생성됐다. 최종 고유 침공 ID 18개를 관측했다. 바리케이드 3개가 파괴돼 설치 목재 24가 손실됐다. 바리케이드 하나(HP 200), 제작대(HP 200), 보관함(HP 150)은 남았다. 660.037초 HP 90에서 671.203초 HP 0이 됐고 DAY 1에서 사망했다.
- 창 요청 5회 모두 장착된 창으로 서버에 도달했다. 근접 판정이 성공하지 않아 적 피해와 내구도 소모는 0이었다. 방향 차이는 각 요청에서 0.009 rad 미만이었다. 서버에 도달한 순간의 공격선으로 원인을 분류했다.

| 활성 시간 | 요청 실패 원인 |
| --- | --- |
| 645.637초 | 공격선의 기둥 거리 5.23 studs. 적 표면 교차 거리 약 5.52 studs보다 기둥이 먼저다. |
| 648.471초 | 적 표면 교차 거리 약 7.68 studs로 창 사거리 6을 넘었다. |
| 661.953 / 663.686 / 670.737초 | 양의 투영 거리에서 맞을 수 있는 적이 횡편차 1.70 studs 안에 없었다. 가장 가까운 적의 횡편차는 각각 약 1.88 / 4.09 / 3.32 studs였다. |

정상 Run의 수리, DAY 2 안정 생존 및 생존 재접속은 미달성이다. 정상 Run의 두 사망과 별도 fixture의 성공을 각각 기록했다. [통합 권위 측정 결과](night-fix-authority.json)

### 밸런스 비교안 · 승인 대기

1. LOCAL의 기존 정비소 `S01-BL05-CONTAINER-03` 첫 생성에서만 렌치 1개가 실제 파밍으로 나오도록 비교한다. 기존 내구도 범위와 이후 정상 파밍은 유지한다. 현재 정비소의 TOOL 그룹 선택은 8%, 그중 렌치 가중치는 12/107이다. 첫 생성의 기존 수색 경로만으로는 준비 Run의 목재 16을 수리에 투입할 수 없었다.
2. 렌치를 확보하고도 같은 문턱에서 짧은 시간에 3칸이 파괴되면, 다음 비교군에서 LOCAL 첫날 일반 적의 시설 피해만 8→6으로 시험한다. 200 HP 바리케이드는 25타에서 34타가 필요해진다. 플레이어 피해, 6·6·6 예산, 무기 공격선은 그대로 사용한다. 두 비교 모두 실제 수리 성공, 자연 경과 DAY 2에서 60초 이상 생존과 동일 메모리 저장소 재접속을 판정 기준으로 삼는다.

### 새 회귀 재현

`tests/integration/proto10/build_t2_fixture.py`로 미게시 테스트 Place를 만들고 Studio Play의 서버 명령 창에서 `Proto10EngineFixture`를 찾아 `Invoke("doorway")`를 실행한다. 이번 네이티브 실행에서 4개, 목재 32 소비, 43개 통행 차단 및 `NoPath`가 통과했다. 녹화, 전체 로그, QA 빌드 및 재생성 스크립트는 작업 증빙 첨부에 보존했다.

이번 QA Studio PID 8914의 Play를 중지하고 증빙을 저장한 뒤 정상 종료했다. 기존 유지 요청 창 PID 28026·79993은 보존됐다.
