# R01 전력·충전 계측 · 네이티브 Studio 검수

**두 화면에서 정상 수치 → 오래된 구간 숨김 → 새 구간 수치 복구를 확인했다.** b910e78의 일반 제품 Place SHA-256은 `390944db8000da97027caaa012cc3c3a180de50f626308a6f85f46b1459ca93f`다. macOS Roblox Studio의 미게시 로컬 Place, 정식 RuinsDistrict, 기존 LOCAL 메모리 저장을 사용했다. UI와 계측의 원본은 실제 클라이언트와 서버다. 이전 UI 영상은 다시 제작하지 않았다.

|검수|권위 시간과 화면 결과|자료|
|---|---|---|
|전력 탭|실제 발전 100 E/min·소비 10 E/min. 로컬 소비자에게 종료 43209ms의 동일 구간을 계속 전달했다. owner 시계 45009ms에서 나이 1800ms가 되어 No meter reading으로 전환했다. 새 구간 46792ms가 확인된 뒤 같은 수치가 복구됐다.|[13초 조작 화면](power.mp4) · [30개 관측](power.json)|
|로봇 탭|실제 FAC-20이 POWERED이고 로봇이 DOCKED/CHARGING일 때 Actual draw 0.042~0.043 E를 표시했다. 로컬 GameplayView 소비를 잠시 보류한 동안 owner 시계는 69008ms까지 진행했다. 종료 67608ms의 구간 나이가 1400ms에서 Actual draw No meter reading을 표시했다. 로봇은 도킹·충전을 계속했고, 새 구간 71741ms에서 0.042 E로 복구됐다.|[10.7초 조작 화면](charge.mp4) · [22개 관측](charge.json)|
|수정 전 비교|같은 방식으로 승인된 이전 제품의 종료 48807ms 구간을 유지했다. owner 시계 52007ms로 나이 3200ms가 된 뒤에도 발전 100·소비 10 E/min이 남아 있었다.|[이전 동작 대조](control-power.json)|

## 관측 방법

기존 전용 robot-setup fixture에서 발전기·배터리·충전소와 작업 로봇의 위치·연료·초기 에너지를 준비했다. 충전 요청은 실제 GUI 버튼 입력으로 실행했다. 별도 출력 Place의 **클라이언트** GameplayView 수신 경로에서만 지연을 유도했다. 전력 시험은 정상 패킷에서 이미 받은 power 구간을 반복 전달했고, 충전 시험은 UI 소비자에게 새 GameplayView를 잠시 전달하지 않았다. 실제 서버 정산·충전·FULL/DELTA 전송은 계속됐다. 지연을 해제한 뒤부터는 변경 없는 실제 패킷을 전달했다. 이 지연은 재현을 위한 시험 조건이다.

로그의 rawEnd/rawRev와 meters는 계속 수신된 서버 자료, deliveredEnd/deliveredRev는 시험 소비자에게 전달한 경계다. confirmedWindow는 제품이 화면에 사용한 구간이다. authorityMs는 실제 수신한 owner FULL/DELTA의 활성 시간이며, display는 당시 실제 GUI 텍스트 노드에서 읽은 값이다. 정상 스트림에서는 FULL보다 앞선 계측 패킷이 도착할 수 있어 rawEnd와 confirmedWindow는 다를 수 있다. 검사기는 실제 사용한 confirmedWindow가 권위 시각보다 미래이거나 1300ms보다 오래된 수치를 정상으로 세지 않는다. 해당 시험에서 정상 구간에 수치가 나타났고, 지연을 해제한 후에는 최신 확인 구간으로 돌아왔다.

로그 재검사는 저장소 루트에서 `python3 tests/integration/ui_implement01_r01/check_studio_trace.py`로 실행한다. 격리 Place의 재현 도구는 `tests/integration/ui_implement01_r01/build_delay_probe.py PRODUCT NEW_OUTPUT tests/integration/ui_implement01/build_fixture.py`다. 검증한 D 전용 Studio의 Play를 멈추고 로컬 파일 저장 후 정상 종료했다. 실기기 성능 및 출시 승인은 이 두 경로의 기능 검수 범위 밖이다.
