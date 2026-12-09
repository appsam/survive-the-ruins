# PROTO-10 충전 전용 Studio 검증

일반 Rojo 빌드를 먼저 만든 뒤 테스트 코드를 별도의 미게시 Place에 삽입한다.

```sh
rojo build default.project.json -o /tmp/str-charge-product.rbxlx
python3 tests/integration/proto10_charge/build_fixture.py /tmp/str-charge-product.rbxlx /tmp/str-charge-qa.rbxlx
```

Studio에서 Play하고 `Run local charge fixture`를 누른다. 서버 콘솔에서 `[CHARGE]` 로그와 마지막 `PASS`를 확인한다.

R20은 새 Play에서 `Run blocked exit fixture`로 확인한다. BOT-01의 완충과 슬롯 해제 직후 실제 대기점에 장애물을 설치한다. `exit-blocked` 동안 도크 위치, 완충 에너지, 빈 슬롯과 이탈 목적이 보존되어야 한다. 장애물을 제거하는 `exit-reopened` 이후 `exit`와 목재 입고를 확인한다.

- 기존 PROTO-07 맵의 T2-B 시설 좌표, Main의 PathfindingService·바닥·Blockcast·지형 버전, VerticalWorld의 실제 충전소와 Power 공급 포트를 사용한다.
- 설치 아이템을 시험 준비용으로 지급하고 전용 World에서 실제 배치 명령을 호출한다. 두 로봇은 Power 소비 계획으로 8E씩 사용한 상태에서 충전을 요청한다. 발전·저장·충전은 활성 시계 5배로 실행한다. 적 생성과 전체 경제 시나리오는 실행하지 않는다.
- 원본 엔진 waypoint와 Main의 높이 변환을 각각 기록한다. 시설을 긁는 구간, 끝점 오차, 제출·완료 시 월드 리비전과 지형 버전, 배터리·공급량, 예약 순서를 콘솔에서 확인할 수 있다.
- 로봇이 실제 도크에 도착한 상태에서만 에너지가 늘어야 한다. 각 정산에서 배터리 생성·차감과 로봇 지급량을 비교한다. 다른 로봇이 대기하는 동안 첫 로봇이 완충하고 슬롯을 내어줘야 한다. 두 로봇이 대기점으로 빠져나간 뒤 BOT-01의 실제 목재 입고와 BOT-03의 동행 거리 회복까지 확인한다.
- 수정 전에는 유효한 두 끝점과 충분한 배터리에도 접근 waypoint가 시설과 겹쳐 슬롯을 잡지 못한다. 초기 충전 접근을 보정한 뒤에도 도크에서 곧장 작업 경로를 구하면 BOT-01 경로가 충전소 위를 지나는 점프를 포함할 수 있다. 대기점에서 다시 요청한 경로는 실제 통행할 수 있다.
