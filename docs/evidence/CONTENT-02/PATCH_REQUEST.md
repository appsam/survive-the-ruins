# CONTENT-02 통합 요청

기준 커밋 `f4fb619c41fe989859feb10ccac889633c08c7ee`에서 확인한 소유자별 연결 지점이다. 변경은 각 소유자가 독립 리뷰 후 통합한다.

| 소유자 | 필요한 연결 | 인수 조건 |
| --- | --- | --- |
| C · Robot / 통합 호스트 | `Building.new`에 `robotRepair.readStopped`, `robotRepair.planRestore`를 제공한다. 전자는 소유 중인 배치·정지 로봇의 정의·HP·월드 위치와 피해·이동·회수·재배치 때 달라지는 리비전을 반환한다. 후자는 같은 리비전에서 기존 HP와 최대 HP를 검사한 Robot 소유 계획만 반환한다. | 6종 모두 4 studs, 피격·이동 중단, 재료·렌치 내구도·HP 동시 확정. E, ID, 명령과 운반물 보존. B 검사는 모의 Robot HP 계획을 사용한다. |
| C · Robot | 승인 기준의 `Robot.planCreate`는 BOT-01~03을 지원한다. BOT-04~06은 소재를 차감하기 전에 거절한다. | C 제출 `ea27f0ddbf22492c11808c5a9177551258a7c944`의 Robot/Power 두 파일을 임시 빌드에 겹쳐 실제 소유 포트로 6종 제작과 최종 지급을 확인했다. B 브랜치의 부모는 지정 승인 기준 하나다. |
| A/C · 전투·전력 / 통합 호스트 | 실제 적 후보와 맵 가시선을 `Building.readDefense`에 전달한다. 반환한 `demandSinceActiveMs`를 전력 수요로 연결한다. 같은 `Power.planSupply` 결과에서 시설별 `poweredMs`와 구간을 `Building.planDefenseSlice`에 전달해 공격 소유자의 피해·보상 계획과 함께 커밋한다. 여러 시설이 같은 적을 겨냥하면 합성 중간 상태에서 순차 계획한다. | 전력 0 피해 0, 시야·사거리 밖 피해 0, FAC-09 1명·FAC-10 최대 4명. B 검사는 실제 Power와 모의 Enemy 피해를 사용한다. |
| D · 맵 / 통합 호스트 | 정식 맵의 승인 슬롯 ID를 `outdoorFloorIds`, 실내 점유·설치물 충돌 판정을 `indoorRefillClear`에 전달한다. 실외 `spawnClear`는 25 studs와 시설 충돌을 검사한다. 정식 실행에서는 LOCAL 복구 보급과 `initialLoot` 실험표를 주입하지 않는다. 모든 런타임 시설 ID를 D의 실제 시설 템플릿에 매핑한다. | 6개 실내 환경과 OUTDOOR가 정본 확률을 사용하며, 소진 후 실내가 비거나 실외가 확보된 시점에 새 세대 하나만 열린다. 정본의 미확정 야외 좌표는 맵 소유자가 승인한다. |
| A · 보스 / 통합 호스트 | 승인 기준의 `Enemy.hasBlueprint`는 보스 A 클리어만 조회한다. 보스 B 영속 클리어가 허용한 설계도 ID를 같은 조회 계약에 추가한다. | BOSS-04·BOT-06은 보스 B 전리품과 각자의 설계도가 모두 있을 때만 제작. 보스 A/B 코어의 영속 보상·중복 차단은 Resource 계획에서 처리한다. |
