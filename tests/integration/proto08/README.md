# PROTO-08 카메라·조작·UI 검증

부모 커밋은 승인된 PROTO-07 `40a80743b43bb2b3c5f26f85e2c7b6ad1d08530f`다. 기준은 [102절](https://app.notion.com/p/4300842d874f81a49605fc84c7e7380f), [103절](https://app.notion.com/p/4300842d874f81058254c84df5352432), [104절](https://app.notion.com/p/4300842d874f81669536cfbcb887a1d9), [105절](https://app.notion.com/p/4300842d874f81d4a788dbe8714d27e0), [CORE-06 최종 공통 계약](../../../docs/evidence/CORE-06/contracts.md)이다.

## 실행

```sh
mkdir -p build
python3 tools/generate_data.py --check
rojo build default.project.json --output build/core08.rbxlx
python3 tests/unit/proto08/check_client.py build/core08.rbxlx
python3 tests/unit/review_fix03/check_review.py build/core08.rbxlx
python3 tests/integration/proto07/check_asset.py build/core08.rbxlx
luau-compile src/client/*.luau src/client/presentation/*.luau tests/integration/proto08/*.luau
python3 tests/integration/proto08/build_studio.py build/core08.rbxlx build/PROTO08-QA.rbxlx
```

미게시 로컬 파일을 Roblox Studio에서 **Play**한다. 데스크톱은 WASD 이동, 좌클릭 또는 우측 버튼으로 문맥 액션, 1–5 퀵슬롯, I 가방, F 제작·시설·로봇, R 재장전 또는 미리보기 회전이다. 마우스 휠로 줌을 조절한다. 모바일은 Roblox 조이스틱, 화면 퀵슬롯, 우측 통합 액션, 도구 및 회전 버튼을 사용한다. F8은 임시 Place의 사망 선택 테스트 입력이다.

## 검증 범위

| 계약 | 기대 결과 및 실제 검사 |
| --- | --- |
| CT-02 | 실서버 수신 퀵슬롯 선택과 HUD 반영. 모의 장착·파밍 줍기·제작 완료품 받기·로봇 설정. 건설 배치 실패 시 이유 표시. |
| CT-04 | PC 키 이동과 방향 정합성. 공격 방향은 캐릭터에 따른다. 마우스와 에뮬레이터 Touch에서 Begin → KeepAlive → End. 공격 요청에는 targetId를 담지 않는다. |
| CT-08 | 최초 SESSION을 폐기한 임시 Place에서 소유자 스냅샷으로 복구. Play 재시작 후 재수신. 이전 Run/nonce/generation/revision 및 DELTA 간극은 단위 테스트로 검사. 사망·부활·확인 후 무료 초기화는 모의로 검사. |
| CT-10 | 실제 PROTO-07 맵에서 55도 카메라, 이동 및 건물 지붕의 로컬 투명화·복원. 이웃 지붕과 서버 충돌 유지. iPhone 17 Pro 가로 프리셋에서 터치와 가방 레이아웃 확인. |

환경은 macOS Roblox Studio Play, `GameId=0`, `PlaceId=0`이다. 휴대폰 프로필은 iPhone 17 Pro 874×402, 가로 방향, 측정 뷰포트 750×381, `LandscapeSensor`와 `CoreUISafeInsets` 설정이다. 실행 결과는 [Studio Output](studio-output.txt)에 있다.

## 공통 연결 및 통합 요청

- 실제 연결은 `CoreRemotes.Command/CommandResult/StateSync`, `WorldView`, `Inventory.SelectQuickslot`이다. 서버 FULL/SESSION이 HP·포만감·선택 슬롯을 권위 값으로 제공한다. 같은 리비전에서도 WorldView의 시간과 phase는 별도로 따라간다.
- 기존 Protocol의 DELTA는 동일 세션의 연속 리비전에 적용할 수 있다. 간극은 인자 없는 기존 스냅샷 복구 경로를 사용한다. 이번 임시 Place의 실제 공통 서버는 FULL/SESSION을 보낸다.
- 기존 Inventory 명령은 동작 계약을 갖고 있다. 가방·장착·퀵슬롯 참조, 파밍 컨테이너, 제작대·시설, 로봇, 사망·부활권, 탄약의 공개 읽기 모델은 별도 공급 연결이 필요하다. 현재 `Projection.View`는 필요한 최소 필드를 재현하는 클라이언트 테스트 스키마다. 최종 전송 채널과 서버 권위 리비전 연결은 통합 담당이 결정한다.
- 임시 Place의 `Proto08Fixture.Exchange`는 모의 읽기 모델과 도메인 응답을 제공한다. 실제 Protocol 요청 형식을 사용하며 정본 데이터·권위 피해·물품 소유권·결제를 변경하지 않는다. 실서비스에서는 Action 토큰, 도메인 명령 등록, Room/World의 실제 맵 활성화 및 사망 전이가 필요하다.
