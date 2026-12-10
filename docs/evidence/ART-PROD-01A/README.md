# ART-PROD-01A · S01 통합 기준

B·C·D의 공동 분기점은 `563438cb2bb3571139d1497c34b85fc125af7a0c`다. A가 `feature/art-prod-01a`에서 D의 승인된 UI-R01을 일반 병합했다. 첫 부모는 CONTENT-06의 `dd9b9ac852d54a23cf7a67df2a2fec5556686b7b`, 둘째 부모는 UI-R01의 `5c5f786ec3ebfa7f0538c1a046e0c7799f17e2e0`이다. 이 기준에 대한 UI 승인은 기능 검증에 한정된다.

## 제작 소유권

| 세션 | 브랜치 | 파일 및 인계 범위 |
|---|---|---|
| A | `feature/art-prod-01a` | 제품 호스트와 통합, 권위·저장 회귀, 미게시 Studio, 성능 실측. A 전용 검사와 증빙은 `tests/integration/art_prod_01a/`, `docs/evidence/ART-PROD-01A/` |
| B | `feature/art-prod-01b-environment` | `assets/source/art-prod-01/environment/`, B 전용 검사·증빙. 4개 유형의 건물 6동, 도로·가구·노드의 외형, 지붕 분리와 근·원거리 게임 메시 |
| C | `feature/art-prod-01c-assets` | `assets/source/art-prod-01/product/`, 하위 `icons/`, C 전용 검사·증빙. FAC-01/06/14/17/19/20/21, BOT-01, ENEMY-WALKER, MAT-01·MAT-03·TOOL-07 아이콘 |
| D | `feature/art-prod-01d-ui` | `src/client/`의 UI·조명·시각 표현, `assets/source/art-prod-01/ui/`, D 전용 검사·증빙. HUD·가방·제작, 5개 퀵슬롯, PC·모바일, 기존 12개 언어 |

각 세션은 제작 SHA, 원본·게임 메시·재질·렌더 경로와 SHA-256, 삼각형·재질·텍스처 수, 피벗과 경계를 인계한다. B의 출입구와 C의 장착·이동 앵커는 제품의 기존 판정 형상을 따른다. D는 C가 모델에서 렌더한 아이콘을 사용한다. A는 검수 사본에서 후보를 조합하고 승인된 SHA만 기능 브랜치에 일반 병합한다. 공용 정본·공개 계약의 변경은 별도 승인이 필요하다.

## 레퍼런스와 맵

`~/Downloads/STR_art_reference_env01_final`에서 인계서, QA 문서와 레지스트리 3개, VISUAL_SLICE_01.json, SHA256SUMS.txt를 확인했다. 패키지 해시 299개와 PNG 225개를 독립 검증했다. PNG는 모두 디코딩됐고 ID·경로·이미지 해시 중복은 0건이다. 기존 모델 ID 165개와 정본 이름 137개, 환경 레퍼런스 60개, 원본 보드의 존재와 4개 정본 파일의 Git blob이 일치했다. 인계 QA의 짧은 변 300px 미만 94개와 세부 검수 표시 108개는 별도 시각 검수 대상이다.

빌드의 건물 바닥 위치·크기·회전, 입구 좌표, 노드 앵커, 루팅 로컬·월드 좌표 및 도로 크기를 레퍼런스와 대조했다. S01은 건물 6개·4유형, 노드 14개, 루팅 지점 28개, 도로 3개다. 전체 월드의 66·188·314개와 2,000/800 studs, 4-stud 건설 격자, 55° 카메라, 낮 9분·밤 3분을 보존한다.

## A/D 기능 합본 및 화면 기준

37개 진입점에서 종료 코드 0을 확인했다. 정본 재생성, Rojo 빌드, Luau 컴파일, 검사 대상 78개 모듈의 순환·미해결 참조 0건, UI-R01의 리비전·시계·계측 경계가 포함된다. 개별 명령의 원형은 [UI 회귀 원장](../UI-IMPLEMENT-01-R01/regression.json)에 있고, 이번 실행의 빌드 해시·종료 코드·출력은 [checks.json](checks.json)에 있다. CONTENT-04 등 일부 검사는 이미 기록한 경로 증빙도 검증한다. 모든 고객 환경에서 37회의 신규 Play를 수행했다는 의미는 아니다.

| 기존 장면 | 확인 내용 |
|---|---|
| [주간](S01-day-edit.jpg) · [야간](S01-night-edit.jpg) | 미게시 Studio Edit의 S01 고정 구도, 중심 (-200, 2, -200), 거리 265, 55°, FOV 70. 로컬 조명 fixture로 두 종단값을 맞췄다. |
| [창고 내부](S01-interior-edit.jpg) | 같은 편집 사본에서 BL06 바닥을 중심으로 거리 54에서 지붕을 숨겼다. |
| [실제 플레이](S01-before.jpg) · [플레이 영상](free-growth.mp4) | Studio Solo, 제품 HUD와 정상 명령을 사용한 자동 파밍·성장. 영상은 실제 MCP 녹화의 무음 축소본이다. |
| [복원된 사망 화면](Restored-death.jpg) | 두 번째 Solo에서 실제 HUD의 DAY 1 사망 선택을 확인했다. |

MacBook Pro M5 Max 64 GB, Studio 0.750.0.7502041에서 주간 플레이 180프레임을 측정했다. 카메라 중심 (-144, 2, -124), 거리 65, 55°, FOV 70, 뷰포트 1057×417, 저장 품질 Automatic에서 프레임 p50 66.65ms·p95 67.11ms, Stats 메모리 4084.32 MB와 단일 시점 드로우콜 15였다. 맵 아래 Part 6,143개, MeshPart 0개였다. 스튜디오·병렬 세션의 부하 및 전면 상태를 통제하지 않은 측정이다. 첫 Solo 서버 탭 생성에서 권위 복원 관측까지는 411ms, 재접속 때는 441ms였다. 모든 텍스처가 화면에 표시되기까지의 로딩 시간과 저사양 실기기 결과는 미측정이다.

## T3 성장·저장

정식 1200ms, 정상 시계, 빈 가방에서 시작했다. 첫 야외 파밍에서 음식, 창고에서 도끼·근접 무기·치료품·신발을 얻었다. 장착과 S01-WOOD-01 채집이 승인됐다. FAC-14를 98.124초에 설치했고 116.057초에 처음 피격됐다. 141.506초에 파괴됐다. 운전기는 FAC-14/MAT-01에서 세 번 연속 진행하지 못해 정지했다. 154.139초에 일반형 공격으로 사망했다. 신규 무료 자재·안전지대·시계 가속을 사용하지 않았다. [명령·피해 관측](progression.log)

Play를 종료한 뒤 같은 루프백 LOCAL 저장소로 다시 접속했다. 계정·WorldId·RunId는 같고 sessionNonce가 교체됐다. ACTIVE 이전 저장/복원 지문과 비교한 인벤토리 38키, 시설 소유 영역 2키, 플레이어·진행 기록 및 활성 시간 154139ms가 일치했다. 사라진 시설이 재생성되지 않았고 DEAD_PENDING과 HP 0이 복원됐다. jobs와 robots는 비어 있었다. 살아 있는 DAY 2 재접속, 첫 로봇까지의 무료 성장, 사람의 조작 난이도는 이번 시험의 통과 항목에 포함되지 않는다. [기존 정상 성장 기록](../CONTENT-06/final-progression.md)

## 재현

저장소 루트에서 기존 Rojo와 ffmpeg가 PATH에 있는 환경을 사용한다. 임시 경로는 비어 있는 새 경로를 지정한다.

```sh
rojo build default.project.json -o /tmp/ArtA-product.rbxlx
python3 tests/integration/art_prod_01a/check_reference.py ~/Downloads/STR_art_reference_env01_final /tmp/ArtA-product.rbxlx
python3 tests/integration/content06/build_progression.py /tmp/ArtA-product.rbxlx /tmp/ArtA-observed.rbxlx
python3 tests/integration/art_prod_01a/build_progress_probe.py /tmp/ArtA-observed.rbxlx /tmp/ArtA-probe.rbxlx
python3 tests/integration/content06/solo_rejoin.py /tmp/ArtA-probe.rbxlx /tmp/ArtA-local.rbxlx
```

미게시 ArtA-local에서 Play하고, 저장소 프로세스를 유지한 채 Play를 종료하고 다시 시작한다. Studio 로그의 ART-A-FRAMES, ART-A-RESTORE, PROGRESSION, BASE-HP만 수집한다. 재접속 시 계정과 권위 세션 식별값은 로컬에서 일치 여부만 비교한다. 고정된 비교 사진에는 별도 편집 사본에서 `studio_views.luau`에 day/night/interior 모드를 지정한다. 통행·루팅·노드 경로는 Play 서버에서 `routes.luau`를 실행해 ServerStorage의 ArtARoutes 결과를 읽는다.

## B 환경 후보의 실제 Studio 통합 검수

A가 B 제출 SHA `18bc45e0a51c69f519cad0af3a6893bd0f1fe2a7`의 파일 88개와 C 제출 SHA `3688e9d9656941a4b1b3b0de18dba9f4de0fe41a`의 파일 152개를 각 원장과 대조했다. B의 GLB 두 개를 다시 읽어 좌표·재질·텍스처·삼각형을 검사했다. C의 12종·24 GLB 및 자체 갤러리 실측은 C 인계 범위다. [제출물 해시와 기준 부모](handoffs.json)

B 근거리 GLB는 80,304 tris, 원거리 GLB는 31,169 tris다. A는 근거리 GLB 한 개를 실제 제품 호스트의 별도 미게시 Place에 가져왔다. 첫 시도는 D가 제공한 로컬 메시 패킷을 썼다. BL06 입구 주변에서 5개 MeshPart·25,917 tris를 표시한 뒤 editable mesh 메모리 한도로 BL04 등을 표시하지 못했다. 같은 GLB를 [Studio 기본 Importer](https://create.roblox.com/docs/studio/importer)에서 Upload to Roblox 해제, 원래 씬 위치, 원점 피벗, Anchored로 다시 가져왔다. [실제 가져오기 옵션](import-local.png)

네이티브 결과에는 MeshPart 856개와 SurfaceAppearance 856개가 있다. B가 사용한 축과 0.28m/stud 단위를 복구하려고 Import 결과에 Y축 −180° 회전과 3.57142866배 크기 보정을 적용했다. 여섯 건물 앞마당 중심을 독립 대조한 최대 오차는 0.000031 stud다. 모든 시각 Part는 고정했고 충돌·터치·쿼리를 해제했다. 원본의 권위 맵을 유지하고 클라이언트에서 기존 S01 건물·노드 표면을 숨겼다. 새 지붕 부분 70개가 기존 지붕의 로컬 가림 상태를 따른다. 저장된 사본 안에서 제품 스크립트 원문 86개가 Rojo 기준과 모두 일치했다. 가져온 파일의 참조와 후속 장치 간 배포는 출시 검수 항목이다. [실측 JSON](native.json)

| 미게시 검수 항목 | 결과 |
|---|---|
| 실제 Play, 같은 55° 시점 | [기존](S01-native-original.jpg) · [B 후보](S01-native-candidate.jpg) · [실제 이동 영상](native-S01.mp4) |
| Edit 고정 조명·카메라 fixture | [주간](S01-B-day-edit.jpg) · [야간](S01-B-night-edit.jpg) · [BL06 지붕 제거 실내](S01-B-interior-edit.jpg) |
| 통행·루팅 접근 | 반경 2·3, 비점프에서 각각 입구 진입 6, 퇴장 6, 루팅 28, 노드 14개. 총 108경로 성공. 서버의 전체 건물 66·루팅 314·노드 188개 보존. 모든 노드에서 채집 명령을 14회 실행한 결과는 아니다. |
| 실제 무료 성장 명령 | 무지급 자동 플레이에서 도끼 파밍, 서로 다른 S01 목재 노드 3곳 채집, FAC-14를 격자 (-38,-29)에 설치했다. 운전기는 156초에 보관함 재설치 시도 3회가 진행되지 않아 중단했다. 후속 관측은 170초의 DEAD_PENDING이었다. [명령 원본](native-growth.log) · [게임 화면](B-native-play.jpg) |
| 동일 기기·카메라 프레임 | iPhone 13 Studio 에뮬레이터 749×388, 각 180프레임. 기존 p50/p95 66.69/67.19ms, 후보 66.65/67.11ms. 드로우콜 중앙값 16→417. 전체 Stats 메모리 4267.9→4258.5MB. 두 표본 모두 메시가 이미 메모리에 있었다. 측정 중 다른 Studio 세션도 동작했다. |

현재 제약은 원거리 LOD 및 재질 묶음의 제품 선택 정책, FAC-21 전력·야간 시야를 포함한 실제 합본, 판정 벽별 실내 가림, C 제품 모델과 D 최종 UI의 합본, 저사양 실기기 성능이다. 드로우콜 증가에 대해서는 같은 앵커·지붕 분리를 보존한 채 B 원거리 모델과 근거리 모델의 재질별 묶음을 먼저 비교한다. 사용자 시각 승인은 별도다. 기존 정상 생존 T3 실패를 유지한다.

네이티브 경로를 재현하려면 새 미게시 Rojo 사본에서 위 옵션으로 B의 `S01_game.glb`를 가져온다. `python3 tests/integration/art_prod_01a/glb_anchors.py <GLB> --studio-command` 출력은 Edit에서 한 번 실행한다. `candidate_view.luau`를 검수 사본의 StarterPlayerScripts에 LocalScript로 넣고 Play한다. 서버에서 `routes.luau`, 클라이언트에서 `paired_frames.luau`를 실행한다. 테스트가 끝난 뒤 작성한 고정 구도는 별도 Edit 사본에서 촬영한다. 정상 운전기와 계측은 레시피, 저장, 적 능력치 및 시계를 변경하지 않는다.

| 관문 | 이번 A 판정 |
|---|---|
| BLENDER_MODELS_CREATED / GAME_MESH_EXPORTED | YES · 인계된 B·C 제작 범위 |
| SLICE_RENDERED / STUDIO_IMPORTED | YES · B 환경을 A 기능 합본의 미게시 검수 Place에서 확인 |
| VISUAL_USER_APPROVAL | PENDING |
| PERFORMANCE_VERIFIED | PARTIAL · 동일 구도 Studio 실측, 저사양 실기기 및 최종 합본 미검증 |
| T3_PASS / RELEASE_READY | NO / NO |
