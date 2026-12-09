# PROTO-01 검증 및 통합

Frozen Base `68f9923af156cd105e7d9581cc90cf1679189aa5`의 정본과 공통 계약을 사용한다.

## 검증

```sh
python3 tools/generate_data.py --check
rojo build default.project.json -o /tmp/str-proto01.rbxlx
python3 tests/unit/review_fix03/check_review.py /tmp/str-proto01.rbxlx
python3 tests/unit/proto01/check_proto.py /tmp/str-proto01.rbxlx
```

| 계약 | 단위 테스트 |
| --- | --- |
| CT-04 | 빈 가방, 서버 방향·거리·장애물, 무효 요청의 비용 0, 공격 간격과 장비 교체, 중복 대상·seq, 발사 및 피해 계획 충돌, 장전 중단, 피격과 방어구 내구도, 소모품 취소와 회복 |
| CT-07 | 활성 시간에 따른 포만감과 굶주림, 오프라인 시간 제외, 정상 종료 시 남은 장전 시간 복원, Lease 만료, 사망 저장 대기 중 행동 차단, 굶주림 사망의 영속 진입 |

테스트는 실제 CommandRouter, WorldService, InventoryService, SaveService 및 WorldSession을 사용한다. 적 후보와 적 피해, 장애물, 자원·건물 요청은 테스트 포트에서 제공한다. 개척 테스트 포트는 실제 World 장벽 계획과 Inventory 내구도 계획을 함께 커밋한다. 영속 검증은 Fake DataStore에서 실행한다.

## 공통 서버 접점

- `CombatService.planners(ports)`를 기존 명령 등록 위치에 추가한다. 공격에 클라이언트 대상 ID를 받지 않는다. 엔진 어댑터는 서버가 샘플한 위치와 yaw를 공급하고, yaw 0은 Roblox의 -Z 전방이다. 프로토타입은 서버 레이와 대상 구형 충돌 범위를 사용한다. 원거리 발사가 벽을 맞거나 빗나가도 실제 발사 비용이 발생한다. 대표 범위는 근접과 단발 원거리다. 산탄 분산은 후속 실측 대상이다.
- 활성 시뮬레이션에서 `PlayerService.planSurvival`과 `CombatService.planStep`을 호출하고 각 계획을 캡처한 권위로 커밋한다. 커밋 후 다음 계획을 읽는다. 피해 생산자는 최초 권위와 리비전을 캡처하며, 동일 피해 재시도에 새 리비전을 부여하지 않는다. 선택 및 장비 변경 경계는 `CombatService.planInterrupt`를 같은 커밋에 합성할 수 있다. 이동 제한에는 `CombatService.movementSpeed`를 쓴다.
- 정상 종료 시 입력을 차단하고 권위가 ACTIVE인 동안 `CombatService.planSuspendReload`를 커밋한 뒤 기존 종료 저장을 호출한다. 같은 Run으로 재접속하여 활성화한 후 `CombatService.planResumeReload`로 장비·피격 표식·탄약을 확인한다. 저장 장애, 권위 상실, 사망 및 Run 교체는 기존 행동의 권위를 무효화한다.
- `PlayerService.dispatchDeath`는 최초 권위·활성 시간·리비전을 확인해 해당 WorldSession의 `beginDeath`를 호출한다. 해당 경계는 사망 확정 전 HP 0 쓰기를 막는다. 치명타의 방어구 마모를 사망과 원자적으로 저장하려면 공통 `beginDeath`가 같은 스냅샷에 Inventory 계획을 포함할 수 있어야 한다. 통합 담당 검토 요청 사항이다.
- 실제 Studio에서의 서버 등록, 캐릭터 자세·이동 연결, 적·자원·건물 엔진 어댑터는 통합 검증 대상이다. 행동 유지 1.5초 만료는 104절 초기 후보값을 적용했다.
