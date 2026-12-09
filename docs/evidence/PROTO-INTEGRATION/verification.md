# PROTO Integration Base 검증

## 승인 계보

| 순서 | 승인 커밋 | 로컬 병합 커밋 |
| --- | --- | --- |
| A | `3455897291b94de157ef522db523bbbeec36f8f8` | 브랜치 시작점 |
| B | `df85ad163a41edf7f88a73a8223a1d6a01ec0258` | `5c3c262` |
| C | `c9f1ce5ef813330ab203b64d57cbe2d1e019298f` | `713eeeb` |
| D | `c1f1422bcf1ee5044d500431a8b0933cbb51cc43` | `af0b7f4` |

## 연결 계약

- R16의 적과 로봇은 World의 scoped 경로 큐를 공유한다. 위치와 대상, 개척 상태, 설치 시설 목록, 지형 버전이 유효해야 결과를 사용한다. 월드 전체 리비전과 무관한 상태 변경은 유효 경로를 폐기하지 않는다. 이동·피해는 적용 시점의 별도 권위 검사와 충돌 판정을 거친다.
- Studio의 로컬 서버 호스트는 충돌 가능한 고정 BasePart의 추가·제거와 위치·크기·충돌 설정 변경을 감지해 현재 지형 버전을 World에 제공한다. 시험 Place는 이 호스트의 실제 PathfindingService를 사용한다. 복셀 Terrain 변경과 출시 맵 부하는 이번 검증 범위 밖이다.
- R17의 시설 정리는 내용물 이동, 시설이 소유한 빈 컨테이너 제거, 제작·생산·전력 연결 종료를 한 ChangeSet으로 수행한다. 같은 드롭에 담긴 휴대 로봇과 일반 내용물은 정본의 활성 시간 10분을 사용한다.
- 활성 세션의 watchdog이 만료를 검사한다. 만료 시 드롭과 로봇의 Inventory 참조, Robot 레코드, Power 에너지가 한 리비전에서 사라진다. 기한 전에 회수한 로봇은 같은 아이템 및 로봇 ID, HP와 에너지를 유지한다. 권위 상실·일시 정지·오프라인 동안에는 진행하지 않는다. 보스 드롭은 기한을 부여하지 않는다.

## 실행 검증

```sh
rojo build -o /tmp/integration.rbxlx
python3 tools/generate_data.py --check
python3 tests/unit/core01/check_data.py /tmp/integration.rbxlx
python3 tests/integration/proto07/check_asset.py /tmp/integration.rbxlx
for suite in tests/unit/{proto_ports,proto01,proto02,proto03,proto04,proto05,proto06,proto08,proto_integration,review_fix03}/check_*.py; do
  python3 "$suite" /tmp/integration.rbxlx
done
python3 tests/integration/proto_integration/build_studio.py /tmp/integration.rbxlx /tmp/STR-Integration-R16-R17-QA.rbxlx
```

- CORE-01~06, R01~17, PROTO-01~08 회귀 통과. 45개 ModuleScript의 Luau 타입과 require 그래프를 검사했고 누락된 의존성과 순환은 0건이었다.
- 80ms와 240ms 비동기 응답 및 200ms 전력 갱신에서 적 2기와 로봇 2기가 모두 경로를 진행했다. 위치·대상·권위·지형 변경에 대한 이전 경로 폐기도 확인했다.
- R17은 메모리 저장소로 회수 우선과 만료 우선, 경합 계획 거부, 재접속 상태, 오프라인 시간 정지, HP·에너지·ID 및 영구 보상 보존을 검증했다.
- 실제 Studio의 미공개 로컬 Play에서 R16의 벽 변경 및 우회 후 유효 피해 1회와 R17 재접속·만료 테스트가 통과했다. 저장은 메모리 저장소를 사용했다. Play 중지 후 종료 로그에서 Lease 해제를 확인했다.
- PROTO-07 맵과 PROTO-08 클라이언트의 기존 회귀는 각각 자산 무결성 및 클라이언트 계약 검사를 포함한다. 시험 Place의 적·시설 대상 선정과 UI 포트 일부는 여전히 프로토타입 모의 경계를 사용한다. 실제 DEV/PROD 및 Marketplace는 호출하지 않았다.
