# 공통 권위와 포트

기준 문서는 [아키텍처 103절](https://app.notion.com/p/4300842d874f81058254c84df5352432), [공통 개발 계약 104절](https://app.notion.com/p/4300842d874f81669536cfbcb887a1d9), [개발 태스크 105절](https://app.notion.com/p/4300842d874f81d4a788dbe8714d27e0)이다.

| 경계 | 고정한 계약 |
| --- | --- |
| 시작 | `Main.server`가 Studio Play·로컬 Place와 정본 버전을 검증한다. `ServerSession.acquire`가 lease를 확보·검증한 뒤 월드를 LOADING으로 복원한다. 이때 정상 명령과 시뮬레이션은 닫혀 있다. 초기 플레이어를 준비하고 `activate`에서 기존 Inventory 계획으로 기본 가방을 준비한다. 저장된 Run 상태로 전환한 같은 서버 턴에 최초 SESSION을 보낸다. |
| 명령·응답 | `Protocol.Command`의 `v/sessionNonce/runId/seq/command/payload`를 서버에서 검증한다. Roblox RemoteEvent가 부여한 Player로 행위자를 판정한다. `CommandRouter.Planner`는 동기 함수이며 검증·읽기·계획을 반환한다. `CommandResult`의 리비전은 권위 있는 세계 리비전이다. 같은 nonce/seq의 동일 요청은 기존 결과를 돌려주고, 이전 Run/nonce 및 변경된 재전송은 거부한다. |
| 읽기·소유권 | `Coordinator.ReadPort.read(scope, key)`와 `revision()`으로 현재 권위 레코드를 읽는다. 반환값은 불변 데이터다. `ChangeSet.owners`가 scope 소유자를 정의한다. 다른 서비스가 보유한 레코드는 그 소유자의 계획 포트로 변경한다. |
| 계획과 이벤트 | `ChangeSet.Batch`는 `expectedRevision`, 각 소유자의 `Plan.writes`, 선택적 `events/operationId`로 구성된다. 각 쓰기는 대상과 기대값을 선언한다. Coordinator는 한 권위 리비전에서 모두 커밋한 다음 `Receipt.revision/events`를 반환한다. 실패 시 인벤토리·타이머·이벤트 같은 후속 효과를 적용하지 않는다. |
| 커밋 이벤트 전달 | `ServerSession.Options.onCommit(receipt)`는 CommandRouter가 캐시에 성공 응답을 기록한 뒤 신규 영수증만 불변 값으로 받는다. 읽기 응답, 동일 seq 재전송, 오류, 충돌, 오래된 요청에는 호출되지 않는다. 소비자는 양보 없이 처리하거나 자체 큐에 넣는다. 오류나 양보는 서버에 별도 전달 실패로 반환되며 영수증과 커밋을 재실행하지 않는다. 장기 보상과 영속 전달은 후속 소비자가 자체 멱등 계약으로 처리한다. |
| StateSync | 서버는 연결 단위로 증가하는 세대 및 초기 FULL을 담은 `SESSION`으로만 새 Run·nonce를 설치한다. 일반 FULL은 현재 Run·nonce에서 리비전이 증가할 때만 적용한다. 스냅샷을 놓친 소유 Player는 `CoreRemotes.StateSync:FireServer()`로 식별자와 인자 없이 복구를 요청할 수 있다. 서버는 현재 권위와 정확한 Player를 확인하고 750ms 간격을 적용한다. 클라이언트는 첫 SESSION 수신 전 1초 간격으로 요청한다. |
| 공개 시간과 phase | FULL은 Run 상태, 캡처 시점의 활성 시간·날짜, HP·포만감·선택 슬롯을 담는다. 리비전이 같은 FULL은 시간값만 달라도 폐기한다. 시간과 phase의 실시간 표시에는 Workspace의 `WorldView.ActiveSeconds/Day/Period/Phase`를 사용한다. 이 시각 정보는 명령 권위를 부여하지 않는다. DELTA UI는 PROTO-08 범위다. |
| 저장 | `ServerState.Profile`과 `SaveSchema.Record`는 같은 타입이다. 단일 UserId 키 아래 meta/account/payment/run을 저장하고 `SaveSchema.runtime`에서 Coordinator 소유 slice로 변환한다. 날짜는 활성 시간에서 파생한다. `storageRevision`, 월드 리비전, phaseRevision, 요청 seq는 각자의 비교 범위를 갖는다. |
| 권위·시간·경로 | `WorldService.context/checkAuthority/commit`이 Run·nonce·lease·epoch·phaseRevision을 확인한다. `ServerSession.watchdog`는 저장 I/O를 수행하는 별도 작업과 독립적으로 월드 권위를 확인한다. `WorldClock`은 활성 시간, `unixMs`는 lease 기준이다. `PathQueue.Compute`는 완료·취소 콜백을 제공하며 일반 요청에서 제출 시점 권위와 전역 리비전을 유지한다. 경로 의존성을 재검증하는 서버 전용 요청은 R16을 적용한다. |
| 중요 전이 | 서버에서만 `beginDeath`와 `WorldSession.transition`을 호출한다. 영속 확인 뒤 옛 World를 닫고 새 World/Router를 연결한다. `SaveCapture.Validate` 포트가 사망 및 초기화 캡처를 특정 lease/epoch에 묶는다. `SaveService`는 WorldService 직접 참조 없이 제한된 검사 포트를 사용한다. |
| 어댑터·종료 | `ServerSession.Options`는 저장, 벽시계·활성 시계, ID, 경로, 공개 동기화, 상품 매핑, 공통 외 명령 계획과 인벤토리 접근 포트를 받는다. 기본 호스트는 MemoryDataStore와 미매핑 결제 포트를 사용한다. DEV 저장소는 별도의 격리된 어댑터와 승인된 장소가 필요하다. 종료 시 명령을 닫고 시간을 정지한 뒤 저장과 lease 해제를 수행한다. |

후속 시스템은 자기 소유 계획을 반환한다. 저장·경로처럼 외부 처리가 있는 작업은 별도 서버 작업에서 실행하고 완료 콜백에서 캡처한 권위와 해당 포트의 검증 조건을 다시 확인한다. 결제 UI, 실제 DEV/PROD 저장소 연결과 도메인 서비스는 후속 담당이 지정된 포트에서 통합한다. 공통 타입을 바꾸는 요청은 통합 담당이 영향 범위와 기존 데이터 호환성을 검토한다.

## PROTO 공통 포트 보완

### R11 사망 부수효과

- 기존 `WorldSession.beginDeath(context, operationId, cause, tier?)`와 `WorldService.beginDeath(context)`는 그대로 사용할 수 있다.
- 부수효과가 있으면 `WorldSession.beginDeath(context, operationId, cause, tierOrNil, effects)`에 같은 권위와 리비전에서 만든 `ChangeSet.Batch`를 넘긴다. 치명타는 `Inventory.plan`의 마모 계획을, 굶주림 사망은 Player 소유의 `player.state` 포만감과 `player.survival` 타이머 변경을 사용한다. 플레이어 HP는 유지한다. `effects.events`와 `effects.operationId`는 생략한다.
- `WorldService.beginDeath(context, effects)`는 권위·활성 시간·리비전·소유권·기대값을 검사한 후 같은 서버 턴에 사망을 잠근다. 부수효과는 별도 불변 캡처에 들어간다. 일반 저장 경로는 해당 캡처를 받지 않으며, 영속 사망에서 HP 0과 모든 부수효과가 하나의 월드 리비전으로 공개된다.
- 저장 재시도는 `WorldSession.tick()`에 맡길 수 있다. 명시 재요청 시 현재 Session의 context와 기존 operationId·사유·tier·원래 배치를 사용한다. 처리 기록에는 배치 지문만 남기며, 기존 배치와 다른 재요청은 `CONFLICT`를 반환한다.

### R12 초기 내구도

- 서버의 `Inventory.Grant.initialDurability`에는 해당 정본 장비의 0 이상 최대 내구도 이하 정수를 전달한다. 생략하면 기존 최대값을 사용한다. 내구도 속성이 없는 품목의 지정값은 거부한다.
- 파밍 생산자는 정본 `lootDurabilityMinRatio`와 `lootDurabilityMaxRatio`를 적용한 정수 범위에서 내구도를 뽑아 넘긴다. 지급 후 기존 아이템의 내구도와 소유 위치를 이동·저장·복원에서 보존한다.

### R13 빈 드롭 정리

- 마지막 회수나 허용된 만료 소비와 함께 `Inventory.plan(read, { transferOrConsume, { kind = "REMOVE_EMPTY_DROP", containerId = id } }, newId)`를 호출한다. Inventory는 같은 계획의 앞선 연산을 반영한 슬롯을 검사한다. Resource 등의 드롭 메타데이터 삭제 계획도 같은 ChangeSet에 합성할 수 있다.
- 아직 잔여물이 있으면 제거를 포함한 배치가 실패한다. 부분 회수를 허용할 때는 잔여물이 남는 경우 회수 계획만 커밋한다. 로봇의 만료·소유권 규칙은 기존 정책을 적용한다.

### 검증

```sh
python3 tools/generate_data.py --check
rojo build default.project.json -o /tmp/str-proto-ports.rbxlx
python3 tests/unit/review_fix03/check_review.py /tmp/str-proto-ports.rbxlx
python3 tests/unit/proto_ports/check_ports.py /tmp/str-proto-ports.rbxlx
```

R11~13의 저장 경쟁과 응답 유실·Lease 인계, 내구도 지급과 복원, 잔여물·로봇 보존은 Fake DataStore와 실제 서버 모듈을 조합해 검증한다. A의 제출 SHA에 공통 파일을 임시로 겹쳐 기존 테스트 8개가 통과했다. B의 제출 SHA는 자체 기준에서 5개가 통과했다. 공통 파일을 임시로 겹쳐 실행하면 B의 임시 `LootGrant` 교차 타입과 테스트의 `FILTER` 리터럴에서 Luau 타입 오류가 발생한다. 공통 계약 승인 후 B에서 공식 `Inventory.Grant`를 사용하고 해당 테스트 리터럴의 타입을 명시해야 한다.


### R16 비동기 경로 권위

- 일반 요청은 `WorldService.requestPath(context, id, from, to)`와 `takePath(context, id)`를 사용한다. 제출 시점의 전역 리비전이 바뀌면 경로를 폐기한다.
- 로봇과 후속 적 AI는 서버 전용 `requestScopedPath(context, id, from, to, validate)`와 `takeScopedPath(context, id)`를 사용할 수 있다. 큐 키는 호출자가 서비스 간 고유하게 만든다. 수령 시 `(result, false)`는 결과, `(nil, true)`는 대기, `(nil, false)`는 큐에 유효 요청이 없음을 뜻한다.
- `validate(read)`는 요청 시 캡처한 행위자·작업·대상 식별자와 세대·출발점·목적지·통행에 영향을 주는 상태를 읽기 전용으로 비교한다. 제출·만료 검사·완료·수령 시 실행될 수 있다. 양보, 외부 부수효과, 새 계획이나 비동기 작업의 시작을 금지한다. 오류와 양보는 거부한다. 이 호출 전후로 World 권위와 검증 중 리비전 일치를 검사한다.
- 두 포트는 Run·nonce·lease·epoch·phaseRevision 검사, 32개 상한, 5초 타임아웃, 취소를 공유한다. 받은 결과를 적용할 때 서버에서 현재 리비전으로 계획을 만들고 실제 이동 구간의 충돌·통행을 검사한다.
- RobotService는 불변 로봇 레코드·운반 상태와 작업별 대상을 확인한다. 호스트는 `pathTerrainVersion(read)`에 동적 통행 지형이 바뀔 때 증가하는 버전을 제공한다. World의 Region A/B 개방 상태는 서비스가 확인한다. 움직이는 동행·교전 목표에만 기존 경로 끝점 허용 오차를 적용한다.
