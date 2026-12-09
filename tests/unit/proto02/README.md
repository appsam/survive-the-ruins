# PROTO-02 검증 및 통합

기준은 `9b6986077670e48121a073a2601bda66cd7bd5b6`과 [105절 PROTO-02](https://app.notion.com/p/4300842d874f81d4a788dbe8714d27e0)다. 정본 월드 규칙과 원장 51~54절을 적용한다. 시험 보스 범위는 A 채굴 파괴자의 기본 공격과 격노, 진입·이탈·복원·재등장·보상이다. 전체 공격 패턴과 B 보스는 CONTENT-01 범위다. [기획 기준서 102절](https://app.notion.com/p/4300842d874f81a49605fc84c7e7380f) · [공통 개발 계약 104절](https://app.notion.com/p/4300842d874f81669536cfbcb887a1d9)

## 실행과 결과

```sh
python3 tools/generate_data.py --check
rojo build default.project.json -o /tmp/str-proto02.rbxlx
python3 tests/unit/review_fix03/check_review.py /tmp/str-proto02.rbxlx
python3 tests/unit/proto_ports/check_ports.py /tmp/str-proto02.rbxlx
python3 tests/unit/proto01/check_proto.py /tmp/str-proto02.rbxlx
python3 tests/unit/proto02/check_enemy.py /tmp/str-proto02.rbxlx
```

| 계약 | 실행한 검증 |
| --- | --- |
| CT-04 | Walker가 HP·공격 주기·대상별 피해를 따르고 벽을 통과해 타격하지 않는다. 실제 Combat 비용·적 HP·드롭이 같이 커밋된다. 중복 요청과 부수효과 실패를 검증했다. |
| CT-05 | 일반 적 처치 후 4분 활성 시간, 웨이브와 활성 수 분리, 시험 보스 개척·전장 조건, 처치·전리품 중복 차단, 전장 공석을 기다리는 재등장을 검증했다. |
| CT-07 | 화면 밖 시설·로봇 피해, 아침 생존 적 유지, 침공·적·보스·플레이어의 재접속 복원, 정지·이전 권위의 경로 차단, 치명타 방어구 마모와 사망의 단일 영속 전이를 검증했다. |

Luau는 실제 Enemy·Combat·Player·Inventory·World·PathQueue·WorldSession과 Fake DataStore를 사용했다. Robot·Building의 대상과 피해, Resource의 보상 메타데이터, 맵·경로 입력은 모의 포트에서 공급했다. R01~13과 PROTO-01 회귀, 신규 8개 시나리오, 정본 생성물, Rojo와 Luau 타입·순환 검사도 통과했다.

Roblox Studio `0.749.0.7491426`의 동일 프로젝트 로컬 QA Place에서 `studio_path_probe.luau`를 실행했다. Play 서버에만 A 모듈과 임시 바닥·벽을 올렸다. 실제 PathfindingService가 구한 경로를 WorldService와 EnemyService가 따라갔고, 실제 Raycast로 벽과 사거리를 검사한 뒤 PlayerService가 HP 100에서 90으로 반영했다. 실행 중 만든 객체를 제거하고 Play를 종료했다. 시험 경로에는 제품 맵과 다른 세션의 런타임 서비스가 포함되지 않았다.

```text
[PROTO02 STUDIO] PASS paths=1 detour=true crossed=true hp=90 activeMs=5200
```

## 통합 포트

- 월드가 교체될 때마다 새 `EnemyService.new`를 사용한다. `service.combat`을 기존 `CombatService.planners`의 적 포트로 전달한다. WorldClock을 진행한 후 같은 서버 턴에 현재 context로 `service.step`을 호출한다. 사망 계획을 반환하면 같은 월드와 operationId로 `PlayerService.dispatchDeath`에서 기존 `WorldSession.beginDeath`를 호출한다. 저장 재시도는 WorldSession이 담당한다.
- Robot·Building은 서버 위치와 유효 HP를 제공하고 자신이 소유한 피해 계획을 반환한다. 맵은 지역·전장 판정, 통행·공격 선분 검증, 스폰 지점과 필요 시 침공 집결지를 제공한다. 일반 적이 벽에 막혀 우회로를 잃은 경우 공격 가능한 플레이어 바리케이드 ID만 반환한다. 침공 적은 저장된 집결점으로 이동하고, 침공이 끝난 뒤 일반 감지·복귀 조건을 사용한다.
- Resource 보상 포트는 여러 처치의 고정 ID, 아이템과 활성 시간 만료값을 받아 Resource·Inventory 계획을 함께 반환한다. 실제 아이템은 Inventory가 소유한다. 보스 최초 설계도는 `EnemyService.hasBlueprint`를 사용한다. 모든 계획은 현재 리비전에서 외부 I/O 없이 생성한다. 테스트 시드, 스폰 지점, 활성 수용량은 composition root가 제공한다. 출시 활성 적 상한과 야간 종류 가중치는 미확정이다.

## PATCH_REQUEST

1. **서버·맵 통합** — 새 World/Router 바인딩과 시뮬레이션 호출 위치에 Enemy·Combat·Player를 등록하고 실제 맵·NPC, Robot·Building 피해, Resource 보상 계획을 연결한다. 월드 교체 때 기존 스케줄과 길찾기 응답을 폐기한다. PROTO-02의 Studio 시험은 해당 연결부를 격리해 실행했다.
2. **RISK-PATH-01 진행성** — 200ms 전력 리비전 변경 후 늦게 완료된 경로 3건이 폐기되는 것을 기존 WorldService와 모의 지연으로 재현했다. 관련 갱신을 멈추면 다음 유효 경로의 이동을 확인했다. 적·다수 로봇·전력 정산을 함께 실행하는 통합 테스트에서 지연 분포와 목적지 도달을 측정한다. 진행성 문제를 고칠 때는 Run·nonce·lease·phase와 대상·원점·장애물 유효성을 유지하며, 상태 커밋은 최신 월드 리비전에서 검증한다. 공통 경로 응답의 권위 범위 변경은 독립 검토 대상이다.
