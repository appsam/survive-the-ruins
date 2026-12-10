# CONTENT-01 공통 연결 요청

| 소유 영역 | 요청 | 수락 확인 |
|---|---|---|
| 출시 맵 / VerticalWorld | 실제 S/A/B 구역 판별과 두 전장의 경계·중심을 주입한다. Enemy.Map.spawn의 BOSS 요청은 regionId로 구분한다. inArena와 regionAt은 같은 전장을 가리켜야 한다. arenaEmptyFor(read, region)은 해당 전장의 플레이어와 배치 로봇을 확인한다. summonPoint(read, bossUnit, ordinal)은 개별 전장 내부의 비점유·충돌 없는 검증된 후보를 돌려주고 막힌 경우 nil을 돌려준다. | B를 먼저 개척해도 B만 등장해야 한다. 점유·개척 전 스폰 거절, 안팎 양방향 공격 차단, 재접속 중 70/40% 소환 중복 0, A에 인원이 있어도 B 재등장 가능. C/D 잠금 유지. |
| Main / 클라이언트 표시 | 현재 소유 월드의 Enemy.telegraph(read, id)를 읽어 공개 가능한 예고만 투영한다. 돌진 방향, 강타 원, 전방 휘두르기, 원거리 지정선의 origin·aim·rangeStuds·impactAtActiveMs를 사용한다. Enemy 행 전체를 복제하지 않는다. 서버 피해는 기존 판정을 사용한다. | 현재 Run·nonce·revision 및 활성 시간에서만 표시, 시전 취소·이탈·처치·세션 교체 시 제거. 침공 사전 경고 없음. |
| 도구 / Resource / 개척 | 기획의 BOSS-03 내구도·채집·개척 등급을 유지하면서 실제 B 장벽과 작업점에 연결한다. 채집 가능 노드의 승인 대기 표시는 유지한다. | B 개척 및 드릴 작업은 실제 월드 권위·마모와 같은 커밋이어야 한다. |
| A/B/C/D 합본 | C 후보 ea27f0ddbf22492c11808c5a9177551258a7c944의 B 장벽·위치 및 충돌 요청과 공통 지도를 함께 검토한다. 생산 버퍼 탐색과 방어시설 전력 수요는 C가 제출한 계약의 합본 검토 대상이다. | 서로 다른 전장 판별을 중복 구현하지 않고, C의 독립 브랜치와 합본 검증 이력을 보존한다. [C 요청](https://github.com/appsam/survive-the-ruins/blob/ea27f0ddbf22492c11808c5a9177551258a7c944/tests/integration/content03/PATCH_REQUEST.md) |

기존 PROTO-07 어댑터는 전장 하나만 A로 인식한다. Enemy는 B가 개방되고 B 전장의 빈 상태와 유효 스폰이 확인될 때만 B를 생성한다. 위 연결은 공유 소유 영역에 대한 요청이다. 출시에 사용할 야간 비율·후보 수치 확정과 모델/애니메이션 제작은 별도 통합 및 밸런스 검수에서 관리한다.
