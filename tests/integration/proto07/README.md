# PROTO-07 로컬 Studio 검사 및 통합 요청

## 실행

Frozen Base는 `68f9923af156cd105e7d9581cc90cf1679189aa5`다. 저장소 루트에서 실행한다.

```sh
mkdir -p build
python3 tools/generate_data.py --check
rojo build default.project.json --output build/core06.rbxlx
python3 tests/unit/core06/check_base.py build/core06.rbxlx
python3 tests/unit/review_fix03/check_review.py build/core06.rbxlx
python3 tests/integration/proto07/check_asset.py build/core06.rbxlx
rojo build tests/integration/proto07/studio.project.json --output build/PROTO07-Asset-QA.rbxlx
```

`PROTO07-Asset-QA.rbxlx`를 로컬 Roblox Studio에서 열고 **Play**를 누른다. 기본 아바타로 이동할 수 있다. **B**는 맵 전경을 전환한다. Output에서 `locked gate PASS`가 나온 다음 **G**를 누르면 통행 검사 경로를 따라 걷는다. 개척 검사는 Play를 다시 시작할 때 초기화된다.

| 계약 범위 | 기대 결과 | 실제 결과 |
| --- | --- | --- |
| CT-05 · 맵 | 닫힌 상태에서 장애물 충돌 및 우회 차단. 개방 후 물리 통행 및 노드·파밍 위치 접근 | 두 경로 설정 모두 닫힌 경기장 도달 실패, 아바타 실충돌, 모의 개방 후 진입 PASS. 파밍 자리 28곳과 자원 노드 4곳 접근 가능. [Studio Output](studio-output.txt) |
| CT-10 · 맵 | 주택 3개, 식료품점 1개, 정비소 1개, 창고 1개 실진입·퇴장, 출발점으로 복귀 | Studio 아바타 6건물 출입 및 복귀 PASS. 벽 테스트와 플레이어·로봇 후보 경로 PASS. 로봇 후보는 반경 3 studs, 높이 5 studs, 점프 비활성 설정으로 검사했다. [Studio Output](studio-output.txt) |
| CT-11 · 맵/에셋 | 개발 식별자, 정본 참조, 출시 좌표 및 테스트 스크립트 격리, 원본 권리·해시 기록 | `DEV-PROTO-07`은 ServerStorage에만 있고 임시 Place에서만 Workspace에 복제된다. 정본 생성물 검사, 서버 배치·참조 검사, Rojo 빌드 및 CORE-06/Review Fix 03 PASS. [매니페스트](../../../assets/manifest/prototype-map.json) |

실행 환경은 macOS Roblox Studio의 미게시 로컬 Place(`PlaceId=0`, `GameId=0`)다. 아바타 이동·충돌·PathfindingService는 실제 엔진이다. 개방은 격리된 테스트 신호로 모의했다. 보상, 리필, 보스 전투, 로봇 AI, 권위 저장은 도메인 통합 검사 대상이다.

## 통합 담당 요청

- 로컬 프로토타입을 선택할 때 `ServerStorage.ServerAssets.prototype["DEV-PROTO-07"]`을 Workspace에 복제해 사용한다. `MapProbe.server.luau`가 미게시 Studio Play 가드와 조립 예시를 제공한다. 250×250 좌표는 프로토타입에서만 사용한다. 건물·노드·파밍 참조 ID는 해당 맵 세션 안에서 해석한다.
- Region A 복원 결과 또는 성공한 신규 커밋 뒤의 권위 상태가 `OPEN`인 경우 `BossArena.ExpansionBarrier`를 제거하고 맵의 `RegionAOpen` 표시를 갱신한다. 시뮬레이션과 파밍의 접근 판정은 기존 월드 권위를 사용한다. 임시 `BarrierFixture`는 로컬 검사 전용이다.
- 건물의 `BuildingType`, `LootSites`의 `LootSiteId/Kind`, `ResourceNodes`의 `NodeId/NodeType`, `BossArena`의 `BossId/RegionId`를 각각의 실제 서비스 연결에 사용한다.
