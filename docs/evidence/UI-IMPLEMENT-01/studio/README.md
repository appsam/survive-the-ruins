# STR-UI-IMPLEMENT-01 · 실제 Studio 검증

macOS Roblox Studio의 미게시 로컬 Place에서 PC Play와 iPhone 13 Device Simulator 가로 Play를 각각 실행했다. 모바일 프리셋은 844×390이고 엔진 카메라 뷰포트는 749×388이다. 실제 제품 RemoteEvent를 구독했고 설정·장비·작업 명령은 Studio 가상 입력이 발생시킨 GUI Activated 경로로 보냈다. 모바일 로그에서 입력 유형은 Touch다. 전용 시나리오의 재료, 위치, 부족한 에너지 및 테스트 부활권은 격리 준비값이다. 저장은 기존 LOCAL_FAKE 메모리 어댑터를 사용했다. 실제 결제와 게시 작업은 수행하지 않았다.

## 제품 및 테스트 Place

|단계|일반 Rojo 제품 SHA-256 또는 기준|측정 용도|
|---|---|---|
|승인 기준|2db33fcad0f78c6228b8095d73c4f7967a2ff96a|수정 전 PC 프레임·메모리|
|초기 통합 스냅샷|작업 중 소스, 최종 SHA 귀속 제외|PC 최초 가방, 초기 12개 언어 설정 회귀|
|수정 전 동결 스냅샷|40b7f31d20a55aa87dae9f97e408953526e79f7cc205ef27e85f4999ec419493|Touch 12언어, 파밍·제작·건설·로봇·초기화, 모바일 7화면군 언어 조사|
|제품 584558d140a9d170927f63c0624d57d4fd2774cc|cc636e8d1b9e6908fe4bebd7f18d14c553aa26cdb950133fa73a086208456f4b|방어구·부분 수령·충전·실제 권리·가방 표시 순서, PC 입력 및 8화면군 언어 조사|
|표시 수정 3b4419a9614e3e7aabbe0667a62bc68308943cc4|dfc40064901aa0dc51e2fb2554a91fd401faf108111354844e7d84e2adde3532|최종 제품 재빌드, PC·모바일 독일어 한 줄, 마지막 가방 행 터치, 패널 표시 순서, 같은 장면에서 메모리·프레임 재측정|

## 입력 및 서버 권위 결과

|항목|기대와 실제 관측|증빙|
|---|---|---|
|PC 입력·메뉴|W 입력으로 실제 캐릭터가 10.67 studs 이동했다. 설정에서 독일어로 전환했다. 최신 빌드에서는 닫기 Schließen 텍스트가 88×44 버튼 안에서 66×15px 한 줄이었다.|[PC 이동·클릭](recordings/final-pc-input.mp4) · [최종 실제 화면](figures/3b4419a-pc-settings.jpg) · [최종 치수](traces/3b4419a-pc-header.json)|
|모바일 가방·장비|iPhone 13에서 지정 슬롯으로 철제 파이프 할당 OK. 584558d에서 보호 조끼 ARMOR-04 장착 후 해제 가능 상태와 내구 180/180 확인. 마지막 줄 Armory bench 터치가 회전·배치로 연결됐다. 3b4419a에서는 마지막 줄 로봇을 선택해 상세·배치 버튼을 표시했다. 열린 HUD DisplayOrder 1, TouchGui 0. 닫힌 HUD는 0으로 복귀했다.|[최종 가방](figures/3b4419a-mobile-bag.jpg) · [실제 언어 변경·가방 터치](recordings/3b4419a-mobile-panel.mp4) · [장착 상태](traces/final-armor.json)|
|파밍·자원 이동|실제 Outdoor-06 컨테이너 열기 OK/rev5136. Iron ore 3개에서 선택 수량을 2로 줄인 후 수령 OK/rev5384, 공개 잔여 1개.|[수량 조정 영상](recordings/mobile-loot-transfer.mp4) · [입력·수령 응답](traces/mobile-loot.json)|
|제작·건설·수리 대상 표시|Workbench를 90도 회전해 실제 배치 OK/rev2526. 실제 작업 중 cancelReturn이 MAT-12 ×1, PRC-01 ×2 및 destination=bag을 반환했다. Bat 수령 OK/rev3402. 584558d에서는 Armory bench 배치 OK/rev2108 후 탄약을 제작했다. 가방을 68/70 상태로 준비한 테스트에서 Claim은 PARTIAL/rev2996, acceptedQuantity=2, remainingQuantity=4를 반환했다.|[건설 조작](recordings/mobile-build-rotate-place.mp4) · [취소 반환 공개값](traces/craft-start-cancel-return.json) · [제작·부분 수령](recordings/final-partial-claim.mp4) · [권위 결과](traces/final-craft-partial.json)|
|로봇 경로·보관함|BOT-03 실제 배치·FOLLOW 설정·작업 시작·정지·충전 요청. 접근 불가 시 NO_PATH 상태를 확인했다. 충전 가능한 새 환경에서는 BOT-01의 별도 보관함 화면에서 저장 대상을 터치해 선택했다. 실제 Configure 결과에서 FAC-12, MAT-03, 선택한 storageId가 일치했다.|[시작·정지](recordings/mobile-robot-duties.mp4) · [실제 요청·결과 코드](traces/mobile-server-commands.json) · [보관함 화면](figures/final-storage-picker.jpg) · [보관함 선택·적용](recordings/final-storage-configure.mp4) · [적용된 서버 상태](traces/final-collect.json)|
|충전소·전력|게임 충전 요청으로 APPROACH→QUEUED→DOCKED/CHARGING. 공개 energy가 70→71E, 이후 100E. 같은 grid에서 50ms 구간 발전 0.083333E, 충전소 POWERED·소비 0.041667E 확인. 실제 배터리 110.3251/1000E. 공급 상태·저장 E는 관측 위치에서 볼 수 있는 시설에 한정했다.|[충전 영상](recordings/final-robot-charge.mp4) · [시계열·입력·응답](traces/final-charging.json) · [배터리 계측](traces/final-battery.json) · [전력 화면](figures/final-power.jpg)|
|사망·권리·초기화|정식 맵에서 권리 수 0, CONFIRMED revision 4와 FULL.death.revision 4 일치. 무료 새 게임은 별도 확인 후 OK/rev845 및 ACTIVE/HP100으로 전환했다. 추가 PROTO10 전용 미게시 fixture에서는 기존 LocalReviveMock이 만든 보유권 1개를 확인했다. revision 3 일치 후 실제 버튼으로 사용 OK/rev316, ACTIVE·권리 revision 4.|[초기화 확인](figures/final-mobile-reset-confirm.jpg) · [권리·FULL](traces/final-death-before-reset.json) · [초기화 영상](recordings/final-death-reset.mp4) · [모의 지급 권리](traces/final-local-revive-right.json) · [보유권 사용 영상](recordings/final-use-existing-right.mp4) · [실제 응답](traces/final-use-existing-right.json)|
|야간 HUD|월드 시간만 전환한 로컬 시험에서 실제 WorldView.NIGHT와 시계, 체력·방어구, 어두운 외곽·HUD 명도를 확인했다. 추가 PROTO10 로컬 Place에서 기존 boss 시나리오가 실제 RANGED-09를 장전하고 한 발 사용했다. 기존 시나리오의 높은 요청 번호 뒤 첫 수동 선택은 STALE_REQUEST였고, 기존 reconnect로 새 세션을 열어 iPhone 13에서 슬롯1→2를 터치했다(OK/rev445→454). 실제 NIGHT/ACTIVE·viewRevision 85의 장탄 4/5·예비탄 0·내구 119/120이 HUD와 일치했다. TextBounds 183×28, 사용 영역 282×40, TextFits=true.|[도시 야간](figures/final-mobile-night.jpg) · [야간 소총 HUD](figures/night-rifle-confirmed.jpg) · [실제 슬롯 전환](recordings/night-rifle-slot.mp4) · [공개 무기 상태와 응답](traces/night-rifle.json)|

## 언어·가독성 및 성능

iPhone 13에서 실제 게임 설정의 언어 선택을 12회 Touch로 실행했다. PC에서도 12개 언어 동작을 확인했다. 미지원 zz-ZZ를 설정값으로 주입한 예외 검사는 영어 Bag을 표시했다. auto 복귀 후 RobloxLocaleId en-us와 표시가 일치했다. [12언어 조작 영상](recordings/mobile-language-touch.mp4) · [언어·입력 종류·결과](traces/frozen-mobile-language-touch.json) · [fallback](traces/studio-fallback.json)

화면 경계 표본은 열린 페이지에서 언어 속성을 순회하고 렌더된 노드의 TextFits, AbsolutePosition/AbsoluteSize와 ScreenGui 영역, 44px 미만 활성 버튼을 확인했다. 스크롤 창 밖의 행은 잘림 표본에서 제외했다. PC 8개 화면군 × 12언어, 모바일 7개 화면군 × 12언어 및 설정 × 12언어에서 검사한 경계 초과·TextFits 실패·작은 버튼은 각각 0건이다. 초기 PC 독일어 닫기의 단어 줄바꿈은 TextFits 검사만으로 드러나지 않아 이미지를 확인해 고쳤고 최신 빌드에서 한 줄을 확인했다. 92개 상태 × 12언어 전체는 선행 브라우저 검사 범위다. 전부 Studio로 실측하지 않았다. [PC 조사](traces/final-pc-bounds.json) · [모바일 조사](traces/mobile-screen-survey.json) · [최종 모바일 입력](traces/3b4419a-mobile-panel.json)

|Play 장면|카메라 뷰포트|표본|p50 / p95 ms|Studio 클라이언트 총 MB|
|---|---|---:|---:|---:|
|기준 PC·시작 위치 HUD|1057×417|90|66.60 / 67.36|3919|
|584558d PC·시작 위치 HUD|1057×418|90|66.67 / 67.35|4157|
|3b4419a 모바일·동일 카메라 가방 열림|749×388|90|66.65 / 67.97|4140|
|3b4419a 모바일·같은 위치에서 가방 닫힘|749×388|90|66.64 / 67.71|4142|

각 행은 준비 후 PreRender 간격 90개와 Stats:GetTotalMemoryUsageMb() 한 번을 기록했다. 여러 Studio 인스턴스가 공존한 Mac에서 약 15fps에 집중됐다. 이 총 MB에는 에디터 부담이 포함된다. 장면별 모바일 실기기 예산, 실제 저사양 기기, 출시 서버·실계정 결제, 번역 원어민 감수는 별도다. [PC 기준](traces/baseline-pc.json) · [PC 결과](traces/final-pc-performance.json) · [모바일 가방](traces/3b4419a-mobile-bag-performance.json) · [모바일 HUD](traces/3b4419a-mobile-hud-performance.json)

## 재현

일반 제품을 Rojo로 빌드한 뒤 tests/integration/ui_implement01/build_fixture.py에 원본 rbxlx와 사용하지 않은 로컬 출력 경로를 전달한다. 추가된 동작은 전용 Place에만 포함된다. 기존 Proto10MobileFixture seed/work와 함께 별도 새 Play에서 Workspace.STRUIRobotSetup=true로 충전 경로·발전기·배터리·생산 설비·보관함을 준비하고 READY를 확인한다. 로봇 시작, 설정, 충전은 클라이언트 UI로 요청한다. STRUIEquipmentSetup은 armor 또는 partial로 준비하며 실제 작업을 시작한 뒤 FULL_68_OF_70_WAIT_READY_THEN_CLAIM을 확인한다. rights는 기존 MapProfile=PROTO10 및 Proto09StudioFixture=true인 별도 Play에서만 사용한다. 로봇 준비는 Play당 한 번만 실행한다. 테스트가 끝나면 Simulator를 기본 뷰포트로 돌리고 D 전용 Place를 정상 종료한다.

각 녹화는 실제 Studio MCP 캡처를 H.264로 압축한 것이다. 긴 동작에서는 녹화 한도가 먼저 도달할 수 있어 성공 판정은 같은 작업의 응답·상태 로그로 확인했다. 권위 저장은 모두 로컬 테스트 데이터다.
