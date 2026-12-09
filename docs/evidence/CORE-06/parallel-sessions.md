# 병렬 개발 기준

네 세션은 총괄의 CORE-06 독립 리뷰와 최종 Frozen Base 확정 후 같은 승인 커밋에서 시작한다. 아래 검증 경로는 각 태스크의 소유 경로이며, 실제 개발과 태스크별 테스트는 착수 후 수행한다. [105절 개발 태스크](https://app.notion.com/p/4300842d874f81d4a788dbe8714d27e0)

| 세션과 순서 | 파일 소유권 | 공통 인터페이스와 모의 포트 | 검증과 통합 지점 |
| --- | --- | --- | --- |
| A · PROTO-01 → PROTO-02 | `src/server/services/PlayerService.luau`, `CombatService.luau`, `EnemyService.luau`, `tests/unit/proto01/`, `tests/unit/proto02/` | `WorldService` 권위와 활성 시계, `Coordinator.ReadPort`, Player/Combat/Enemy 소유 계획, 인벤토리 내구도·탄약 계획. 단위 테스트에 모의 적·자원 대상, 경로, 시계를 주입한다. | CT-04/05/07. 명령 계획 등록, Combat/Enemy 결과, 사망 이벤트의 `beginDeath` 연결은 공통 통합 지점에서 확인한다. |
| B · PROTO-03 → PROTO-04 | `src/server/services/ResourceService.luau`, `CraftingService.luau`, `BuildingService.luau`, `tests/unit/proto03/`, `tests/unit/proto04/` | 정본 콘텐츠·레시피·노드, `Inventory.plan`, Resource/Crafting/Building 계획, `Inventory.Access`. 모의 도구·접근·전력·시간을 쓴다. | CT-02/03/05/06. 파밍 지급, 재료 차감·제작물 지급, 건설·수리의 소유 계획을 하나의 ChangeSet에 합성한다. |
| C · PROTO-05 → PROTO-06 | `src/server/services/PowerService.luau`, `RobotService.luau`, `tests/unit/proto05/`, `tests/unit/proto06/` | Power/Robot 소유 계획, `Inventory.plan`, `WorldService.planBarrierHit`, `PathQueue.Compute`, 활성 시계. 모의 경로·배터리·운반 대상·툴 포트를 쓴다. | CT-05/06/07. 에너지 차감, 운반 소유권, 개척과 늦은 경로의 권위를 각각 검증하고 합성한다. |
| D · PROTO-07 → PROTO-08 | `src/server_assets/prototype/`, `assets/source/prototype/`, `assets/manifest/prototype*`, `tests/integration/proto07/`, `src/client/`, `tests/unit/proto08/`, `tests/integration/proto08/` | 공개 ContentDisplay·Protocol·StateSync와 서버 월드 표현 경계를 사용한다. UI 테스트에 모의 CommandResult/StateSync, 월드 검증에 로컬 Studio 장면을 쓴다. | CT-02/04/05/08/10/11. 실제 Studio에서 맵·좌표·클라이언트 조작과 권위 응답을 확인한다. |

모든 세션의 공통 회귀 명령은 `python3 tools/generate_data.py --check`, `rojo build default.project.json --output build/core06.rbxlx`, `python3 tests/unit/core06/check_base.py build/core06.rbxlx`다. 새 태스크의 단위 테스트는 각 소유 테스트 경로에서 추가한 실행 진입점으로 검증한다. 기존 모의 저장소는 `tests/unit/core05/FakeDataStore.luau`, 합성 예시는 `tests/unit/core06/integration_spec.luau`에 있다.

공통 `Main.server`, `ServerSession`, Router, Protocol, ChangeSet, 저장 스키마, 정본 데이터 및 `default.project.json`은 통합 담당이 검토한다. 개별 세션은 소유 영역에서 구현하고 새 계획·검사 포트의 등록을 통합 지점에 요청한다. 상위 통합은 네 마지막 작업 검토 후 PROTO-09에서 진행한다.
