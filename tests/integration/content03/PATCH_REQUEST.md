# CONTENT-03 공통 연결 요청

기준 합본 `f4fb619c41fe989859feb10ccac889633c08c7ee`. 아래 연결은 공통 파일 소유자의 통합 대상이다.

| 위치 | 요청 및 수락 조건 |
| --- | --- |
| VerticalWorld의 Robot.Ports.producers | `(read, facilityDefinitionId, outputContentId) -> { Robot.Node }`를 연결한다. Building.ids/read로 살아 있는 개방 구역 시설을 고르고, Resource.readProduction 및 Inventory.readItem으로 완료된 버퍼의 일치 스택을 반환한다. 시설 ID, 완료 세대, 실제 접근점, 품목 ID와 수량을 사용한다. Robot.Configure의 기존 payload에 mode=COLLECT, targetId=시설 종류, storageId=지정 보관함, resourceId=선택 출력 필터를 사용한다. 실제 인출은 Resource.planRobotTake의 nil 세대 생산 버퍼 계약으로 처리한다. 예시 연결과 복수 로봇 실행은 같은 폴더의 빌더와 fleet 시험에 있다. |
| Main·VerticalWorld의 B 구역 | D의 최종 장벽·작업점·구역 경계로 B를 연결한다. `barrier(read,"B")`, 지역 접근·시야, 적격 곡괭이/드릴의 상호작용, 저장 복원 직후의 실제 충돌과 지형 버전을 같은 WorldService.region("B") 및 planBarrierHit 계약에 연결한다. A/B 각각 동시 로봇 2대이며 플레이어 도구 타격의 등급·거리·내구도 검사는 기존 계약을 따른다. B 전용 실물 fixture를 가르는 sweep이 잠김에서 막히고 개방 및 재접속 후 통과하는지 확인한다. 시험의 B 좌표는 테스트 전용이다. |
| 방어시설의 실제 소비 입력 | 기존 Power.Facility 수요 포트에 A의 방어시설 유효 공격 구간을 전달한다. 공격 전 시각까지 기존 공급을 정산하고 공급된 공격만 피해를 발생시킨다. 기준 VerticalWorld의 수요 입력은 조명·생산·제작을 연결한다. Power에서 방어 수요와 충전·생산·조명 경합은 단위 회귀로 검증했다. |

D의 조명 표현은 이미 연결된 `live.power().consumption[facilityId]`와 시설 스위치를 함께 사용한다. FAC-21의 실제 PointLight 범위는 24 studs이며 활성 수요는 2 E/분이다. 조명은 적 AI의 입력과 독립이다.
