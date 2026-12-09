# STR-PROTO-10 검증 기록

승인 기반 `a03695fd54f700813aea4b4e5c827c5ee3d16a63` · 브랜치 `feature/proto-10-vertical-slice`.

## 구현 범위

- LOCAL Studio 서버가 PROTO-07의 250×250 맵을 로드한다. 건물 6개와 파밍 및 자원 마커는 정본 ID를 사용한다. Roblox 경로 탐색, 레이캐스트, 충돌 검사, 지역 A 장벽, 배치 시설 및 저장된 엔티티 투영을 연결한다.
- `ServerSession`이 Run별 명령 계획과 시뮬레이션을 연결한다. 캐릭터 준비 실패·미응답과 월드 연결 오류를 재시도한다. 활성 캐릭터를 잃으면 기존 Run의 활성 시간이 멈추며, 준비된 뒤 같은 라우터와 요청 순서를 이어간다. 사망은 기존 영속 전이를 사용한다.
- `VerticalWorld`가 전투·채집·파밍, 제작·설치·수리, 전력과 로봇 의존 포트를 연결한다. 적 보상은 처치 ID에 연결된 Resource·Inventory 계획을 처치와 함께 커밋한다. 기존 R16 경로 펜스와 R17 시설 파괴 드롭 만료를 사용한다. 시험 맵의 활성 적 수에는 정본의 60개 부하 시험 케이스를 선택했으며 출시 상한은 정본의 미정 상태다.
- `GameplayView`가 소유자에게 가방·장착·탄약·시설·로봇을 공개한다. 서버 정본 설정, 저장 레코드와 영수증은 서버에 둔다. 등록된 Studio QA fixture에서만 기존 모의 UI 교환 포트가 사용된다.

## T1 단위·정적 검증

```zsh
rojo build -o build/proto10.rbxlx
python3 tools/generate_data.py --check
python3 tools/validate_catalog.py
python3 tools/validate_world.py
python3 tests/integration/proto07/check_asset.py build/proto10.rbxlx
luau-compile src/server/Main.server.luau src/client/Bootstrap.client.luau > /dev/null
for suite in tests/unit/*/check*.py; do python3 "$suite" build/proto10.rbxlx || exit 1; done
```

- 20개 회귀 스크립트 통과. Luau 모듈 50개 타입 검사, 미해결 require 0건, 순환 0건. Rojo 빌드와 출시 ID 미설정 검증 통과. 정본 11개 JSON 및 생성물 일치.
- 새 PROTO-10 headless 테스트에서 CT-01~09/11 해당 범위의 기존 회귀에 더해 합성 지형으로 파밍 차단·회수, 캐릭터 및 월드 연결 재시도, 설치 비용, 전력 공급과 차감, 야간 웨이브 3개 경계, 인메모리 재접속 및 오프라인 정지를 확인했다. 재료 지급과 시간 이동은 테스트 내부 fixture에서만 사용했다.

## T2 미게시 Studio

| 구분 | 실행 | 실제 결과 |
| --- | --- | --- |
| 일반 PC | 무지급 시작 → 실제 아바타 이동 → `E` 파밍 → 모두 줍기 → `I` 가방 | 250×250, 6건물, DAY 1, 초기 가방 0/12. 최종 빌드에서 `S01-BL03-FLOOR-01` 구급상자 1개를 회수해 가방 1/12 확인. 앞선 빌드에서 쇠지렛대 1개, 내구도 103을 확인. 양쪽 모두 실제 적의 피해를 받았다. |
| PC 실패·복구 fixture | 별도 Studio Play에서 서버 명령으로 엔진 캐릭터를 제거 | `LOADING → ACTIVE`, 캐릭터 재생성, 기존 위치에서 약 `0.14` studs 이내로 복귀. 지역 A 잠금과 실제 장벽 충돌 확인. |
| PC 일반 전체 경로 | 별도 일반 플레이에서 이어서 검증 시도 | 파밍 후 사망한 실행이 있었다. 첫 무기·음식, 채집·전투, 제작대·보관함·바리케이드, 야간 방어 3웨이브, 저장·재접속을 일반 플레이 한 흐름으로 완주하지 못했다. |
| 고급 엔진 플레이 | 미완료 | 실제 BOT-01 운반·입고, BOT-03 방어·동행, 충전 경쟁, 월드 실제 개척·시험 보스 및 시설 만료 경합의 엔진 종단 검증이 남았다. 전력과 재접속의 headless 결과만 확보했다. |
| 모바일 | 미검증 | 해당 테스트 인스턴스는 PC 입력으로 실행됐다. Studio 도구로 시뮬레이션 바를 확인했으나 대상 인스턴스의 모바일 프로필 선택과 터치 입력을 검증하지 못했다. |
| 외부 환경 | 미실행 | 실제 DEV/PROD, 실기기 및 Marketplace. 로컬 저장은 프로세스 내 Fake DataStore를 사용했다. |

최종 PC 실행은 GameId와 PlaceId 0, `Proto08Fixture` 부재, 클라이언트 `RuntimeData` 미노출을 확인했다. Play 중지 후 Lease 해제를 확인했다. [Studio 콘솔](studio-output.txt)

## 재현 파일 및 영상

- `STR-PROTO-10.rbxlx` SHA-256 `2d5e3e1932f614749ed2c89d76c6779914ecd072651c57e6d13d6aa1e1071e1d`. 검증에 사용한 Rojo 산출물.
- `pc-submit-loot.mp4` SHA-256 `b4e03107407b89abd75a47b44139d88cb116f7c0e3d4cfbb42c35c3650e634c1`. 일반 플레이 영상.
- `pc-native-avatar-recovery.mp4` SHA-256 `1af8205d86d8dd79069fb529fc8d83bb7d27a8181d3a5c099a61f94ef67e80e5`. 별도 캐릭터 제거 fixture.
- 영상, 캡처 manifest, 타이밍, 회귀 전체 로그와 빌드는 작업 첨부에 보존했다. 종료된 첫 시도의 임시 녹화 두 개는 Studio가 지웠으며, 해당 시도는 T2 합격 근거에서 제외했다.

**판정** · T1 PASS. T2 미통과. 전체 통합 게이트 미충족.
