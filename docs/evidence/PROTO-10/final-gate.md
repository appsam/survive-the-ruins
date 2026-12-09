# STR-PROTO-10-FINAL-GATE

## 합본과 범위

A 승인 `89a2a51e6d7cb3472462ec9c67b39f4d7194f52f`에서 C R21 승인 `fa14115d2b2ee72aabbec733269491752979b402`를 일반 병합했다. 병합 커밋 `afc3b882fa44841d82a8f4677f939350161216fd`는 두 승인 커밋을 부모로 가진다. 기존 C 충전·D 모바일 통합 커밋도 계보에 포함된다.

`ROBOT_WALK`는 VerticalWorld의 로봇 포트에서 WorldService와 PathQueue를 거쳐 Main으로 전달된다. Main에서 점프 없는 엔진 경로와 지면 waypoint +3 studs를 적용한다. 적과 이전 호출은 기본 엔진 경로를 사용한다. R16 권위·지형·대상 검사, 공용 큐와 32슬롯, 중단·만기, 이동 중 Blockcast, R20 충전소 이탈 목적을 기존대로 사용한다.

미게시 Studio에서 Main의 `Proto10DefenseProfile=WRENCH`를 설정한다. 정비소 `S01-BL05-CONTAINER-03`의 첫 생성에서만 `TOOL-07` 한 개를 보장한다. 일반 롤에 렌치가 있으면 한 개를 유지하고 없으면 마지막 스택을 바꾼다. 내구도는 같은 파밍 범위 72–120을 사용한다. 이후 리필은 정본 롤을 사용한다. 정적 회귀는 빈 가방, 일반 프로필, 일반 롤과 중복 롤, 같은 컨테이너 재요청, 저장·복원 후 동일 아이템·내구도, 오래된 파밍 핸들 실패 및 2세대 리필을 포함한다.

참고한 외부 지침은 기존 Rojo 구조 유지, 실제 Studio Play 및 터치 검증, 서버 raycast·Blockcast, 격리된 시험 프로필과 관측 기준에 적용했다. [roblox-physics](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/main/skills/other-engines/roblox-physics/SKILL.md) · [roblox-studio-workflow](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/main/skills/other-engines/roblox-studio-workflow/SKILL.md) · [prototype-fast](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/main/skills/workflows/prototype-fast/SKILL.md)

## T1 · 정적 회귀

```sh
rojo build default.project.json -o /tmp/str-final-gate.rbxlx
python3 tools/generate_data.py --check
python3 tools/validate_catalog.py
python3 tools/validate_world.py
python3 tests/integration/proto07/check_asset.py /tmp/str-final-gate.rbxlx
for suite in tests/unit/*/check*.py; do python3 "$suite" /tmp/str-final-gate.rbxlx || exit 1; done
python3 tests/integration/proto10_mobile/check_client.py /tmp/str-final-gate.rbxlx
python3 tests/integration/proto10_mobile/check_trace.py
find src assets/source -name '*.luau' -print0 | xargs -0 luau-compile >/dev/null
luau-compile tests/integration/proto10/EngineFixture.luau >/dev/null
luau-compile tests/integration/proto10_charge/ChargeFixture.luau >/dev/null
```

CORE-01~06, PROTO-01~10 적용 범위, R01~21 및 통합 회귀를 실행했다. 단위 검사 20개와 모바일 검사 2개, 생성물, Luau 분석·컴파일, Rojo 빌드가 통과했다. ModuleScript 51개, 미해결 require 0개, 순환 0개. Studio 검증은 미게시 로컬 Place만 사용했다.

## T2-B · 실제 Studio 고급 경로

`python3 tests/integration/proto10_mixed_charge/build_fixture.py --without-profile-overlay <Rojo-Place> <QA-Place>`로 빌드했고 별도 Play에서 `r21-economy-1x`, `r21-economy-5x`를 실행했다. fixture로 로봇·시설·재료 및 시험용 적을 준비한 뒤 실제 물리와 서버 명령을 사용했다.

| 시험 | 실제 결과 |
| --- | --- |
| R21 1배 | 벽시계 19.82초, 활성 시간 19,799ms. 대기점 차단 중 `NO_PATH`, 위치·에너지·충전 요청 유지. 지형 버전 103→104에서 다시 경로를 계산했다. |
| R21 5배 | 벽시계 16.18초, 활성 시간 80,832ms. 같은 맵에서 두 로봇 완충 및 예약 해제, 이전 작업 복귀. |
| 두 배율 공통 | 비점프 경로의 모든 구간 sweep 통과, 끝점 오차 0. Power 지급·배터리 정산 일치, BOT-01 100E에서 슬롯 해제 및 목재 8개 입고, BOT-03 150E에서 슬롯 해제 후 적 HP 60→40. |
| R20 실제 경로 | 진단 래퍼가 `ROBOT_WALK`를 전달했다. BOT-01의 이탈 차단 동안 도크 위치와 완충 에너지가 유지됐고, 장애물을 제거하자 이탈과 입고를 완료했다. |
| 고급 기능 회귀 | `expansion`, `boss`, `destruction`, `doorway`, `defense`, `waves`가 각자 새 Studio Play에서 통과했다. 개척과 부활 경계, 보스 보상 한 번, 시설 내용물 만료·복원, 문턱 네 칸 차단, 야간 시설 피해와 수리, 웨이브 생성 분리를 확인했다. |

영상, 권위 로그와 시계 비교는 작업 증빙에 있다.

## T2-C · 실제 모바일 입력

Studio iPhone 13 에뮬레이터 749×388 가로 모드. 카메라 55도, 터치 입력 39건과 서버 응답 27건을 기록했다. 5칸 선택, 조이스틱 이동, 일반 공격과 독립 파밍, 가방의 음식·회복약, 90도 건설, 제작·수령, 로봇 배치·동행·활성·정지·충전 요청, 사망·무료 초기화와 새 세션 슬롯 선택이 통과했다.

후방 공격은 적 HP 60과 파이프 내구도 100을 유지했다. 정면 공격은 적 HP 46과 내구도 99를 기록했다. 회복약으로 HP 55→75, 실제 소비가 관측됐다. 제작대 격자 (-4, 19), 회전 90도, 목재 16·고철 6 차감을 확인했다. 무료 초기화 뒤 HP 100, 빈 가방, 새로운 Run과 슬롯 3 선택을 확인했다. 재료, 시험 적, 시작 위치와 초기 HP 설정은 모바일 fixture 안에서만 이루어졌다. 실기기와 외부 DEV의 검증 범위는 별개다.

## T2-A · 정상 1배 Run

공통 조건은 초기 가방 0/12, LOCAL 일반 적 8마리와 `WRENCH`, 기존 복구 공급의 실제 파밍이다. PC Studio의 실제 Humanoid 이동과 제품 RemoteEvent를 호출한 테스트 운전 스크립트를 사용했다. 서버 관찰 코드는 권위 상태와 방향을 읽고 기록했다. 준비물 지급, 무적, 시간 가속은 사용하지 않았다.

첫 Run은 창 제작 302초, 정비소 파밍 324초(렌치 내구도 73), 문턱 네 칸과 예비 목재 16(534초)을 기록했다. 실제 캐릭터 방향과 서버 방향이 모두 0.953rad였던 643.054초 공격으로 적 HP를 60→38로 줄였다. 첫날 웨이브는 540.042 / 600.039 / 660.037초에 생성량 6/6/6이고 침공 ID 18개가 서로 달랐다.

첫 Run은 수리 접근에 실패했다. 동쪽 벽 앞에서 캐릭터가 (-35.25, 53.68)에 멈춰 QA 운전이 적용한 평면 거리 3.85 studs 안에 들어가지 못했다. 한쪽 바리케이드 HP는 610초 184에서 640초 16으로 감소했다. 최종 두 개가 파괴됐고 렌치 내구도는 73을 유지했다. HP 100→90→20→0, 663.321초 `DEAD_PENDING`이었다.

두 번째 Run은 수리 접근을 바꿨다. 창은 305초, 렌치는 325초(내구도 112), 약은 347초에 실제 파밍으로 확보했다. 문턱 바리케이드 4개에 목재 32를 사용했고 여분 16개를 남겼다. 짧은 Humanoid 이동과 실제 PC W 입력을 따로 관측했다. 음식이 소비됐고, 의료 스프레이는 사망 시까지 1개 남았다.

| 지표 | 첫 번째 Run | 두 번째 Run |
| --- | --- | --- |
| 웨이브별 DAY 1 예산 | 6 / 6 / 6 | 6 / 6 / 6 |
| 실제 침공 생성량과 고유 ID | 6 / 6 / 6, 18개 | 6 / 6 / 0, 12개. 두 번째 웨이브는 600.222초에 생성을 확인했다. 세 번째 웨이브 시작 전에 사망했다. |
| 방어 비용 | 설치 목재 32, 두 칸 손실 | 설치 목재 32, 세 칸 손실. 남은 칸 HP 8. |
| 수리 | 수리 위치에 도달하지 못했다. | `OUT_OF_RANGE` 1회. 사거리 안에서 시작한 2회는 피격으로 취소됐다. 수리 대상 HP 168→120, 176→160. 목재 16과 렌치 내구도 112 유지. |
| 종료 | 663.321초, HP 0 | 622.921초, HP 0 |
| DAY 2 및 같은 로컬 저장소 생존 재접속 | 미달성 | 미달성 |

두 번째 Run에서 몸을 문턱에 더 가까이 댈 수 있었지만 수리 전에 시설 피해가 쌓였다. 정본 수리 10초/전체 HP와 최소 1초를 적용하면 HP 168 또는 176에서 2초 유지가 필요하다. 적이 시험한 1.4초 공격 주기로 계속 때리면 완료 전에 시설 피해 revision이 바뀐다. 같은 합본의 별도 방어 fixture에서 실제 공격으로 적을 먼저 처치한 뒤 HP 176→200으로 수리했고, 목재 1과 렌치 내구도 1을 소비했다.

다음 일반 플레이 비교에서는 출입구를 닫기 전에 외부 시야에서 첫 공격자를 끊고, 시설 피격 간격이 끊긴 뒤 4-stud 내측 수리 위치에서 비용과 HP 상승을 함께 확인할 수 있다. 수리 중 계속 피격되는 상황을 허용할지는 별도의 설계 결정이다. 피해 8→6 비교는 정상 Run에서 실제 수리 비용이 차감된 뒤에도 실패하는 경우에 해당한다. 이번 두 Run의 수리 비용 차감은 0이다. 출시 데이터와 정책은 기존 값으로 유지했다.

## 제출 판정

| 기준 | 결과 |
| --- | --- |
| T1 | PASS. 전체 정적 회귀와 같은 Rojo 제품의 미게시 엔진 확인. |
| T2-A | FAIL. 실제 방향 공격과 파밍은 확인했다. 정상 Run의 수리 완료, DAY 2에서 60초 생존 및 생존 재접속이 미달성이다. |
| T2-B | PASS. 계측 전용 fixture를 사용했다. |
| T2-C | PASS. Studio iPhone 13 에뮬레이터에서 실제 터치 입력을 사용했다. |
| T2 전체 및 통합 게이트 | NO. 독립 리뷰에 두 정상 Run의 실패와 고급·모바일 통과 결과를 함께 제출한다. |

정상 Run 입력, 영상, 서버 권위 로그, R21·R20 출입과 작업 복귀 계측, 모바일 로그 및 전체 명령 출력을 작업 증빙에 보존했다. DEV/PROD 저장소, 실제 결제 및 실기기는 이번 검증 범위 밖이다.

검증 제품 Rojo SHA-256은 `e18a5ac89a3fae8a5c6afa09a8a9cee47bafafbce6f648dd1c1077b0490909a4`다. 관련 수치와 테스트별 최종 상태는 [권위 요약](final-gate-authority.json)에 기록했다.

검증 전 Studio 7개, 최대 관측 10개, 정리 후 7개. 이번 작업의 Studio PID 27043·27724·29519·31084는 각각 Play 중지 후 로컬 재현 Place와 증빙을 저장하고 정상 종료했다. 기존 7개 PID는 유지됐다. 이번 작업의 잔류 Rojo 서버는 0개다.
