# ART-PILOT-03 등록 전후 대조

ART-PILOT-02의 비활성 제품 후보를 그대로 사용한다. 이 도구는 로컬 파일만 읽으며 계정 조회, 업로드, 권한 부여, Registry 변경을 하지 않는다. D의 클라이언트나 일반 게임 서버 파일을 수정하지 않는다.

## 실행

저장소 루트에서 PILOT은 기존 ART-PILOT-01/report/pilot 폴더, OUT은 저장소 밖의 검수 폴더로 지정한다.

```sh
python3 -B tools/art_pilot_03/test_receipts.py "$PILOT"
python3 -B tools/art_pilot_03/receipts.py "$PILOT" --draft "$OUT/intake.json"
```

초안은 17개 파일의 SHA-256을 대조한다. R15 한 파일은 15개 부위로 구분하며 31행 모두 비활성 상태다. 기존 파일을 덮어쓰지 않는다. 승인·심사 후 별도 사본에서 실제 영수증과 대시보드로 확인한 값만 채운다. ID는 10진 문자열, 비용은 정수다. 등록 승인, 사용 권리, 비공개 및 소유자 단독 접근을 각각 확인한다. enabled는 전부 false로 유지한다. 개인 식별자와 실제 영수증은 Git에 추가하지 않는다.

```sh
python3 -B tools/art_pilot_03/receipts.py "$PILOT" --check "$OUT/confirmed.json" --owner "$USER_ID" --universe "$NEW_UNIVERSE" --place "$ROOT_PLACE" --exclude-universe "$OLD_UNIVERSE"
```

명령행 대상은 영수증과 독립적으로 Studio와 Creator Dashboard에서 대조한다. OFFLINE_MATCH는 입력 자료끼리의 일치만 나타낸다. 등록 수량이 달라지거나 Decal, Model, 별도 애니메이션, 수수료가 추가되면 중지한다. 미등록이나 심사 중인 행을 활성화하지 않는다.

## 승인 후 실측 순서

1. 소유자와 신규 비공개 체험, 시작 Place, 접근자가 모두 맞는지 확인한다. 승인한 범위에서만 Restricted 상태와 종속 리소스의 로드 권한을 확인한다. 기존 체험에는 권한을 부여하지 않는다.
2. 서버 구동을 허용하는 변경 없이 분리한 시험용 사본에서 원본 변환·스케일과 식료품점 4채널, FAC-17과 BOT-01의 5채널을 대조한다. 변환된 시각 메시가 게임 충돌이나 서버 판정을 바꾸지 않는지 확인한다.
3. BOT-01의 6본·가중치·관절 동작과 R15의 15부위·5채널·Tool·Accessory 보존을 각각 기록한다. 슬롯 페이지 1과 BOT-01·FAC-01 상세 이미지의 잘라내기와 늦은 응답도 확인한다.
4. 권한을 실제 변경하지 않고 격리된 실패 주입으로 거절·심사 중·시간 초과 후 이전 표시 유지와 복구를 검증한다. 실제 등록 경로 결과와 모의 결과를 나눈다. 원거리 메시 ID는 이 묶음에 없다. 미등록 LOD 요청 시 원래 표시를 유지한다.
5. 근거리·원거리 왕복에서 순간 중복 수, 피크 메모리, 전환 시간, 프레임 p95를 기록한다. 승인된 별도 일반 플레이 환경에서 빈 가방·정상 시계·서버 권위·저장 복구를 검증한다. 기존 LOCAL 전용 서버 가드는 그대로 유지한다.
