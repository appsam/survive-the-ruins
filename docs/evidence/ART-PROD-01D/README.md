# ART-PROD-01D · S01 Studio 검토 후보

[PC·모바일 전후 비교](comparison.html) · [PC 조작 영상](studio/after/pc-controls.mp4) · [iPhone 13 시뮬레이터 터치 영상](studio/after/mobile-controls.mp4)

A가 지정한 기준 `563438cb2bb3571139d1497c34b85fc125af7a0c`에서 `feature/art-prod-01d-ui`로 분기했다. 제출 대상은 메인 HUD, 가방·장비, 제작 인터페이스다. 시각 디자인의 승인자는 사용자다.

| 화면 | 실제 제품에서 바뀐 동작과 표현 |
| --- | --- |
| HUD | 체력·포만감 계기, 주야 다이얼, 장탄·재장전, 5개 퀵슬롯을 장비 형태로 구성했다. 선택·파손 상태와 누름 피드백을 표시한다. |
| 가방·장비 | 실제 보유물 타일을 누르면 선택한 모델 렌더, 수량, 확인된 내구도, 장착 상태와 사용 가능한 명령이 함께 보인다. 빈 가방과 미확인 내구도를 별도 처리한다. |
| 제작 | 제작할 물건과 필요 재료를 각 모델 이미지로 표시한다. 가방·보관함 수량과 부족 여부가 밝은 재료 명세에 나타나며 기존 서버 명령으로 제작·수령한다. |
| 월드 표현 | 일몰의 따뜻한 색과 야간의 푸른 주변광, 실제 전력으로 켜지는 시설 조명, RUNNING 계측에만 반응하는 발전기 표시등, 작업 로봇·전투 효과를 구현했다. 24-stud 플레이어 시야 및 설치등의 소비·가동 판정은 기존 게임 계약을 따른다. |

### 제품과 검수 장면

`Product.rbxlx`는 D 클라이언트를 포함해 Rojo로 빌드한 제품이다. `S01-Studio-Review.rbxlx`는 같은 클라이언트에 B의 실제 S01 메시와 로컬 시험 준비 도구를 포함한 미게시 Place다. 가방 초기 상태, 시간과 위치는 fixture에서 맞추고, 이후 클릭·터치는 실제 GUI와 서버 명령 경로를 사용한다. 검수 Place에서 Play를 누르면 S01에서 가방, 작업대, 제작서를 조작할 수 있다. 키보드의 작은따옴표 키는 시험용 밤(568초), 역슬래시 키는 낮(240초)으로 설정한다. B 모델의 정식 제품 매핑은 A 통합 범위다.

- B 환경은 커밋 `18bc45e0`의 실제 S01 GLB를 사용했다. 건물 6동·노드 14개·루팅 위치 28개를 대조했고 위치 오차는 0.0001 stud 미만이었다. 모바일에서 최초 반입이 메시 예산을 초과해 전용 검수 로더가 렌더 데이터를 베이크한 뒤 작업용 메시를 반환하도록 수정했다. [좌표·해시](audit.json) · [최초 오류](iphone13-first-failure.log) · [수정 후 실제 Play](iphone13-opaque-ready.log)
- C 인계 커밋 `3688e9d9`의 12개 Blender 원본에서 렌더한 PNG를 제품 아틀라스와 픽셀 단위로 대조했다. MAT-01·MAT-03·TOOL-07은 전용 아이콘 렌더다. 대표 시설 4종과 BOT-01의 게임 메시에는 2개 LOD가 있다. 인게임 메시용 BaseColor는 UV 샘플을 면 색상으로 변환했다. 원본의 normal·ORM·emissive는 Blender·GLB에 보존한다. [C 인계본 대조](c-models.json) · [렌더 원장](../../../assets/source/art-prod-01/ui/render-manifest.json) · [메시 원장](../../../assets/source/art-prod-01/ui/product-meshes.json)
- 기존 37개 회귀, Rojo 빌드, Luau 검사, UI-R01과 12개 언어별 725/725키가 통과했다. 기기 예산·준비 실패 시 기존 에셋 경로로 폴백한다. [회귀 실행](regression.json) · [다국어](locales.log) · [새 화면·R01](presentation.log) · [LOD 캐시](mesh-cache.log)

### Studio 성능

각 상태에서 macOS Roblox Studio 0.750.0.7502041에서 같은 위치와 55도 카메라를 사용했다. 낮은 활성 시간 240초, 밤은 568초다. 수치는 클라이언트의 90프레임 표본이며 메모리는 Studio 전체 사용량이다. 실행 중인 다른 작업을 포함한 개발 환경의 측정이어서 실기기 비용으로 해석할 수 없다. [측정 원본](studio/measurements.json)

| 조건 | 프레임 p50, ms (기존 → 후보) | 프레임 p95, ms | Studio 메모리, MB |
| --- | ---: | ---: | ---: |
| PC Studio · 낮 | 16.63 → 16.69 | 19.34 → 18.75 | 4307.1 → 4007.5 |
| PC Studio · 밤 | 16.68 → 16.69 | 17.29 → 17.44 | 4382.7 → 4121.2 |
| iPhone 13 Studio · 낮 | 16.66 → 16.63 | 19.42 → 18.93 | 4036.8 → 4239.8 |
| iPhone 13 Studio · 밤 | 16.71 → 16.65 | 17.68 → 17.31 | 4107.9 → 4240.8 |

낮 표본은 양쪽 모두 초기 8스택 상태의 첫 90프레임이다. 모바일 야간도 8스택이다. 동일 뷰포트인 후보 PC 야간은 제작 후 9스택으로 측정했다. 8스택 재측정에서는 창 높이가 417에서 416px로 바뀌었고 p95는 17.49ms였다. 1057×610의 [확장형 PC HUD](studio/after/pc-desktop-hud.jpg)도 확인했으며 해당 표본의 p95는 17.41ms였다. 전후 각 기기의 첫 표본을 표에 실었고 추가 표본은 JSON에 보존했다. 기준본은 모바일을 먼저, 후보는 PC를 먼저 실행했다. 모바일 Studio의 총 메모리는 낮 약 203 MB, 밤 약 133 MB 높았다. 각 기기 설정은 같은 Mac에서 Studio 창의 Device 프로필을 바꿔 측정했으며, 실행 순서와 캐시의 영향이 포함된다.

### 실제 조작과 증빙 범위

PC에서 목재 20개를 선택하면 C의 목재 렌더와 5개 퀵슬롯 배정 명령을 확인할 수 있다. PC 제작 명령은 revision 45로, iPhone 13 터치 제작 명령은 revision 70으로 서버에서 승인됐다. 두 기기의 공개 GameplayView에서 목재가 20개에서 18개로 줄고 막대기 1개가 생겼다. 빈 방향 공격은 서버에서 INVALID_TARGET을 반환했다. 가방 CTA 자동 높이로 인해 캡션이 화면 아래로 밀리던 문제를 Studio에서 재현한 뒤 조작면 높이를 52px로 고정했다. PC에서 수정 후 423×52px를 확인했다. [모바일 제작 조작](studio/after/mobile-crafting.mp4) · [PC 제작 후 가방](studio/after/pc-crafted.jpg) · [모바일 제작 후 가방](studio/after/mobile-crafted-bag.jpg)

카메라 고정 조건의 HUD·가방·제작 화면과 낮밤 비교는 각 디바이스별로 보존했다. [기존 원본](studio/before/originals/) · [후보 원본](studio/after/originals/) · [후보 이벤트](studio/after/observer.json)

### 월드 모델 및 충전

별도의 미게시 시설 시험에서 FAC-01·17·20·21과 BOT-01이 모두 실제 C의 GLB MeshPart, LOD1 및 소스 해시를 보고했다. BOT-01의 6관절과 전력이 공급된 FAC-21의 점등을 확인했다. 충전 입력은 격리 fixture의 K키로 제품 ClientCommands에 전달했다. 실제 Robot.RequestCharge는 서버 revision 1076에서 승인됐고, 도크를 점유한 같은 로봇의 에너지가 70 E에서 75.78 E 이상으로 늘었다. 이 시설 시험의 배경은 일반 제품 맵이다. [9.96초 충전 영상](studio/actors/station-charge.mp4) · [실제 시설 화면](studio/actors/station-charge.jpg) · [소스 해시 및 서버 상태](studio/actors/actor-proof.json)

전투는 빈 대상 거절과 자동 회귀를 확인했다. 이번 제출 영상에는 적중 순간이 없다. 검수에 사용한 D 전용 Studio 창과 Play는 종료했다. 저사양 실기기·원어민 감수와 출시 승인은 후속 단계다.

| 인계 관문 | 상태 |
| --- | --- |
| BLENDER_MODELS_CREATED / GAME_MESH_EXPORTED / SLICE_RENDERED | YES · B/C 인계본 |
| STUDIO_IMPORTED | YES · 미게시 로컬 검수 Place |
| VISUAL_USER_APPROVAL | PENDING · 우선 3화면 |
| PERFORMANCE_VERIFIED | STUDIO_ONLY · 실제 저사양 기기는 미검증 |
| T3_PASS | NOT_RUN · D 범위 밖 |
| RELEASE_READY | NO |
