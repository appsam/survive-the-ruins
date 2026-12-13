# STR-RELEASE-01

이 브랜치는 승인 입력 d9e28107588e5d714f8cf5b6bbdb6572a89f3ca4의 메모리 전용 게임 v5에 적용하는 **오프라인 조립기**를 보관한다. 프로젝트의 옛 Rojo 기본 부팅 파일만으로 이 시험본을 대체할 수 없다. 기존 고해상도 LOCAL, 사용자 소유 DEV v4와 v5는 별도 보존한다. 신규 ID, 실제 영구 저장, 결제, 공개는 꺼 두었다.

## 재현

Python 3.14와 기존 luau, luau-analyze, luau-compile을 PATH에서 사용한다. 저장소 루트에서 실행한다. V5_XML은 A04 build/publish/STR-PRODUCT-04-DEV-MEMORY.rbxlx 원본이고, OUT은 쓰기 가능한 새 결과 디렉터리다. Studio에서 저장을 거친 XML은 구조가 달라질 수 있으므로 원본 바이트를 사용한다.

```sh
python3 -B tools/release_01/assemble.py "$V5_XML" "$OUT/R01-Playable.rbxlx"
python3 -B tools/release_01/persistence/check.py "$OUT/R01-Playable.rbxlx" --out "$OUT/storage"
(cd tools/release_01 && luau-analyze Motion.luau motion_spec.luau && luau motion_spec.luau && luau joint_replay.luau)
```

- 입력 SHA-256은 faf2ccc40114ce8d08864fccf65f6d3fdd9bbace7b9de8deb47393f178c0404d다. 검수본은 0638bebccd55fe9c46529f89119bd1df4301dae67af142d5a9ff6be3f82ac043다. XML에서 117개 소스를 다시 읽고 컴파일한 뒤 해시 원장을 남긴다. 기존 파일은 덮어쓰지 않는다.
- 승인 소유자 계정으로 미게시 사본을 Studio에서 열고 Play를 실행한다. 에디터 Run 모드와 다른 체험에서는 로딩 가드를 유지한다. 일반 진행은 새 메모리 세션에서 시작한다. 클라우드 저장, 상품 및 권한 설정을 바꿀 필요가 없다.
- Main 변경은 표시 시각 속성과 비상호작용 회복 후보의 숨김에 한정한다. 지형, 판정, 피해, AI 주기, 전리품과 제작 계약은 유지한다. Motion은 서버 좌표로 수렴한다. 8 stud 안에서는 오차 상한을 1.1로 제한하며 접촉 신호와 HP 하락을 처리한 프레임에 서버 위치에 맞춘다. 서버 수신부터 화면 출력까지 한 프레임의 차이가 추가될 수 있다. 사망, 프레임 정지, 워프 뒤에는 좌표를 재설정한다. 충돌 프록시 자체를 움직이지 않는다.
- C의 MotionPose는 현재 6본 표시 모델에만 사용한다. 같은 엔티티와 키의 LOD 교체 때 자세와 진행 시간을 승계한다. ProxyFinish는 분리된 6그룹 대체 모델에만 조건부 적용한다. B의 WorldPlan은 등록된 11개 환경 참조만 포함한다. 불완전한 그룹은 기존 구조물을 남긴다. D의 12개 언어 팩과 Bootstrap은 잠긴 v5 원문에만 적용한다.
- Camera는 실내에서 이미 사용하던 가림 판정과 투명도 소유권을 외부에도 적용한다. sight.client.luau는 S01-BL06 건물 바깥의 가림과 이탈 후 원복을 확인한다.
- 플레이 계측 파일은 조립본에 넣지 않는다. compare.client.luau는 미게시 Studio의 별도 Play에서만 실행한다. 두 표식, 고정된 카메라와 합성 이벤트를 사용한다. R01Report.Ready 속성을 확인한 후 Go 속성을 true로 두고 18.7초 뒤 숫자순 자식 문자열을 연결하여 trace.json을 만든다. analyze_motion.py에 각 trace.json의 상위 폴더와 실행별 폴더명을 넘긴다. 각 프레임은 초, dt(ms), WALKER와 BOT 행이다. 행은 이동축 좌표, 표식까지 수평 오차, 회전(rad), 자세, LOD, 오른팔 각도(rad), Mesh ID, 등록 여부 순이다.
- route.client.luau는 비교 표식이 없는 새 Play에서만 실행한다. 빈 가방에서 일반 캐릭터 이동과 실제 명령을 사용하며, 결과는 RouteLog에 남긴다. continue.client.luau는 동일 세션의 추가 탐색용이다. 조작 대역으로는 실제 키보드·터치 또는 사용자 난이도를 판정할 수 없다. CLI 저장 장애 테스트와 정상 성장 결과를 합산하지 않는다.

## 등록 계획 재생성

```sh
python3 -B tools/release_01/registration.py "$A03/registration" "$A04/evidence" "$WORLD/native" "$MODELS/ledger" "$UX/evidence" "$OUT/registration"
```

등록 요청을 보내지 않는다. A03은 원본 165종 로컬 통합본, A04는 기존 등록 증빙, WORLD·MODELS·UX는 B·C·D 원본 폴더다. 원장의 A03/은 registration/을, B/는 native/를 가리킨다. 70개 기존 리소스와 565개 계획 파일을 분리한다. 각 배치의 해당 CSV 해시와 권리를 확인한 후 별도 승인을 받아야 한다. HOLD는 요청에서 제외한다. B 컨테이너가 계획하지 않은 자식을 생성하면 즉시 중단하고 원 작업 ID부터 확인한다.
