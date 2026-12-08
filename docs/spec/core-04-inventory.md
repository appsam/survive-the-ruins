# CORE-04 인벤토리와 아이템 소유권

기준 문서는 [104절 공통 개발 계약](https://app.notion.com/p/4300842d874f81669536cfbcb887a1d9)과 [105절 CORE-04](https://app.notion.com/p/4300842d874f81d4a788dbe8714d27e0)이다.

- `InventoryService.plan`은 재료 차감, 지급, 이동 및 참조 갱신을 메모리의 변경 후보로 계산한다. 다른 소유자의 변경과 합친 ChangeSet은 CORE-02 Coordinator가 해당 리비전에 한 번 커밋한다. 아이템 레코드는 수량·내구도·장전량과 현재 위치를 보유하고, 컨테이너·장착·퀵슬롯은 ItemId로 참조한다.
- 이동은 호환 스택의 빈 공간을 우선 사용한다. 분할할 때 새 ID를 발급하고, 온전히 옮겨진 개별품은 같은 ID를 유지한다. 합쳐져 소진된 원본의 퀵슬롯은 같은 가방의 남은 스택을 가리키거나 해제된다. 부분 이동이 허용된 요청은 공간이 있는 수량만 이동하며 남은 물품은 원래 위치에 남는다.
- 정본에서 가방·보관함·패스 용량과 로봇 운반·생산·연료 개수 상한을 읽는다. 가방 변경은 최종 수납 상태를 검증하며, 권한 조회 실패 시 마지막 확인 상태를 보존한다. 확인된 권한 철회로 초과 상태가 되면 출고·소비로 정리할 수 있으며 신규 입고는 제한한다. 자동 입고에만 보관함의 품목 필터를 적용한다.
- 같은 RobotId가 휴대·제작 완료품·배치 상태를 옮길 때 동일한 ItemId를 유지한다. 운반물이 남아 있으면 회수나 파괴의 소유권 정리를 거부한다. 도메인은 운반물 이전과 파괴를 하나의 ChangeSet에 넣을 수 있다.
- 로컬 Studio 시작 흐름에서 빈 기본 가방을 만든다. 요청 플래너에는 서버의 접근·거리 판정과 드롭 위치 포트가 필요하다. 실제 제작, 발사 판정, 로봇 AI, 저장, Marketplace 및 게임 UI는 각 후속 범위다.

## 로컬 검증

```sh
python3 tools/generate_data.py --check
luau tests/unit/core01/check_modules.luau
rojo build --output build/core-04.rbxlx
python3 tests/unit/core01/check_data.py build/core-04.rbxlx
python3 tests/unit/core04/check_inventory.py build/core-04.rbxlx
```

CT-02/03/04/06의 CORE-04 범위는 모의 권한·접근 포트와 실제 변경 계획, WorldService, Coordinator 및 CommandRouter를 조합해 검사한다. 검사는 분할·합치기·참조, 부분 수령, 용량 축소, 재료 원자성, 내구도·탄약, 로봇 운반과 입력 검증을 포함한다.

임시 Roblox Studio Play에서 실제 서버가 DAY 1·`ACTIVE`까지 시작했다. 같은 실행의 서버 테스트에서 기본 가방을 초기화해 12칸, 점유 0칸을 확인했다.
