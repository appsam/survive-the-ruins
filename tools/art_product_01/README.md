# ART-PRODUCT-01 · 미게시 로컬 검수

시작점은 32ac0d3c9899d4ebeaf158e611f9da64076166fe이고 UI는 cdf308596b73d95be1ef85516d4e49b97039c267의 16개 화면군을 포함한다. 이 도구는 Studio 소유자 단독 검수에만 사용한다. 클라우드 배포 도구나 새 등록 키를 포함하지 않는다.

## 조립

작업 디렉터리는 저장소 루트다. PILOT은 승인한 ART-PILOT-04 디렉터리, OUT은 새 로컬 출력 경로다. 대용량 일반 Place와 영수증은 저장소 외부에서 보관한다. 비활성 일반 XML이 없으면 [기존 조립 절차](../art_pilot_04/README.md)에 따라 동결된 D 일반 Place에서 복원한다. build.py가 두 입력의 전체 SHA-256을 확인한다.

```sh
python3 -B tools/art_product_01/build.py "$PILOT" "$OUT/materialized"
```

1. 소유자 계정으로 materialized/STR-PRODUCT-01-LOCAL.rbxlx만 로컬 Studio에서 연다. Edit에서 같은 폴더에 생성된 materialize.luau를 한 번 실행한다. 기존 DEV나 다른 체험에서는 실행하지 않는다.
2. 기존 등록 원본을 읽고 스크립트가 없는 모델 4개, 메시 18개, 맵 89개, 본 6개를 확인한다. Studio에서 같은 로컬 XML 파일로 저장한 뒤 닫는다. 원격 저장이나 게시를 하지 않는다.
3. 아래 명령으로 최종 일반 사본과 별도 시험 사본을 만든다. Studio 버전에 따라 직렬화 순서와 파일 SHA가 달라질 수 있다. final.json의 스크립트별 SHA를 비교한다.

```sh
python3 -B tools/art_product_01/finish.py "$OUT/materialized" "$OUT/final"
python3 -B tools/art_product_01/worker.py "$OUT/final/STR-PRODUCT-01-LOCAL.rbxlx" "$OUT/Worker-FIXTURE.rbxlx"
```

최종 일반 파일은 저장된 Studio 템플릿을 보존하고 RobotService만 검증된 서버 소스로 갱신한다. 클라이언트에서 실제 ID를 선택하려면 Studio의 미게시 파일, 단일 접속, 소유자 일치, 승인된 원장의 대상과 범위가 모두 필요하다. 다른 경험에서 활성화하지 않는다. 기본 서버는 기존 MemoryDataStore와 LOCAL 가드를 유지한다. Studio를 닫으면 이 저장소의 기록은 사라진다.

등록 대상은 S01-BL04 외벽 한 그룹과 FAC-17, BOT-01, R15 외형, FAC-01 및 BOT-01의 슬롯과 상세다. 외벽 교체는 동일 재질과 피벗만 대상으로 한다. 미등록 대상은 동결된 LOCAL 표시를 유지한다. R15의 리소스가 늦으면 기존 캐릭터가 남는다. 등록된 모델이 준비된 뒤 미등록 LOD로 교체하지 않는다. 월드 충돌, 재료, 시계, 피해, 가방 용량 및 서버 명령은 기존 값이다.

## 검증

- Studio Play의 Client에서 inspect.luau로 현재 표시를 읽는다. check_client.luau는 별도 이미지 호스트에서 31개 요청 및 두 종류의 UI 연결을 검사한다. 이 검사 결과와 실제 화면 판독은 구분한다.
- Worker-FIXTURE는 기계 제작대·로봇 제작대·연료·충전소·재료를 준비하는 격리 사본이다. 제품 명령으로 연료 공급, 전선·배터리·작업 로봇 제작, 목재 입고와 충전 복귀를 확인한다. workspace의 WorkerChain 속성으로 결과를 읽는다. 무료 성장 실적으로 사용하지 않는다.
- 일반 무료 플레이는 final의 일반 파일만 사용한다. 자동 진행은 기존 tests/integration/content06/free_progression.luau와 검수 패키지의 운전기 변경분을 사용한다. 저장 비교는 별도 사본에 build_progression.py와 solo_rejoin.py를 순서대로 적용하고 127.0.0.1의 메모리 저장소를 같은 계정으로 두 번 실행할 동안만 유지한다. 임시 사본과 주소는 배포하지 않는다.

```sh
python3 -B tools/generate_data.py --check
rojo build default.project.json -o "$OUT/rojo.rbxlx"
python3 -B tests/unit/proto06/check_robot.py "$OUT/rojo.rbxlx"
python3 -B tests/unit/proto_integration/check_integration.py "$OUT/rojo.rbxlx"
python3 -B tests/integration/content06/check_host.py "$OUT/rojo.rbxlx"
python3 -B tests/unit/proto10/check_slice.py "$OUT/rojo.rbxlx"
```

시험 기록은 [검증 요약](results.md)에 있다. 신규 에셋 등록, 권한 변경, 전체 게임 게시, 클라우드 저장은 모두 별도 승인 대상이다.
