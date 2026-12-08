# CORE-05 저장 및 복구

[104절 공통 계약](https://app.notion.com/p/4300842d874f81669536cfbcb887a1d9)과 [105절 CORE-05](https://app.notion.com/p/4300842d874f81d4a788dbe8714d27e0)를 적용한다.

## 저장 및 세션 경계

- `user:<UserId>` 한 레코드에 `account`, `payment`, `run`, `meta`를 보관한다. 저장된 Run은 `ACTIVE` 또는 `DEAD_PENDING`이다. 런타임 phase와 세션 nonce는 새 권위에서 발행한다.
- `Coordinator.snapshot`은 현재 리비전의 불변 상태를 읽는다. `WorldService`의 선택적 복원 입력은 같은 사용자·WorldId·RunId의 상태, 활성 시계 및 개척 타이머를 되살린다. 새 `WorldSession`은 확인된 lease에서만 월드를 열고 중요 전이 확정 후 새 nonce를 발행한다. 게임 부트스트랩은 이 포트를 호출하지 않는다.
- `SaveService`에 서버가 새로 발행한 고유한 leaseId와 Unix 밀리초 시계를 넣는다. 활성 시간은 별도 월드 시계가 관리한다. `WorldSession.tick`은 서버 주기에 호출한다. 저장·갱신 30초, lease 120초, 첫 실패 또는 지연된 시도부터 60초 저장 장애 시 정지를 정본에서 읽는다. 재시도 간격은 2, 4, 8, 15초이며 이후 15초를 사용한다.
- 각 쓰기는 leaseId·epoch·storageRevision을 비교한다. 저장 중 발생한 새 변경은 다음 스냅샷에 남는다. 응답을 받지 못하면 캐시를 우회해 같은 쓰기를 확인하고 재시도한다. 사망과 부활·무료 초기화는 커밋 확인 후 공개한다. 결제 원장과 지급권은 같은 쓰기에서 확정한다. 이전 이력을 자동 삭제하지 않는다.
- 접속 종료에는 `close`를 호출한다. 서버 종료에는 `bindToClose`에 엔진 등록 함수와 남은 실행 예산 안에서 양보하는 재시도 함수를 전달한다. 종료 시 활성 시간을 먼저 고정하고 마지막 스냅샷과 lease 해제를 함께 쓴다. 서버 강제 종료 시 마지막으로 확인된 스냅샷까지만 복원한다.
- 숫자 슬롯 키와 문자열 키를 구분해 희소 슬롯을 보존한다. 현재 지원 버전은 schema/definition/map 모두 1이다. 지원하지 않는 레코드는 읽기 단계에서 반환하고 새 레코드 초기화는 조회 결과가 비어 있을 때만 허용한다.

## DEV 및 테스트 경계

`DevDataStore`는 승인 플래그와 DEV Universe/Place ID의 일치를 확인한 뒤 전용 저장소와 scope를 연다. 연결 시 실제 실행 장소 ID와 Roblox의 `GetDataStore`, `GetAsync`용 `DataStoreGetOptions`, `UpdateAsync`, Unix 시계, `HttpService:JSONEncode`를 주입한다. CORE-05에서는 호스트 모의 테스트만 실행했다. 실제 DEV 확인에는 승인된 실행 장소와 별도의 Roblox API 연결 검증이 필요하다. 영수증 포트는 승인된 정본 상품 키·티어를 모의 매핑으로 검증했다. 실제 상품 ID, 운영 레코드, Roblox 결제에는 접근하지 않았다.

```sh
python3 tools/generate_data.py --check
luau-analyze src/server/config/RuntimeData.luau src/shared/definitions/ContentDisplay.luau tests/unit/core01/check_modules.luau
luau tests/unit/core01/check_modules.luau
mkdir -p build
rojo build default.project.json --output build/core05.rbxlx
python3 tests/unit/core01/check_data.py build/core05.rbxlx
python3 tests/unit/core05/check_save.py build/core05.rbxlx
```

| 계약 | 로컬 결과 |
| --- | --- |
| CT-07 | Run, 활성 시간, 개척 타이머 및 전체 인벤토리 저장·복원 통과 |
| CT-08 | 영수증·부활권 동시 확정, 응답 유실 후 재시도, 동일 사망의 단일 해결, 초기화 후 권리 보존 통과 |
| CT-09 | 동시 세션, 만료 epoch 차단, 저장 중 변경 보존, 장애 정지·재개, 실패 시 덮어쓰기 차단 통과 |
| CT-11 | 지원하지 않는 스키마 거부, 모의 DEV 격리와 캐시 우회, 256/512 KiB 기준 통과 |

CORE-01 데이터 및 Rojo 경계, CORE-02~04 계약, R01~04 회귀, Luau 타입 검사와 Rojo 빌드가 통과했다. Rojo 빌드의 서버/공개 모듈 27개에서 순환 의존성 및 해석 실패는 0건이었다.
