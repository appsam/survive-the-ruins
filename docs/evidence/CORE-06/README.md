# CORE-06 후보 검증

시작 커밋은 `425c99af609eb7172776089393528af4cc82e16a`다. 승인된 선행 커밋을 로컬 `develop`에 fast-forward한 뒤 `feature/core-06-frozen-base`에서 검증했다. 프로토콜·저장 스키마·정의·맵 버전은 모두 1이다. 공통 권위와 서비스 계약은 [공통 포트](contracts.md), 후속 작업의 파일 소유권과 검증 지점은 [병렬 개발 기준](parallel-sessions.md)에 기록했다. 초기 상태 복구와 이벤트 전달의 최종 검증은 [R08·R09 연결부 보완](review-fix-03.md)에 있다.

## 로컬 검증 결과

| 확인 | 결과 |
| --- | --- |
| CORE-01 및 CT-01 | 정본 파일 해시, 생성물 바이트, ID·참조·레시피 검증 및 Rojo의 공개/서버 분리 통과. 콘텐츠 137종, 레시피 85개, 파밍 품목 106종, 수리 64종, 건물 66개, 노드 188개, 파밍지점 314개, 상품 23개, 업적 30개 확인. |
| CORE-02~05 및 R01~07 | 선행 회귀 전체 통과. |
| CT-02/07/08 | 승인된 초기 상태와 가방, 신규·기존 Run, DAY/NIGHT, 사망 전이, 복원 및 새 Router 세션 통과. |
| CT-09 | 저장 호출 대기 중 독립 watchdog 실행, 60초 장애 정지, lease 만료와 새 epoch, 오래된 명령·계획·경로 무효화 통과. Clock 샘플과 Context 조회 사이의 만료 및 시뮬레이션 최종 커밋 직전의 만료를 각각 확인. |
| CT-11 | 로컬 전용 환경 게이트, 스키마 버전, 저장 및 상품 모의 포트 격리 통과. |
| Luau 및 Rojo | 서버·공개·클라이언트 모듈 33개의 타입 검사 통과. 미해결 require·순환 의존성 0건. 서버와 클라이언트 엔트리 포인트 컴파일 및 Rojo Place 빌드 통과. |

## Studio Play

macOS Roblox Studio `0.749.0.7491426`에서 게시되지 않은 `CORE06-Studio-Final.rbxlx`를 Play로 실행했다. [Studio 콘솔 증빙](studio-output.txt)

| 항목 | 실행 방법과 관측 결과 |
| --- | --- |
| 플레이어와 클라이언트 | 실제 Player와 Humanoid를 로드했다. 빈 가방 12칸, DAY 1, HP 100과 초기 전체 상태가 실제 LocalScript에 전달됐다. 실제 RemoteEvent로 퀵슬롯 2를 선택해 응답과 갱신된 상태를 확인했다. |
| 사망·리스폰 | 서버의 실제 Humanoid HP를 0으로 만들어 `DEAD_PENDING`과 클라이언트 HP 0 수신을 확인했다. 활성 시간이 정지했고 자동 리스폰이 발생하지 않았다. |
| 종료 | Studio Play를 Stop하여 `CLOSING`과 Fake DataStore의 `LEASE_RELEASED` 로그를 확인했다. |
| 주야·복원·재접속 | Studio 서버에서 검증 스크립트로 정본 낮·밤 경계를 통과했다. 같은 메모리 저장소에 새 세션으로 다시 연결해 기존 Run, 사망 상태, 활성 시간과 권리를 복원했다. 활성·벽시계는 테스트 주입값을 사용했다. |
| 저장 장애·권위 상실 | 같은 Studio 서버에서 쓰기 일시 중단, watchdog, 정확한 60초 경계, lease 인수, 지연 응답, 커밋 직전 만료를 재현했다. 저장소는 Fake DataStore다. |
| 데이터 격리 | 실제 클라이언트에서 RuntimeData, SaveSchema, SaveService, MemoryDataStore에 접근할 수 없음을 확인했다. |

Play 프로세스가 끝나면 메모리 저장소도 종료된다. 별도 Roblox 클라이언트 프로세스의 네트워크 재접속 및 Play 프로세스 재시작 간 영속 저장은 미검증이다. **DEV 실측은 BLOCKED** 상태다. 승인된 DEV Universe/Place 및 API 접근이 없으며, 운영 DataStore와 실제 Marketplace는 이번 검증 범위에 포함되지 않는다. 정본의 DEV 및 PROD 상품 ID는 비어 있다.

## 실행 명령

저장소 루트에서 실행한다. Mac에 설치된 Rojo 7.7.0 CLI를 사용했다.

```sh
python3 tools/generate_data.py --check
luau-analyze src/server/config/RuntimeData.luau src/shared/definitions/ContentDisplay.luau tests/unit/core01/check_modules.luau
luau tests/unit/core01/check_modules.luau
mkdir -p build
rojo build default.project.json --output build/core06.rbxlx
python3 tests/unit/core01/check_data.py build/core06.rbxlx
python3 tests/unit/core06/check_base.py build/core06.rbxlx
python3 tests/integration/core06/build_probe.py build/core06.rbxlx build/core06-studio-probe.rbxlx
open -a RobloxStudio build/core06-studio-probe.rbxlx
```

Studio에서 Play를 시작하고 콘솔의 `CORE06 PROBE` 및 `CORE06 STUDIO` 출력을 확인한다. 로컬 테스트 서버의 승인된 Play 인스턴스에서 실제 Humanoid HP 0을 주입한 뒤 사망과 시간 정지를 확인하고 Stop한다. 검증용 스크립트는 임시 Place에만 추가된다.
