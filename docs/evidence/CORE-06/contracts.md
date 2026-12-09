# 공통 권위와 포트

기준 문서는 [아키텍처 103절](https://app.notion.com/p/4300842d874f81058254c84df5352432), [공통 개발 계약 104절](https://app.notion.com/p/4300842d874f81669536cfbcb887a1d9), [개발 태스크 105절](https://app.notion.com/p/4300842d874f81d4a788dbe8714d27e0)이다.

| 경계 | 고정한 계약 |
| --- | --- |
| 시작 | `Main.server`가 Studio Play·로컬 Place와 정본 버전을 검증한다. `ServerSession.acquire`가 lease를 확보·검증한 뒤 월드를 LOADING으로 복원한다. 이때 정상 명령과 시뮬레이션은 닫혀 있다. 초기 플레이어를 준비하고 `activate`에서 기존 Inventory 계획으로 기본 가방을 준비한다. 최초 StateSync를 보내고 저장된 Run 상태로 전환한다. |
| 명령·응답 | `Protocol.Command`의 `v/sessionNonce/runId/seq/command/payload`를 서버에서 검증한다. Roblox RemoteEvent가 부여한 Player로 행위자를 판정한다. `CommandRouter.Planner`는 동기 함수이며 검증·읽기·계획을 반환한다. `CommandResult`의 리비전은 권위 있는 세계 리비전이다. 같은 nonce/seq의 동일 요청은 기존 결과를 돌려주고, 이전 Run/nonce 및 변경된 재전송은 거부한다. |
| 읽기·소유권 | `Coordinator.ReadPort.read(scope, key)`와 `revision()`으로 현재 권위 레코드를 읽는다. 반환값은 불변 데이터다. `ChangeSet.owners`가 scope 소유자를 정의한다. 다른 서비스가 보유한 레코드는 그 소유자의 계획 포트로 변경한다. |
| 계획과 이벤트 | `ChangeSet.Batch`는 `expectedRevision`, 각 소유자의 `Plan.writes`, 선택적 `events/operationId`로 구성된다. 각 쓰기는 대상과 기대값을 선언한다. Coordinator는 한 권위 리비전에서 모두 커밋한 다음 `Receipt.revision/events`를 반환한다. 실패 시 인벤토리·타이머·이벤트 같은 후속 효과를 적용하지 않는다. |
| StateSync | 서버가 소유 Player에게 `StateSync.FULL`을 전송한다. 공개 필드는 Run 상태, 활성 시간, 날짜, HP, 포만감, 선택 슬롯이다. 세션 교체 시 새 nonce의 전체 상태를 먼저 제공한다. DELTA 자료형과 수신 순서 판정은 공통 프로토콜에 있고 현재 호스트는 FULL을 사용한다. |
| 저장 | `ServerState.Profile`과 `SaveSchema.Record`는 같은 타입이다. 단일 UserId 키 아래 meta/account/payment/run을 저장하고 `SaveSchema.runtime`에서 Coordinator 소유 slice로 변환한다. 날짜는 활성 시간에서 파생한다. `storageRevision`, 월드 리비전, phaseRevision, 요청 seq는 각자의 비교 범위를 갖는다. |
| 권위·시간·경로 | `WorldService.context/checkAuthority/commit`이 Run·nonce·lease·epoch·phaseRevision을 확인한다. `ServerSession.watchdog`는 저장 I/O를 수행하는 별도 작업과 독립적으로 월드 권위를 확인한다. `WorldClock`은 활성 시간, `unixMs`는 lease 기준이다. `PathQueue.Compute`는 완료·취소 콜백을 제공하며 직전 권위와 리비전이 바뀌면 늦은 결과를 폐기한다. |
| 중요 전이 | 서버에서만 `beginDeath`와 `WorldSession.transition`을 호출한다. 영속 확인 뒤 옛 World를 닫고 새 World/Router를 연결한다. `SaveCapture.Validate` 포트가 사망 및 초기화 캡처를 특정 lease/epoch에 묶는다. `SaveService`는 WorldService 직접 참조 없이 제한된 검사 포트를 사용한다. |
| 어댑터·종료 | `ServerSession.Options`는 저장, 벽시계·활성 시계, ID, 경로, 공개 동기화, 상품 매핑, 공통 외 명령 계획과 인벤토리 접근 포트를 받는다. 기본 호스트는 MemoryDataStore와 미매핑 결제 포트를 사용한다. DEV 저장소는 별도의 격리된 어댑터와 승인된 장소가 필요하다. 종료 시 명령을 닫고 시간을 정지한 뒤 저장과 lease 해제를 수행한다. |

후속 시스템은 자기 소유 계획을 반환한다. 저장·경로처럼 외부 처리가 있는 작업은 별도 서버 작업에서 실행하고 완료 콜백에 캡처한 권위와 리비전을 다시 확인한다. 결제 UI, 실제 DEV/PROD 저장소 연결과 도메인 서비스는 후속 담당이 지정된 포트에서 통합한다. 공통 타입을 바꾸는 요청은 통합 담당이 영향 범위와 기존 데이터 호환성을 검토한다.
