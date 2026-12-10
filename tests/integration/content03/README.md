# CONTENT-03 로봇·전력·개척 검증

미게시 macOS Roblox Studio의 실제 ServerSession, VerticalWorld, PathfindingService, 충돌 sweep 및 서버 전력 정산을 실행했다. 저장은 로컬 메모리 어댑터를 쓴다. 시험 준비 시 로봇을 정식 배치 명령으로 배치하고, 사용할 에너지는 실제 소비 계획으로 차감한다. 범위 공격 시험은 실제 로밍 적의 위치와 시작 HP를 지정한다. 생산 버퍼 탐색 및 B 장벽 투영은 공통 소유자에게 제출한 포트를 시험 Place에 연결한다. [통합 요청](PATCH_REQUEST.md)

## 재현

```sh
rojo build default.project.json -o /tmp/content03-product.rbxlx
python3 tests/integration/content03/build_fixture.py /tmp/content03-product.rbxlx /tmp/content03-local.rbxlx
python3 tests/unit/proto06/check_robot.py /tmp/content03-product.rbxlx
```

매 시나리오마다 새 Play를 시작한다. 서버에서 다음과 같이 시나리오를 실행하고 완료 후 `fixture:Invoke("log")`를 확인한다.

```luau
local fixture = assert(game:GetService("ServerScriptService"):FindFirstChild("Proto10EngineFixture", true))
assert(fixture:Invoke("fleet"))
```

| 시나리오 | 확인 결과 |
| --- | --- |
| fleet | 동시에 BOT-01~06, 시설 6개, 시작 시 로밍 적 8마리. 지정 보관함에 목재 24, 돌 8, 생산 버퍼 고철 1 입고. 적 5체 처치, 충전 슬롯 해제, 공급 중인 FAC-21의 PointLight 반경 24 확인. |
| ranged / heavy | BOT-02/04, BOT-05/06 각각 실제 경로 이동, 완충, 슬롯 해제 후 목재 8 입고. 전투기는 DEFEND 복귀 후 적 HP를 각각 60→45, 60→25로 감소시켰다. |
| r21-economy-1x / r21-economy-5x | 원본 보행 프로필로 BOT-01/03 충전, HARVEST·DEFEND 복귀. 1배에서는 실물 장애물 설치·제거 전후의 정지와 재시도도 확인했다. |
| r21-saved-exit | 저장 직전 이탈 경로에 실제 jump waypoint 1개를 기록했다. 같은 Run의 새 nonce에서 HP·E·아이템 ID와 UNDOCK 목적을 보존하고 걸어서 이탈했다. 단위 테스트에서도 Codec 왕복 이후 두 번째 waypoint의 jump를 확인했다. |
| expansion / barrierB | A에서 강화 곡괭이와 BOT-02 타격 후 물리 장벽 해제 및 native 경로 성공. B에서 BOT-05가 걸어서 작업점에 도달하고 최종 60 피해를 지급했다. B의 충돌체가 해제됐고 재접속 후에도 A HP 18000, B HP 0과 통행 상태가 유지됐다. 엔진 시험은 마지막 타격 전 HP를 준비한다. 단위 시험은 A/B 정본 HP 전체를 소진한다. |
| 기존 충전 전용 fixture | 정상 충전과 R20 차단·해제 시나리오가 각각 두 슬롯 점유 순서, 완충, 입고 및 동행 복귀까지 통과했다. |

단위 검증은 기종별 초기 HP/E·운반 용량, 활동/이동 중복 과금 방지, 회수·재배치·파괴, 대기 슬롯, 범위 공격의 거리·가시선·중복 대상, A/B 독립 슬롯 및 회복을 포함한다. 복수 기지 테스트는 300 studs 떨어진 충전소·배터리, 반경 경계의 조명, 정전 및 로컬 발전 복구와 정확한 2 E/분을 확인한다.

## 실제 성능

`fleet`의 5배 시계에서 로봇 계획 호출 4,626회의 중앙값은 0.037ms, p95는 0.209ms, 최댓값은 6.635ms였다. 같은 구간의 서버 Heartbeat 773개는 중앙값 16.674ms, p95 17.293ms, 최댓값 79.574ms였다. 계획 시간은 RobotService.planStep 한 번의 동기 실행 시간이다. 비동기 길찾기의 대기 시간과 커밋은 이 측정 범위 밖이다.

`followLoad`는 실제 1배 시계에서 같은 Run의 BOT-03 수를 단계적으로 늘렸다. 시설 0개·로밍 적 8마리에서 추종 목적지를 바꾸고 단계마다 약 6초 측정했다. 모든 단계에서 배치한 로봇 전부가 행동 에너지를 사용했다.

| 로봇 | 계획 호출 | 계획 p95 (ms) | Heartbeat 표본 | Heartbeat p95 (ms) |
| ---: | ---: | ---: | ---: | ---: |
| 10 | 1170 | 0.064 | 363 | 16.949 |
| 20 | 2380 | 0.056 | 363 | 17.008 |
| 30 | 3480 | 0.047 | 361 | 17.022 |
| 50 | 6000 | 0.070 | 364 | 17.068 |

출시 수량 상한은 미정이다. 최대 적·시설을 조합한 전장과 모바일 기기의 성능은 별도 측정 대상이다.

## 적용한 Skill

공식 Studio의 rbx-unit-test와 rbx-perf-profiling을 확인했다. 저장소의 기존 테스트 실행기를 사용하고 서버 계획 시간과 프레임 간격을 실제 Play에서 별도로 측정했다. 요청한 외부 Skill 7개의 SKILL.md를 읽기 전용으로 참조했다. [gamedev-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills)

- roblox-luau, roblox-networking, roblox-characters를 따라 엄격 타입과 서버 명령·권위 상태를 사용하고 새 세션에서 캐릭터와 로봇 상태를 재검증했다.
- roblox-physics, roblox-studio-workflow를 따라 보행 프로필의 경로와 충돌을 실제 미게시 Place에서 검증했다.
- roblox-simulator-economy와 performance-optimization을 따라 정본 정수 에너지 장부를 기준으로 공급·차감을 검산하고, 실제 부하별 중앙값과 상위 백분위수를 기록했다.

## R22 적재·납품

위 빌더로 생성한 미게시 Place에서 시험마다 새 Play를 시작하고 서버 fixture에 `r22Harvest` 또는 `r22Collect`를 전달한다. 두 시험 모두 5배 활성 시계를 사용한다. 서버가 로봇의 계획을 커밋한 직후 운반량, 지정 보관함 수량, 현장 재고, 좌표 및 에너지를 기록한다. 생산시설 검색은 시험 어댑터가 담당하고, 생산·수거·입고는 실제 서비스가 처리한다. [Studio 측정값](r22-results.json)

| Studio 시험 | 운반량 변화 | 첫 납품 | 현장 재고 |
| --- | --- | --- | --- |
| BOT-01 목재 채집 | 8 → 10 → 0 | 지정 보관함에 10개 | 두 번째 채집 노드에 6개 |
| BOT-01 같은 종류 FAC-12 두 곳 수거 | 1 → 2 → 0 | 지정 보관함에 2개 | 두 생산 버퍼 모두 0개 |

`check_robot.py`는 같은 revision에서 두 로봇이 같은 완료품을 수거하는 경합, 지정 보관함에 1개만 입고한 뒤 재접속·수동 정지를 거쳐 잔여 3개를 먼저 입고하는 순서, 작업 변경 중 운반물 보존 및 추가 대상의 경로 제한도 검증한다.
