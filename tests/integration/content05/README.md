# CONTENT-05 Studio 검수

승인된 CONTENT-04 `68560beacedc66b4ffc7532a41d6fe2556bc4819`에서 분기했다. Apple M5 Max, macOS 26.6.2에서 공식 Studio MCP로 미게시 로컬 Place를 검수했다. 입력·시설 상태·프레임 측정값과 메시에 사용된 반입 경로는 각각 [Studio 원자료](studio.json)와 [성능 원자료](performance.json)에 있다.

## 성능

도시 블록 초점 (−200, 0, −200), 55도, 거리 270, FOV 48, 오후 14:30, 뷰포트 1057×444를 고정했다. FrameProbe는 조건마다 25프레임을 버리고 180프레임을 수집한다. 다른 Studio 작업을 그대로 둔 상태에서 기준 모델의 장식 2,870개를 클라이언트에서만 숨겼다가 복원했다.

| 장면 | frame p50 / p95 ms | CPU p95 ms | GPU p95 ms |
| --- | ---: | ---: | ---: |
| D04 승인 기록 | 66.62 / 67.44 | 기록 없음 | 기록 없음 |
| 기준 모델 · 자동 품질 · 배경 | 66.63 / 67.70 | 2.91 | 0.001 미만 |
| 자동 품질 · 전면 전환 직후 | 16.75 / 66.82 | 1.86 | 0.74 |
| 자동 품질 · 장식 숨김 · 안정 구간 | 16.68 / 17.05 | 1.48 | 0.99 |
| 자동 품질 · 장식 복원 · 안정 구간 | 16.66 / 17.15 | 8.70 | 1.14 |
| D05 Level07 · 전체 | 66.60 / 67.25 | 2.50 | 0.001 미만 |
| D05 Level07 · 장식 숨김 | 66.66 / 67.22 | 2.90 | 0.001 미만 |
| D05 Level07 · 복원 | 66.69 / 67.24 | 2.84 | 0.001 미만 |

Level07에서 장식을 숨기면 삼각형이 36,168개에서 34,092개로 줄었고, 복원 시 원래 수로 돌아왔다. 렌더 호출은 28회였다. 66.7ms 간격이 반복되는 동안 물리 p95는 0.22ms 이하였고 GPU 카운터는 거의 갱신되지 않았다. OS 전면 창을 유지한 반복에서도 15fps 간격이 나왔다. 전면 전환 직후에는 한 표본 안에 60fps와 15fps 구간이 함께 들어왔다. Studio의 프레임 스케줄링·창 부하가 이 장비에서 병목 추정에 영향을 준다. 승인 기록에는 당시 제한 설정과 포커스 추적이 없어 특정 제한값을 소급 확정할 수 없다. 실제 기기 GPU 시간과 출시 목표 프레임은 별도 판정한다.

월드 좌표와 경로 형상은 보존했다. 클라이언트는 건물·상호작용 대상 목록을 재사용하고, 동일 외형의 메시·아이콘 이미지를 공유한다. Mesh 생성 한도에 도달하면 사용을 마친 모델을 회수한다. 로봇 6종과 적·보스 7종이 이 수정 뒤 iPhone 13 시뮬레이터의 연속 룩북에서 모두 GLB_MESHPART로 그려졌다.

## 화면과 조작

| 검수 | 환경·입력과 관측 결과 | 증빙 |
| --- | --- | --- |
| 원본 GLB 샘플 | 대량 제작 전 기존 WORKER GLB의 360정점·180면·6관절을 로컬 EditableMesh/MeshPart로 반입하고 Bone 변환을 기록했다. | [55도 샘플](rig-sample.jpg) · [원본 모션](rig.mp4) |
| 최종 외형·모션 | 로컬 미술 검수용 스탠드에 실제 런타임 모델을 배치했다. D05 로봇 마커 fixture에서 이동·작업·공격·피격·파괴마다 ArmR 변환이 변화했고 제거 뒤 원래 투명도를 복원했다. 서버 피해 모의 결과를 게임 상태로 쓰지 않는다. | [스킨 3종](skin-lineup.jpg) · [로봇 6종](robot-lineup.jpg) · [적과 보스 7종](enemy-lineup.jpg) · [5개 클립 영상](motions.mp4) |
| PC HUD·지도·장비 | 클릭으로 메뉴·지도·스킨 미리보기를 열었다. PC는 키보드·마우스, 모바일은 터치로 기존 입력 경로에 연결된다. 상시 미니맵은 없다. PC 영상은 메뉴 픽토그램과 지도 가독성 수정 전 촬영이며 최종 화면은 별도 캡처했다. | [PC 조작](desktop-ui.mp4) · [최종 메뉴](desktop-menu.jpg) · [전체 지도](map.jpg) · [스킨 미리보기](wardrobe.jpg) |
| iPhone 13 | 가로 Device Simulator에서 TouchStarted를 기록했다. CoreUISafeInsets 내 749×388 뷰포트, 584×310 패널에서 메뉴·지도·가방·한국어 전환·Low 품질을 확인했다. 퀵슬롯 4를 실제 터치하자 Inventory.SelectQuickslot가 OK를 반환했다. | [터치 영상](iphone-navigation.mp4) · [HUD](iphone-hud.jpg) · [메뉴](mobile-menu.jpg) · [가방](iphone-bag-ko.jpg) · [설정](mobile-settings-ko.jpg) |
| 로봇·상점 등 공통 포트 | 기준 HEAD의 옵션이 없는 COLLECT는 생산 시설·출력·보관함 미리보기만 제공한다. 상품 권리·계정 기록·상세 재료 수치·스킨 장착은 권위 투영이 제공될 때 활성화된다. 실제 결제는 수행하지 않았다. | [수거 설정](collect-preview-ko.jpg) · [통합 요청](PATCH_REQUEST.md) |
| 건물 가림 | 실제 RuinsDistrict의 S01-BL01 안에서 지붕·방해 FrontPier와 창 부속만 숨었다. 반대편 벽과 다른 집 지붕이 보였고, 숨겨진 FrontPier는 CanCollide/CanQuery=true 상태로 광선을 막았다. 퇴장 시 숨김 0개로 복구됐다. 위치 이동은 격리 fixture에서 재현했다. | [진입·퇴장](building-visibility.mp4) · [실내](building-interior.jpg) |
| 낮밤·FAC-21 | 낮 540초·밤 180초와 전환 후보 30초, 플레이어 반경 24를 적용했다. 카메라 거리 28→26에서 Range=24를 유지했다. 태양광과 배터리를 실제 배치하고 플레이어로부터 30~31 studs 떨어진 FAC-21 두 개에 전력을 공급했다. 스위치 OFF와 서버 시설 파괴 시 대응 광원이 사라졌다. | [낮](lighting-day.jpg) · [무공급](night-no-power.jpg) · [밤 두 등](night-powered.jpg) · [한 등](night-one-lamp.jpg) · [소등](night-off.jpg) · [전력 비교](day-night-lights.mp4) · [해질녘·아침](dusk-dawn.mp4) |
| 효과음·시각 효과 | WAV 45개, 뱅크 18.240초, 11개 VFX. 자체 WAV를 실제 Studio 파일 선택기로 임시 반입하여 AudioPlayer.IsReady 및 재생 길이를 확인했다. 기본 경로의 실제 클릭은 오디오 분석기의 peak 0.118과 재생 위치 증가를 보였다. 원본 배포 URI는 미발급이다. | [개별 원장](../../../assets/manifest/content05-feedback.json) · [재생·권리](feedback.md) |

낮밤 촬영은 격리 서버의 실제 활성 시계를 배속했다. 조명 비교는 동일한 55도 고정 카메라로 촬영했으며, 무공급 화면은 같은 위치의 앞선 QA 빌드다. 실기기 발열·GPU, 영구 Mesh/Audio 권한, 라이브 전력·권리·선택 맵 통합은 별도 승인 대상이다.

## 재현

일반 Rojo 빌드에는 테스트 드라이버가 포함되지 않는다. 아래 마지막 명령이 만드는 로컬 사본만 서버 활성 시계·검증 설비 준비·맵 선택을 제어한다.

```sh
mkdir -p build
python3 tools/generate_data.py --check
python3 tools/validate_catalog.py
python3 tools/validate_world.py
rojo build default.project.json -o build/content05.rbxlx
python3 tests/integration/content04/check_map.py build/content05.rbxlx
python3 tests/integration/proto07/check_asset.py build/content05.rbxlx
python3 tests/unit/review_fix03/check_review.py build/content05.rbxlx
for spec in tests/unit/proto*/check*.py tests/integration/proto10_mobile/check_client.py; do python3 "$spec" build/content05.rbxlx || exit 1; done
python3 tests/integration/content05/art_check.py
python3 tests/integration/content05/art_cache_check.py
python3 tests/integration/content05/ui_check.py
python3 tests/integration/content05/feedback_check.py
luau tests/integration/content05/feedback_spec.luau
luau tests/integration/content05/presentation_spec.luau
python3 tests/integration/content05/build_play.py build/content05.rbxlx build/STR-CONTENT05-QA.rbxlx
```

Studio Play의 Server에서 `game.ServerScriptService.Server.Main.D05Driver:Invoke("prepare")`를 실행한다. 배터리·조명 시험은 rate 0, place west/east/solar/battery, switch west/east true, move (−6,112), time 500→544 순서다. 큰 시계 점프 직후 NOT_READY가 반환되면 기존 전력 슬라이스가 정산된 다음 재시도한다. 진입·퇴장 좌표는 (−244,−267)과 (−244,−258)이다. 촬영용 스탠드·골격 시험은 Gallery, MeshProbe, art_studio_probe에 있고, 월드·서버 권위와 분리된 클라이언트 fixture다.

create-game-assets는 대표 모델 실측 후 배치 제작과 원장에, camera-systems는 월드 기준 가림·줌에, game-ui-ux와 roblox-ui는 안전 영역·상태 피드백·지도에 적용했다. game-feel과 audio-design은 명령 수락 후 피드백·확정 피격·음량 버스에, performance-optimization은 동일 카메라 반복 측정과 저사양 캐시 한도에 적용했다. 공식 Studio MCP의 Device Simulator·성능·반입·애니메이션 지침을 검수에 사용했다. Blender 작업은 기존 설치의 백그라운드 Python으로 실행하고 정상 종료했다.
