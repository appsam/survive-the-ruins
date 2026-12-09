# PROTO-04 검증 및 연동

승인 기준은 `1b2532d574350f7a6d625f556fb7c5882876697d`다. 제작·설치·수리의 재료, 출력, 대기 시간, HP와 전력 수요는 기존 정본을 읽는다.

```sh
python3 tools/generate_data.py --check
rojo build default.project.json -o /tmp/str-proto04.rbxlx
python3 tests/unit/proto04/check_crafting.py /tmp/str-proto04.rbxlx
python3 tests/unit/proto03/check_resources.py /tmp/str-proto04.rbxlx
python3 tests/unit/proto_ports/check_ports.py /tmp/str-proto04.rbxlx
python3 tests/unit/review_fix03/check_review.py /tmp/str-proto04.rbxlx
```

| 계약 | 검증 범위 |
| --- | --- |
| CT-02 | 가방 우선 차감, 접근 가능한 인접 보관함의 원천 기록, 환불·부분 수령, 장비 잠금과 ID·장전량 보존, 파괴 내용물과 R13 빈 드롭 정리 |
| CT-03 | 비용 없는 실패, 한 제작대당 한 작업, 취소·완료·수령 경합, 설치 원가 스냅샷과 칸별 충돌, 철거 정수 환불, 현장 수리 피격·입력 중단 |
| CT-06 | 기존 수요 구간 정산, 정전·재공급, 완료품의 Inventory·Robot·Power 초기화, 빈 Run에서 정본 파밍으로 BOT-01·BOT-03 제작 |

테스트는 실제 CommandRouter, WorldService, InventoryService, ResourceService를 사용한다. 맵 검증, 피격 입력, C의 공급 구간과 로봇 생성 계획은 모의 포트로 실행한다. 성장 경로 검증은 승인 파밍 표에서 테스트 난수로 필요한 품목을 선택하고, 빈 가방에서 생산·설치·수령을 거친다.

## 서버 연결

- `CraftingService.planCommand`에 `Craft.*`를, `BuildingService.planCommand`에 구현된 `Build.*`를 등록한다. 건설 격자 좌표는 시설 발판의 시작 칸이다. 맵 포트는 승인 지면, 정적 충돌과 구역 개방을 확인한다. Building은 설치 시설끼리의 발판 충돌을 확인한다.
- `Building.powerFacilities(read, Crafting.powerDemand)`를 C의 시설 읽기에 사용한다. 호스트는 C의 공급 구간을 `Crafting.planPowerSlice`에서 제작 진행과 합성해 커밋하고, 현재 활성 시각까지 정산한 후 시설이나 전력 수요를 변경한다. 최초 공급 계획이 활성 시계 기준을 설치한다. 무전력 제작대는 `planStep`으로 진행한다.
- 로봇 완료에는 C의 `RobotService.planCreate`를 전달한다. Robot·Power 계획은 실제 Inventory 신규 지급과 같은 리비전에서 커밋한다. 시설 철거·파괴에는 `PowerService.planDisconnect`를 전달한다.
- 현장 수리와 철거 진행은 서버 입력 소유자가 `planStepAction`에 유효한 유지 상태를 전달한다. 해제·중단에는 `held=false` 또는 취소를 사용한다. 실제 설치물 배치와 입력 등록은 서버 통합에서 연결한다.

## PATCH_REQUEST

파괴된 시설 속 휴대 로봇은 원래 아이템·RobotId·에너지를 보존하는 별도 회수 드롭으로 옮긴다. 일반 내용물은 10분 만료와 R13 정리를 적용한다. 휴대 로봇에도 같은 만료를 적용하려면 Inventory 아이템·로봇 인덱스와 Robot·Power 레코드를 원자적으로 종료하는 공통 계획이 필요하다.
