# 전투·채집·획득 비교 실측

D01 코드 c7567b6af1f24847300c62c7199c8e2fc8c11c5e와 D02 코드 20a42f26dbb14a90cf7cb8bcf45e86b3d10367c0 + C02 메시·아이콘을 macOS Roblox Studio에서 각각 실행했다. 두 미게시 Place의 B 시각 레이어·패킷과 QA 서버·클라이언트 소스는 동일하다. 두 Play 모두 KeyboardAndMouse, Touch=false, 1057×610 플레이 뷰포트, 55° 쿼터뷰, FOV 70, Auto 품질이었다. B 레이어의 READY를 확인한 뒤 입력했다.

| 실제 동작 | 두 버전에서 확인한 권위 결과 |
|---|---|
| 1번 슬롯 파이프, 좌클릭 정면 공격 | Action.Begin ATTACK 성공. Walker HP 60→46, 파이프 내구도 100→99 |
| 기존 적의 반격 | 플레이어 HP 55→45 |
| 2번 슬롯 도끼와 E 4회 | S01-WOOD-01 HP 80→55→30→5→0, 도끼 내구도 150→146, MAT-01 20→28 |
| 야외 보관처 E 열기와 Take All 클릭 | Outdoor-06에서 Loot.Open 성공. 클라이언트가 Loot.TakeAll OK 수신, MAT-12 1→3 |

각 계정과 서버는 LOCAL 메모리 저장소를 사용했다. fixture는 두 초기 인벤토리와 보관처 내용, 적과 플레이어의 초기 위치·HP를 동일하게 준비했다. 적 반격은 fixture가 실시간 진행을 재개한 뒤 기존 AI가 수행했다. 모든 동작은 공식 StudioMCP로 실제 게임 뷰포트에 보낸 PC 입력을 통해 실행했다. Loot.TakeAll은 원래 MobileFixture의 추적 목록에 없어 클라이언트 수신 시점의 명령·코드와 서버 인벤토리 변화로 확인했다.

| 영상 기준 시각 | D01 | D02+C02 | D02 클라이언트 인스턴스 관측 |
|---|---:|---:|---|
| 적중 | 2.93초 | 2.88초 | BladeSweep·Beam 약 166ms, impact 약 217ms |
| 첫 목재 타격 | 7.45초 | 7.47초 | splinters 약 316~317ms |
| 획득 응답 | 16.59초 | 16.43초 | glint 약 333ms |

before/capture.mp4는 19.31초, after/capture.mp4는 18.21초의 1280×880 단독 창 녹화다. 각 폴더의 hit-effect.png, harvest-effect.png, acquire-effect.png는 해당 영상에서 추출한 실제 프레임이다. 시각은 GetServerTimeNow 기준의 효과 생성과 녹화 파일의 시작 시각을 대응한 근삿값이다. 최종 판정은 combat-harvest-evidence.json의 명령·HP·내구도·수량, 효과별 생성·변위·소멸 기록을 함께 사용한다.

공격 직후 적 자세 변화와 HUD 체력 감소, 목재 지점의 도끼 동작, 획득 패널의 수량 변화를 영상에서 확인했다. 적과 플레이어 실루엣이 겹치며, 나무 잎사귀가 몸통을 가린다. 두 장면의 작은 파편 방향까지 화면만으로 식별하기는 어렵다. glint는 열린 획득 패널 뒤에서 동작해 영상에서 수렴 궤적을 판별할 수 없었다. 화면 위 노란 손과 빨간 클릭 원은 StudioMCP 입력 표시다. 녹화는 오디오를 제외한다.

두 전용 Play에서 LEASE_RELEASED를 확인했다. 공식 save_place 및 close_place 성공 뒤 임시 파일 잠금은 모두 해제됐고, 두 Studio PID의 AboutToQuit와 프로세스 소멸을 확인했다. 작업트리 또는 제품 소스는 수정하지 않았다.
