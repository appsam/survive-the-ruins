# CORE-02 공통 계약

문서 기준은 [104절 공통 개발 계약](https://app.notion.com/p/4300842d874f81669536cfbcb887a1d9) 및 [105절 CORE-02](https://app.notion.com/p/4300842d874f81d4a788dbe8714d27e0)이다.

- `src/shared/types/`와 `src/shared/protocols/Protocol.luau`는 공통 ID·상태와 41개 명령, 오류 코드를 정의한다. `StateSync`는 공개 필드로 전체 스냅샷을 구성하며, 클라이언트가 현재 세션·Run과 리비전에 맞는 전체 또는 증분 메시지를 판별한다.
- `CommandSchema`는 알려진 필드와 값의 형식만 받는다. `CommandRouter`에는 서버가 확인한 UserId와 현재 세션 조회 포트를 전달한다. 같은 nonce의 같은 seq·내용은 캐시된 결과만 반환하며, 서로 다른 내용은 `CONFLICT`, 캐시에서 제거된 과거 seq는 `STALE_REQUEST`를 반환한다. 권위 조회 포트는 서버가 발급한 새 nonce와 현재 lease를 제공한다.
- 서버 전용 `ServerState`는 Profile, Run, 인벤토리와 lease 자료형을 둔다. `ChangeSet`은 소유자가 제안한 기록 단위의 변경을 묶는다. `Coordinator`는 Run·lease, 리비전, 소유자, 기대값, 중복 변경을 확인한 뒤 메모리 상태를 한 번에 교체한다. 플래너는 동기 읽기 포트를 사용하고, 효과는 커밋 receipt 이후 호출자가 처리한다.
- 관심사별 플래너, 요청 제한과 설정 허용 목록은 주입 포트로 연결한다. CORE-02는 실제 요청 제한 수치나 설정 키를 정하지 않았다. 필드 형식에는 연료 방향 `DEPOSIT`/`WITHDRAW`, 전체 필터 해제 `allowAll=true`와 같은 v1 표기를 사용한다. 저장 포트 연결 전의 부활권 사용과 새 Run 요청은 `STORAGE_UNAVAILABLE`로 처리한다.

## 로컬 검증

```sh
python3 tools/generate_data.py --check
luau tests/unit/core01/check_modules.luau
rojo build --output build/core-02.rbxlx
python3 tests/unit/core01/check_data.py build/core-02.rbxlx
python3 tests/unit/core02/check_place.py build/core-02.rbxlx
```

CORE-02 검사는 Rojo 빌드의 ModuleScript를 Luau CLI로 타입 검사하고, 모듈 경로·순환 의존성을 확인한다. 모의 포트에서 CT-02의 아이템 위치 변경, CT-03의 재료와 작업 동시 반영 및 실패 복구, CT-08의 전이 경합, CT-09의 요청과 세션 검증을 재현한다. 실제 RemoteEvent, 전투·제작, DataStore, Roblox 결제 검증은 후속 범위다.
