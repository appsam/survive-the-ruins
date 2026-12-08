# CORE-03 월드, 활성 시간과 시뮬레이션

기준 문서는 [104절 공통 개발 계약](https://app.notion.com/p/4300842d874f81669536cfbcb887a1d9)과 [105절 CORE-03](https://app.notion.com/p/4300842d874f81d4a788dbe8714d27e0)이다. 시간과 개척 수치는 CORE-01의 생성 데이터에서 읽는다.

- `WorldService`는 현재 WorldId·RunId·세션·lease에 묶인 읽기 전용 `WorldContext`를 제공한다. 권위 변경은 현재 phase와 revision을 확인하고 CORE-02 Coordinator의 일괄 커밋을 사용한다.
- `WorldClock`는 활성 구간의 단조 시계 차이만 누적한다. DAY 1에서 시작하며 낮 540,000 ms와 밤 180,000 ms를 순서대로 진행한다. 스케줄러는 활성 시간 기준 기한을 보관하고, 개척 회복을 재개할 때 정지 중 경과 시간을 적용하지 않는다.
- 시작 구역 S는 열려 있다. A·B의 장벽은 정본의 등급과 HP 및 회복 규칙을 읽으며, HP가 0이 된 장벽은 해당 Run에서 열린 상태를 유지한다. C·D는 잠긴 상태로 표시된다. 지형 충돌과 공격의 유효성 확인은 해당 도메인이 연결한다.
- 공간 인덱스는 서버의 위치 조회에 사용한다. 경로 요청은 동일 키의 새 요청·대상 무효화·Run/세션/phase 및 리비전 변경으로 폐기할 수 있다. 비동기 어댑터가 돌려준 경로를 소비할 때 현재 권위를 다시 확인한다. 도메인에서 후속 대기가 필요하면 사용할 시점에 대상 유효성을 다시 검사한다.
- `Main.server.luau`의 Studio 로컬 세션은 DAY·낮밤·phase·개척 상태를 `Workspace.WorldView`에 투영하고 Lighting을 갱신한다. Studio 스폰의 높이 0과 조명 표시 시간 06:00–18:00은 테스트 표현값이다. 공개 서버는 저장 권위가 연결되기 전까지 `AWAITING_AUTHORITY`로 대기한다. 종료 후 복원은 저장 어댑터가 연결되는 범위에서 검증한다.

## 검증 명령

```sh
python3 tools/generate_data.py --check
luau tests/unit/core01/check_modules.luau
rojo build --output build/core-03.rbxlx
python3 tests/unit/core01/check_data.py build/core-03.rbxlx
python3 tests/unit/core03/check_place.py build/core-03.rbxlx
```

CORE-03 검사는 빌드된 서버 Script와 require 경로를 검사하고, CORE-02 회귀와 CT-05/07/09의 CORE-03 시나리오를 실행한다. 시계·경로 응답의 경계와 경쟁 상태는 테스트 포트로 재현한다.

임시 로컬 Place의 실제 Studio Play에서 서버 `WorldView`가 DAY 1·낮과 S 개방·A/D 잠금을 표시했다. 시험 캐릭터의 HP를 0으로 바꾼 뒤 `DEAD_PENDING`을 확인했다. 2초 대기 전후 활성 초는 14로 같았고 캐릭터가 자동 리스폰하지 않았다.
