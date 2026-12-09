# R21 서버 경로 포트 통합 요청

대상 세션 A. 기준 합본은 `ea4fde073d8e6d7d0736aeb7c89749eafa3443ac`이다.

- `VerticalWorld`의 `Robot.new`에만 `requestWalkPath(context, id, from, to, validate)`를 연결한다.
- `WorldService.requestScopedPath`와 `PathQueue`는 `ROBOT_WALK` 선택 프로필을 큐의 계산 어댑터로 전달한다. 제출·계산 완료·수령 시 R16 권위 검증과 지형 검사를 유지한다. 기존 일반 요청의 전역 리비전 검사, 공유 용량, 타임아웃 및 취소를 유지한다.
- `Main.computePath`는 이 프로필에서만 `PathfindingService:CreatePath({ AgentCanJump = false })`로 계산한다. waypoint의 바닥 좌표에는 시설 배치와 같은 3 stud 중심 높이 오프셋을 적용한다. RobotService는 끝점을 검증하고 실제 이동 구간에서 기존 충돌 검사와 에너지 차감을 적용한다. 적과 일반 요청에는 기존 설정과 높이 변환을 적용한다.
- 같은 Place에서 `tests/integration/proto10_mixed_charge/build_fixture.py`의 프로필 오버레이를 사용해 공통 변경을 재현할 수 있다. 오버레이의 로그·시계·장애물 주입은 테스트 전용이다. 합본에서는 아래 README의 두 시나리오를 다시 실행해 실제 서버 연결을 확인한다.
