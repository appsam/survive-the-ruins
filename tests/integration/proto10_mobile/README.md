# STR-PROTO-10-MOBILE-FIX · T2-C

기준 HEAD는 `2bf54d3d14ffa1cc1e5d8a6e598efcf5904ec727`이다. macOS Roblox Studio의 미게시 로컬 Place에서 iPhone 13 Device Simulator의 가로 모드로 실행했다. Studio 입력이 클라이언트에 `Touch`로 들어오는 것을 확인하고 화면 조작, 서버 명령 응답, 권위 상태를 대조했다. PC는 Device Simulator를 끈 뒤 별도 Play에서 검사했다.

`MobileFixture`는 로컬 메모리 저장소를 사용하는 테스트 Place에만 들어간다. 재료와 장비 지급, 위치와 방향 고정, 초기 HP·포만감·배터리 준비에 사용했다. 화면 밖의 가방 행은 일부 검사에서 스크롤 위치를 지정해 노출했고, 실제 터치 스크롤도 별도로 확인했다. 게임 명령은 모두 터치 또는 PC 키보드로 실행했다. [서버 응답·권위 상태](authority-trace.json)

| 검수 | 기대 결과와 관측 결과 | Studio 녹화 |
| --- | --- | --- |
| 무기 장착·정면 적중·파밍 독립 | 퀵슬롯 1의 파이프가 활성 장비가 됐다. 같은 위치에서 뒤를 향한 공격은 `INVALID_TARGET`이고 내구도 100을 유지했다. 정면 공격은 `OK`, 적 HP 60→46 및 내구도 100→99였다. 공격 입력에 `targetId`가 없었고 같은 위치에서 파밍 버튼으로 주택 바닥의 파밍 화면을 열었다. | `01-weapon-facing-loot.mp4` |
| 음식·회복약 | 사탕과 의료 스프레이가 각각 1개 소비됐다. 수정 후 Play에서 포만감 65→69, HP 55→75를 관측했다. 소비 후 두 토큰의 `INVALID_TARGET`을 기록했고 HUD에는 실패 문구가 나오지 않았다. 방향이 맞지 않는 공격에는 같은 실패 문구가 표시됐다. | `02-food-heal.mp4` / `02-food-heal-fixed.mp4` |
| 시설 미리보기·회전·배치 | 비충돌 미리보기와 배치 요청의 회전이 90°였다. 권위 시설 `FAC-01`이 격자 (-4, 19)에 설치됐고 목재 16개와 고철 6개가 차감됐다. | `03-build-rotate-place.mp4` |
| 제작 시작·수령 | 터치로 배치한 시설에서 `Craft.Start`로 제작을 시작했다. 재료 차감과 `RUNNING`을 확인하고 실제 경과 시간 뒤 `Craft.Claim`으로 완성품 `MELEE-03` 1개를 가방에서 확인했다. | `04-craft-start-claim.mp4` |
| 로봇 배치·작업 설정 | `BOT-03`이 가방에서 빠지고 `DEPLOYED` 상태가 됐다. 작업을 동행으로 설정해 `FOLLOW`를 확인했다. | `05-robot-place-configure.mp4` |
| 로봇 시작·정지·충전 요청 | `Robot.Start`로 활성화, `Robot.Stop`으로 정지했다. 저전력 준비 후 `Robot.RequestCharge`가 `OK`를 반환하고 권위 상태에 `charge.requested=true`가 기록됐다. 충전 요청까지가 검수 범위다. | `06-robot-start-stop-charge.mp4` |
| 사망·무료 초기화 | 정상 적 피해로 HP가 0이 되어 `DEAD_PENDING`으로 전이했다. 두 번의 확인 터치로 새 Run이 `ACTIVE`, HP 100, 빈 가방·시설·로봇 상태가 됐다. 새 세션의 첫 퀵슬롯 명령이 seq 1로 승인됐다. | `07-death-new-run.mp4` |
| 기존 터치·PC 조작 | 터치 퀵슬롯 1~5 및 조이스틱 이동을 확인했다. PC W 이동, 숫자 5 슬롯 선택, E 파밍을 확인하고 수정 후 다시 재현했다. | `08-mobile-regression.mp4` / `09-pc-regression.mp4` |

전체 T2-C 녹화는 기준 HEAD에서 시작했다. 이 실행에서 성공한 소비의 종료 응답이 실패 문구로 표시됐다. 수정된 `ClientCommands`로 음식·회복약, 공격 실패·적중, 파밍 열기와 PC 입력을 다시 실행했다. 수량·피해·작업·초기화 판정은 기존 서버 핸들러를 사용했다.

## 재현

저장소 루트에서 일반 Place와 QA용 복사본을 만든다.

```sh
mkdir -p build
rojo build default.project.json -o build/mobile-base.rbxlx
python3 tests/integration/proto10_mobile/build_fixture.py build/mobile-base.rbxlx build/mobile-qa.rbxlx
python3 tests/integration/proto10_mobile/check_client.py build/mobile-base.rbxlx
python3 tests/integration/proto10_mobile/check_trace.py
```

`mobile-qa.rbxlx`를 Studio에서 열고 iPhone 13 가로 모드로 **Play**를 시작한다. 아래 코드는 서버 커맨드 바에서만 실행한다.

```lua
local fixture = game:GetService("ServerScriptService"):FindFirstChild("Proto10MobileFixture", true)
print(game:GetService("HttpService"):JSONEncode(fixture:Invoke("seed")))
```

- `seed` 다음 가방에서 파이프를 선택 퀵슬롯에 지정한다. 공격 버튼을 터치한 뒤 `face`로 방향을 바꾸고 다시 공격한다. 파밍은 별도 버튼으로 연다.
- `work`로 시간을 정상 속도로 돌리고 건설 위치를 준비한다. 가방에서 소비 아이템을 선택해 길게 누른다. 제작·로봇 패널에서 제작대를 선택하고 미리보기에서 90° 회전 후 배치한다. `station`으로 접근한 뒤 제작을 시작하고 완료 후 수령한다.
- `robot` 위치에서 로봇을 배치하고 작업을 동행으로 설정한 뒤 시작·정지한다. `charge-setup` 후 충전을 요청한다. `death-setup` 후 정상 적 피해를 기다리고 무료 초기화를 확인한다.
- `inspect`는 현재 권위 상태, `log`는 서버 응답을 반환한다. 재실행 시 Play를 다시 시작해 새 Run을 사용한다.

## 독립 리뷰 요청

`feature/proto-10-mobile-fix`의 제출 HEAD를 검토해 주세요. 소비 액션의 종료 코드 처리와 실제 실패 표시, T2-C의 터치 입력·서버 응답·권위 상태 일치, QA Place 격리가 리뷰 대상입니다. 생성물 일치, Rojo 일반 빌드, PROTO-07 에셋 검사, 기존 단위 검사 20개 및 전용 클라이언트·증빙 검사를 실행했습니다.
