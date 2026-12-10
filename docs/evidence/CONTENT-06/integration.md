# CONTENT-06 통합 기록

## 계보

공통 조상은 `f4fb619c41fe989859feb10ccac889633c08c7ee`이다. D05의 첫 부모는 D04 `68560beacedc66b4ffc7532a41d6fe2556bc4819`다.

| merge | 첫 부모 | 둘째 부모 |
|---|---|---|
| a9f3c81b8556e3dd55ca41b885b1fbc79ad6c6b1 | 1ba503c9a5311ab63625ce4765c51066610ebc4e | 122600e7793b3d6bc5b81ce84bcce65425203a48 |
| 1a8c9acfc87033bebd008a5b32206c33b2486047 | a9f3c81b8556e3dd55ca41b885b1fbc79ad6c6b1 | 070ed9d44bdf1d4085a6ef8f02a2c7d411bc08cd |
| 752b8c6145d10a4956f5614b94141fba4ccbf60e | 1a8c9acfc87033bebd008a5b32206c33b2486047 | a8da05b876e0507e257db57176b52b02da2f44fe |

## 정식 맵과 플레이 관찰

미게시 Studio의 LOCAL MemoryDataStore에서 제품 Main을 실행했다. 기본 맵은 RuinsDistrict이며 PROTO10은 명시적인 시험 프로필이다. 실제 엔진에서 건물 66개, 노드 188개, 실내 지점 314개, 실외 후보 16개, 기타 후보 4개를 세었다. 초기 A/B/C/D는 LOCKED다. 실외 후보 16개는 시험 가능한 실외 파밍 위치이고 네 시작 후보에 무료 물품을 추가하지 않았다.

PC에서 빈 가방으로 걸어가 Outdoor-06 및 S01-BL06을 열고 물품을 회수했다. 노드에 도착했을 때 가방에는 야구방망이, 탄약 제작 부품, 기름, 곡괭이, 절연 테이프, 붕대, 기계 부품, 돌도끼가 있었다. 채집 요청에서 선택 슬롯은 비어 있었고 서버는 INVALID_TARGET을 반환했다. 이후 HP 0을 관찰했다. 마지막 피해의 발신자는 특정하지 못했다. 첫날 수리, 야간 방어, DAY 2 안정 생존 및 생존 상태 재접속까지 도달하지 못했다. 동일 조건의 장시간 재시도는 수행하지 않았다.

별도 PC 검사에서 스폰 재시도가 한곳에 몰려 DAY 1 활성 적 5마리를 관찰했다. 정식 프로필의 후보 좌표를 독립적으로 추출하도록 수정한 빌드에서 활성 12초에 30마리를 관찰했다. 중심에서 시작 구역 건물 24개의 입구까지 실제 보행 경로 24/24가 성공했다. 제품 GameplayView에서 레시피 85개, 업적 30개, 패스 5개, 가방 0/12를 수신했다. PC의 4번 슬롯 입력은 OK, 권위 선택값은 4였다. iPhone 17 Pro 에뮬레이터에서 입력 유형 Touch, 가방 화면 및 3번 슬롯의 서버 OK와 선택값 3을 관찰했다. 이 측정 뒤 시설 파괴 시 기존 영수증 계약을 보존하도록 수정했다.

## 제품 연결과 계약 검증

- Main과 VerticalWorld가 정식 지형, 공간 검사, A/B 장벽·전장, 생산 버퍼 조회, 실제 로봇 수리 포트, 방어시설의 유효 공격과 전력 소비를 연결한다. 적 처치 표시에는 커밋 결과를, 시설 파괴 표시에는 확정된 폐기 원인을 사용한다.
- AccountJournal은 커밋과 함께 계정 수치를 기록한다. 자동 처치와 소환 적 제외, 재시도, 30종 달성 표시를 검사한다. 권리 단독 변경 시 인벤토리 변경이 비어 있어 스킨 권리가 유실되던 경우를 재현하고 회귀에 추가했다.
- 실제 합본 Building·Robot·Inventory 모듈의 거리, 수리 중단, 원자적 재료·내구도·HP 및 중복 요청을 로봇 6종에서 검사했다. 단독 Luau에서의 소유자 포트 검사이며 정식 맵에서 여섯 로봇을 조작한 기록은 아니다.
- 기존 D04 경로 증빙과 D05 아트·음원 해시는 기존 승인 입력이다. 실제 상품 ID와 실제 결제, 외부 저장소, 영구 에셋 업로드 및 상업 이용권은 검증 대상 밖이다.

## 재현 명령

프로젝트 루트에서 다음을 실행한다. 통합 회귀는 제품 rbxlx를 직접 사용한다.

```sh
rojo build -o /tmp/content06.rbxlx
python3 tools/generate_data.py --check
for check in tests/unit/*/check*.py tests/integration/proto07/check_asset.py tests/integration/content04/check_map.py tests/integration/content05/*check.py tests/integration/content06/check_host.py
do
  python3 "$check" /tmp/content06.rbxlx || exit 1
done
rg --files src -g '*.luau' -0 | xargs -0 luau-compile --null
```

## 승인 대기

T3 정상 성장 경로와 첫날 생존은 미통과다. 일반 플레이의 로봇·개척·보스 특수품 연계, 신규 Run과 생존 재접속, 정식 맵 PC·모바일의 모든 로봇 설정·수리·회수, 복수 방어시설·조명과 보스 예고는 합본 실측이 추가로 필요하다. 기존 T2-A 실패 기록을 유지한다. 야간 적 비율, 산탄 각도, 보스 예고시간·이동속도, 시야와 전환시간, 최대 수량 및 출시 밸런스는 승인 대기다.
