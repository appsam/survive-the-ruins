# STR-CONTENT-01 독립 리뷰 제출

승인 기준 `f4fb619c41fe989859feb10ccac889633c08c7ee`에서 A worktree의 `feature/content-01-combat`를 분기했다. 검토 대상은 두 서버 서비스와 A 시험이다. 기존 T2-A 실패는 유지하며 일반 생존·수리·재접속의 최종 밸런스는 CONTENT-06 및 QA에서 검증한다. [기존 일반 플레이 결과](../PROTO-10/last-survival.md)

## 구현과 검증

| 범위 | 실행 결과 |
|---|---|
| 일반 적 | 정본 5종의 생성일 HP·피해 성장, 이동속도, 거리, 주기, 전리품 확률을 사용한다. 지역 배회 가중치, 감지·추격, 시설 우선 파괴형, 시야 확보 후 사격하는 원거리형, 야간 종류 해금, 지역 제한을 확인했다. 자정·새벽 생존 개체, 3웨이브 예산, 활성 상한과 R16 경로 검사는 기존 회귀가 통과했다. |
| 보스 A | 전방 휘두르기, 지면 강타, 고정 방향 돌진. 각 예고를 활성 시간에 저장하고 타격 시 벽·범위·전장 상태를 다시 확인한다. A 기본 공격의 연속 유효 타격 간격 2초 및 광폭 간격 80%를 확인했다. |
| 보스 B | 독립 B 개척 후 근접·원거리 지정 공격, 지정 지점 강타, HP 70% 및 40%에서 4+4 소환. 동일 보스 세대의 발행 수 보존, 상한 내 발행, 소환 처치 전리품·일반 처치 이벤트 0건, 전장 이탈 시 HP·단계 초기화와 소환 정리를 확인했다. |
| 보상·저장 | 보스별 Run 설계도, 매번 코어 1개+일반 전리품 2스택, 반복 요청 충돌, 활성 시간 12분과 빈 전장 재등장을 확인했다. Fake DataStore 재접속에서 HP·교전·처리 이력과 보상 상자 복원을 확인했다. 같은 광역 타격의 로봇 피해와 치명타가 겹쳐도 중복 처리되지 않으며 플레이어 사망은 기존 영속 진입점을 사용한다. |
| 장비 | 근접 10, 원거리 9, 탄약 6, 방어구 8종 전부 서버 경로에서 확인했다. 실제 발사당 탄 1발·내구도 1, 산탄 5개 독립 충돌과 대상별 합산, 광역 근접의 개별 시야 검사·상한, 충돌 시 비용 0, 장전·사용 중단, 방어 감소 상한 40% 및 최소 피해 1 계약을 사용한다. BOSS-04는 최대 4대상이다. BOSS-03의 채집·개척은 기존 Resource/World 포트를 사용하고 전투용 피해를 추가하지 않았다. B 구역 제품 맵 연결은 별도 의존성이다. |
| 통합 경계 | 서버 서비스 구현과 A fixture는 리뷰 가능하다. 출시 맵의 B 구역·소환 지점, 보스 예고의 제품 화면 표시, 정식 적 밀도와 실기기 성능은 후속 통합 검증 대상이다. [공통 포트 요청](PATCH_REQUEST.md) |

## 미게시 Studio Play

제품 Main에서 로컬 캐릭터가 생성되는 것을 확인했다. 아래 수치는 같은 Play 서버 내에 별도로 만든 시험 World의 결과다. 서버 Combat·Enemy·Inventory·World·Router를 사용했다. 물리 벽과 출입구는 실제 Part, 가시선은 Workspace 레이캐스트, 출입구 경로는 PathfindingService로 계산했다. fixture 전장·가방 물품·권위 위치·진행 시계·저장소 및 로봇/시설 대상 포트는 시험용이다. 보스 처치 운전자는 공격 예고를 읽고 위치를 재설정한다. 이 수치로 무료 솔로 생존 시간이나 사람의 전투 난이도를 판정할 수 없다. [영상](studio-play.mp4) · [서버 결과와 콘솔](studio.json)

| 검수 항목 | 기대 결과 및 관측값 |
|---|---|
| 공격 방향·차폐 | 닫힌 벽과 반대 방향의 충격 해머 공격 거절, 마모 0. 출입구를 열고 전방 공격 1회로 세 대상을 처치하고 내구도 1 차감. |
| 산탄·재장전 | 탄약으로 2발 장전. 벽이 막은 첫 사격 피해 0, 열린 두 번째 사격의 전방 대상 피해 36, 뒤 대상 피해 0. 총 2발·내구도 2 차감. |
| 출입구 집중 | 3마리가 엔진 경로 6개를 받아 모두 개구부를 통과했다. 접근 시작부터 활성 4초 동안 100ms 단위 40구간 중 HP 감소 4구간, 총 HP 60 감소. 배치된 근접 시험은 공격 가능 시점 4회 중 4회 유효했다. 이 값은 개체별 명중률이나 정식 맵 점유율이 아니다. |
| A 독립 처치 | HP 4,000에서 유효 해머 명령 62회, 내구도 62 차감, BOSS-01 지급. 처치 운전 중 휘두르기 26회·강타 7회·돌진 5회의 서로 다른 예고가 관측됐다. |
| B 독립 처치 | HP 8,000에서 유효 해머 명령 124회, 내구도 124 차감, BOSS-02 지급 및 소환 8마리. 근접 65회·강타 12회의 예고가 관측됐다. B 원거리 회피와 유효 피해, 이탈·반복 보상·저장 복원은 같은 서버의 별도 계약 fixture에서 확인했다. |
| 실패 기록 | 첫 시험 운전자는 돌진 후 처음 보스 좌표를 계속 공격해 거절됐다. 후속 운전자도 예상 회피 지점에 보스가 도착해 A 잔여 HP 620에서 강타로 사망했다. 최종 운전자는 현재 보스 위치와 예고 범위를 읽는다. 실패 영상과 원본 최종 영상을 A의 로컬 증빙에 보존했다. |

## 재현

```sh
rojo build default.project.json -o /tmp/content01.rbxlx
python3 tools/generate_data.py --check
python3 tools/validate_catalog.py
python3 tools/validate_world.py
for suite in tests/unit/*/check*.py; do python3 "$suite" /tmp/content01.rbxlx || exit 1; done
python3 tests/integration/proto07/check_asset.py /tmp/content01.rbxlx
python3 tests/integration/proto10_mobile/check_client.py /tmp/content01.rbxlx
python3 tests/integration/proto10_mobile/check_trace.py
find src assets/source tests/integration/content01 -name '*.luau' -print0 | xargs -0 luau-compile >/dev/null
python3 tests/integration/content01/build_fixture.py /tmp/content01.rbxlx /tmp/content01-studio.rbxlx
```

실행 결과는 단위 검사 진입점 20개 성공, 제품 모듈 51개 타입 검사, 미해결 require 0, 순환 0이었다. CORE-01~06, PROTO-01~10 및 R01~21의 저장소 회귀, 정본·생성물 일치, Rojo 빌드, 모바일 기존 기록 재검사가 통과했다. 엔진 전용 fixture는 Luau 컴파일과 Studio 실행으로 검사했다. [회귀 출력](regression.txt)

별도 fixture Place를 미게시 Studio Play에서 열고 서버에서 `require(game.ServerStorage.Content01.StudioCases)()`를 실행한다. Play 중지와 로컬 저장 후 이번 작업의 Studio PID 93804 및 20692의 종료를 확인했다. 신규 Rojo 서버는 실행하지 않았다.

## 밸런스 후보 및 판정

정본에 야간 종류별 비율이 없어 평가용 편성은 날짜·지역상 허용된 종류를 생성 순번으로 순환한다. 산탄 좌우 8도와 광역 근접 전방 반원은 로컬 충돌 판정 후보이며 정본에 추가하지 않았다. B 기본 공격의 별도 예고시간은 확정 수치가 없어 AI 갱신 1회 간격을 사용한다. B의 소환 지점 부족 시 다음 유효 지점·잔여 슬롯을 기다린다. 보스 기본 이동은 기존 워커 속도를 사용한다. WRENCH_6는 기존 LOCAL 프로필로 남는다. 후속 실측은 출입구별 동시 타격자·가동률과 보스 피격 기회를 비교한 뒤 수치를 제안한다.

서비스 구현 제출 및 독립 리뷰 요청. 전체 통합은 공통 맵과 표시 연결 이후에 판정한다. BALANCE_READY=NO, RELEASE_READY=NO. [Skill 적용과 공유 설정 제안](skills.md)
