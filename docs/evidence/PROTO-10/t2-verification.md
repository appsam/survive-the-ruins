# STR-PROTO-10-T2 검증 기록

검토 기준 `486af19c890960f0fbbec3cbad9a029c23f48f4c` · `feature/proto-10-vertical-slice` · 2026-12-09 KST. [기존 T1/T2 기록](verification.md) · [이번 Studio 로그 발췌](t2-studio-output.txt)

## 변경

- `Main.server.luau`에서 사망 위치와 접지 후의 부활 후보가 동일한 개방 구역 및 동일한 경기장 경계 안에 있도록 검증한다. 기존 앵커·지면·충돌·레이캐스트 검사를 유지했다.
- `Bootstrap.client.luau`의 공격 버튼과 상호작용 버튼을 분리했다. 마우스 왼쪽 버튼은 공격, E는 현재 대상과 상호작용한다. 터치에서는 공격과 파밍·줍기·사용·설치가 독립된 버튼이다. 설치 중에는 배치·회전·취소를 표시한다.
- `tests/integration/proto10/`의 전용 빌더가 별도의 미게시 Studio 장소에만 fixture를 삽입한다. 초기 물품·위치·HP·시간 조작은 아래 B의 명시된 준비 단계에서만 사용했다. 게임 명령, 권위 상태, 물리, 경로, 판정 및 로컬 저장은 실제 Studio 서버에서 실행했다.

## T2-A · PC 무지급 플레이

**미통과.** 초기 가방 0/12, HP 100, DAY 1. 일반 적 실제 생성 30마리. 이동 속도 16 studs/s인 아바타가 북쪽 출입구를 통해 `S01-BL03`에 도달했다. 적 기본 이동 속도는 9 studs/s다. 활성 11초에 40 studs 안에 3마리, 근접 적 1마리와 약 5.3 studs 거리였다. 바닥 파밍에서 샌드위치 1개를 회수했으나 그 사이 사거리 약 3.5 studs의 적 2마리가 개별 10 HP 피해를 연속 적용했다. 21초에 `DEAD_PENDING`에 진입했다. 새 빌드로 동일 동선을 다시 시도한 실행에서도 20초 내외에 사망했다. 기존 검증에서 동일 바닥 지점의 쇠지렛대 획득 기록이 있었고, 이번 실행에서는 첫 무기 확보와 장착·전투까지 이어지지 않았다.

- 회복 표식 `DEV-P07-RECOVERY-01`에는 실제 `LootSiteId`/자원 ID가 없어 상호작용 및 파밍 공급으로 연결되지 않는다. 첫 집의 바닥 지점은 실제 파밍 가능하다. 출입 가능한 북쪽 통로에 적이 동시에 진입하여 파밍 화면에 머무는 동안 퇴로와 대응 시간이 줄었다.
- 250×250 맵에서 전체 면적 대비 실제 생성 밀도는 약 480마리/백만 studs²다. 같은 30마리를 2,000×2,000 전체 면적에 놓는 단순 면적 비교는 7.5마리/백만 studs²다. 정식 맵의 지역별 스폰·배치 밀도는 여기서 실측할 수 없다.
- 일반 플레이에서 자원 채집 이후 제작대·보관함·바리케이드, 자연 경과한 첫날 3웨이브 및 동일 인메모리 저장소 재접속을 검증하지 못했다. 아래 B의 가속 웨이브와 동일 서버 재접속에는 별도로 결과를 기록했다.
- 승인 제안 · 프로토타입의 첫날 일반 적 초기 생성만 30과 8·12 후보를 비교하고, 첫 3분의 첫 무기·음식 확보율 및 첫 건물 근접 동시 추격 수를 측정한다. 웨이브당 6마리 예산, 정본 스탯, 드롭 및 경제는 유지하는 실험이다. 회복 표식에 실제 파밍을 연결하려면 공급 위치와 보장 품목의 결정을 먼저 확인한다. 이번 변경에서는 수량·확률·회복 공급을 수정하지 않았다.

## T2-B · 격리된 고급 엔진 fixture

**미통과.** 개별 통과와 남은 조건은 아래와 같다.

| 항목 | 실제 결과 |
| --- | --- |
| BOT-01 | `S01-WOOD-01` 고갈, BOT-01 이동 및 지정 보관함에 목재 8개 입고. 실제 발전기·배터리·충전소 설치. 입고 시 배터리 충전량 및 로봇 이동 소모 확인. |
| BOT-03 | 캐릭터를 동행하며 좌표 변화. 방어 모드에서 실제 일반 적 HP 60→40. |
| 충전 경쟁 및 작업 복귀 | 같은 배치의 두 차례 실행에서 실제 충전 명령은 접수됐으나 38초까지 Dock 예약·순차 충전·작업 복귀를 확인하지 못했다. BOT-01 `NO_PATH`, BOT-03 `RETURN_CHARGE`가 유지됐다. 충전소 위치를 옮긴 별도 fixture는 앞선 방어 단계에서 중단됐다. 전력 부족과 경로 실패를 분리하는 추가 엔진 재현이 필요하다. |
| 개척 및 물리 통행 | 강화 곡괭이 1회에 장벽 HP 40→30 및 내구도 240→239, BOT-02가 OPEN 마무리. `Bulkhead.CanCollide=false`, 장벽을 지나는 Roblox PathfindingService `Success`. 잠금 중 경기장 부활 거부. 열린 경기장의 내부→외부, 외부→내부 후보 양쪽 거부. 반대편이 단독으로 유효한 배치를 각각 검증했다. |
| 시험 보스 | 경기장 내부에서 실제 명령으로 소총 장전·발사. fixture HP 90에서 처치. 탄약 1발 소비. 원래 seq 재사용 시 같은 리비전과 보상 드롭 1건, 만료 없음. |
| 시설 파괴 및 복원 | 실제 적이 설치 보관함 파괴. 이전 컨테이너 제거. 같은 Fake DataStore에서 Lease 정상 종료 및 재획득 후 파괴 드롭의 만료 시각 보존. 활성 시간 기준 만료 후 드롭과 컨테이너 제거. 별도 재접속 시 Run ID·가방 점유·시설 수·로봇 수 보존. |
| 첫날 침공 | `A=LOCKED`·초기 일반 적 30 상태에서 가속 시 웨이브별 예산 각각 6, 실제 신규 침공 ID 6/6/6, 중복 0. `A=OPEN`·일반 적 45와 보스 1 상태에서는 6/6/2. 관측된 시험 맵 활성 한도 60으로 마지막 4마리 여유가 없었다. 위치 부족만의 지연·누락을 재현하지 않았다. 가속 실행은 정상 플레이 판정에서 제외했다. |
| 동시 상태 갱신 | 일반 적·로봇·발전/저장 상태를 함께 갱신한 엔진 실행에서 입고, 동행, 피격, 개척 경로 진행을 확인했다. 실제 실기기·서버의 성능 상한은 측정 범위 밖이다. |

## T2-C · 모바일 Device Simulator

**미통과.** 일반 Rojo 빌드에서 내장 iPhone 13 프로필을 선택했다. 클라이언트는 `TouchEnabled=true`, 749×388 논리 뷰포트, 55도 카메라였다. 다음 실제 입력을 확인했다.

- 화면 조이스틱을 드래그하여 Z 약 100→69.4 이동. 퀵슬롯 1–5를 모두 터치하여 서버 성공 응답 5건. 가방 및 제작·시설·로봇 패널 진입.
- 파밍 근처에서 `공격` 및 `파밍 열기`가 동시에 표시됐다. 실제 공격 터치는 무장하지 않은 상태에서 서버 `INVALID_TARGET`, 상호작용 터치는 서버 `OK`였다. 무기 적중 및 방향 판정의 터치 종단은 미확인.
- 실제 적 피해로 사망 화면 진입. 무료 초기화와 확인을 각각 터치한 뒤 서버 `DEAD_PENDING → LOADING → ACTIVE`, 새 세션 seq 1 성공을 확인했다.
- 소모품 사용 성공, 제작 완료, 실제 건설 배치 및 로봇 조작의 터치 종단은 미확인. 실기기와 Marketplace는 미실행. [Roblox Device Simulator API](https://create.roblox.com/docs/reference/engine/classes/StudioDeviceSimulatorService)

## 회귀와 재현

```zsh
rojo build -o /tmp/str-t2-candidate.rbxlx
python3 tools/generate_data.py --check
python3 tools/validate_catalog.py
python3 tools/validate_world.py
python3 tests/integration/proto07/check_asset.py /tmp/str-t2-candidate.rbxlx
luau-compile src/server/Main.server.luau src/client/Bootstrap.client.luau tests/integration/proto10/EngineFixture.luau > /dev/null
for suite in tests/unit/*/check*.py; do python3 "$suite" /tmp/str-t2-candidate.rbxlx || exit 1; done
python3 tests/integration/proto10/build_t2_fixture.py /tmp/str-t2-candidate.rbxlx /tmp/str-t2-fixture.rbxlx
```

20개 스크립트 통과. 공통 Luau 50개 모듈 타입 검사, 미해결 require 0, 순환 0, 정본 생성물 일치, Rojo 빌드 성공. 재현 파일은 해시 목록과 함께 작업 첨부에 보존했다. 일반 미게시 Play에서 프로세스 내 Fake DataStore를 사용한다. 외부 저장소에 쓰지 않았다.

미게시 fixture를 Play하고 Studio Server에서 다음을 실행한다. `economy`, `waves`, `boss`, `destruction`의 독립 검증에는 각각 새 Play 권장. `boss`는 잠금 상태에서 `expansion`부터 실행한다. 실행 직후의 `true`는 작업 접수 응답이며, 판정은 `log`의 마지막 결과에서 확인한다.

```luau
local fixture = game:GetService("ServerScriptService"):FindFirstChild("Proto10EngineFixture", true)
assert(fixture and fixture:IsA("BindableFunction"))
fixture:Invoke("economy") -- expansion / waves / boss / destruction / reconnect
print(fixture:Invoke("log"))
```

## 증빙 및 환경

`pc-baseline-loot.mp4`, `pc-candidate-route.mp4`, `fixture-bot01-first.mp4`, `fixture-expansion.mp4`, `fixture-boss.mp4`, `fixture-destruction.mp4`, `fixture-charge-retest.mp4`, `mobile-iphone13-input.mp4`, `mobile-iphone13-new-run.mp4`, 대응 manifest 및 프레임 타이밍을 작업 첨부에 보존했다. 일반 PC와 모바일 입력, 별도 엔진 fixture 영상의 용도를 파일명으로 표시했다. 작업 중 실행한 Play는 중지하고 로컬 장소를 저장했다. 기존 다른 Studio 인스턴스는 보존했다.

**판정** · T1 PASS · T2-A 미통과 · T2-B 미통과 · T2-C 미통과 · 전체 통합 게이트 미충족.
