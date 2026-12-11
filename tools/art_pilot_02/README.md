# ART-PILOT-02 제품 연결 후보

기준 Git 2cf70088e8e902bc999dcbb91f37871d927d9f8b의 tools/art_pilot_01 모듈 7개와 동결 ART04 일반 Place를 입력으로 사용한다. 입력은 읽기 전용이고 출력 디렉터리는 새로 생성한다. 기존 D의 소스나 원본 Place를 수정하지 않는다. 이 단계에서 만들어진 Place는 **등록 기능 비활성** 검토본이다.

## 재현

저장소에서는 이 디렉터리가 tools/art_pilot_02이다. 검토본만 가지고 있으면 압축을 푼 A/code/tools/art_pilot_02를 아래 TOOL에 사용한다. REPO는 승인 커밋을 보유한 저장소, READY는 기존 ART-READY-01 디렉터리, PILOT은 ART-PILOT-01/report/pilot, OUT은 새 작업 경로로 지정한다. Python 3, Luau CLI, Git을 사용한다.

```sh
TOOL="$REPO/tools/art_pilot_02"
python3 -B "$TOOL/preflight.py" --repo "$REPO" --ready "$READY" --pilot "$PILOT" --dest "$OUT/inputs"
python3 -B "$TOOL/build.py" --repo "$REPO" --local "$READY/play/S01-ART04-LOCAL.rbxlx" --out "$OUT/build"
python3 -B "$TOOL/test.py" --repo "$REPO" --build "$OUT/build" --dest "$OUT/tests"
python3 -B "$TOOL/analyze_modules.py" "$OUT/build/linked" "$OUT/tests/types.json"
python3 -B "$TOOL/studio_check.py" "$OUT/build" "$OUT/studio.luau"
```

마지막 명령은 임시 테스트 코드를 생성한다. 사용권을 확인한 미게시 Play의 Client에서만 별도 실행한다. 빈 MeshPart, 가상 리그 및 가짜 전송기를 사용하고 실제 화면이나 스킨을 검증하지 않는다. 모듈을 얹은 폴더는 DataModel 밖에서 파기한다. 별도 콜드 부팅이나 자동 입력이 필요 없다.

## 경계와 적용 순서

* 기존 Rojo 재현 경로는 tools/art_ready_01/README.md를 따른다. 이 도구는 재현된 일반 XML의 SHA-256을 먼저 검증하고 네 클라이언트 소스에만 연결부를 추가한다. 모든 변경을 역적용한 메모리 트리를 원본 전체와 대조한다. 검수 HERO 입력과 다른 버전은 거부한다. 메타데이터와 해시는 link.json, 실제 삽입부는 client-hooks.diff에 남는다.
* Registry는 LOCAL로 고정하고 활성 행을 넣지 않는다. 승인 후에는 별도 코드 검토로 Registry와 빌드 차단 조건을 함께 변경한다. 공개된 키, 원본 파일 지문, 소유 유형·ID, Universe 및 시작 Place, 승인·비공개·권리·비용 상태와 개별 심사·권한을 확인해야 한다. 런타임은 실제 DataModel과 직접 비교한다. 로컬 상태나 호출자가 넘긴 경험 ID를 신뢰하지 않는다. 서버 보안이나 Roblox의 실제 권한 검사를 대신하지 않는다.
* 승인된 등록 뒤에는 ReplicatedStorage/PilotTemplates 직속 Model을 S01-BL04.FrontWall, FAC-17, BOT-01, DEFAULT_R15 이름으로 넣는다. MeshPart.Name은 PilotBindings.meshes 키와 일치해야 한다. 로컬 피벗·축·단위와 bind pose를 반입 때 대조한다. 각 MeshPart에 단일 SurfaceAppearance를 사용하고 TextureContent는 비운다. 이미지·메시 URI와 전체 채널을 검증한다. 새 모델을 얻기 전에는 기존 표시를 유지한다. 등록 후보에는 두 번째 LOD ID가 없다. 가까이서 등록본을 불러온 뒤 멀어지면 기존 모델을 보존한다. 등록된 두 LOD의 실측은 후속이다.
* 클라이언트의 실제 Bootstrap 슬롯, DetailRenderer 선택과 해제, MeshLibrary 획득, Scene 갱신·해제 경로에서 호출한다. 등록되지 않은 외형·ID, 제한 상태, 실패 시 기존 표시를 유지한다. 대기 한도 6초는 이 프로필의 기술 후보이며 게임 규칙에 쓰지 않는다. 전송 취소와 세대 검사를 함께 사용한다. 로봇은 기존 6본과 Scene의 포즈 평가를 사용하고 R15는 Fit/Index의 보정을 사용한다. 캐릭터 원본의 장비·Accessory·루트, 서버의 충돌·전투·저장 계약은 유지한다.
* 제품용 서버 구동을 허용하는 변경은 없다. Main은 기존 Environment.localStudio 조건을 유지하므로 비공개 경험에 게시하는 것만으로 전체 게임이 구동되지 않는다. 정식 서버 환경과 세션 계약의 활성화는 별도 검토가 필요하다. 등록용 Place와 D의 디자인 검수 자료는 별도이며 서로 다른 파일의 화면을 합본 구동 증거로 사용하지 않는다.
* tests/api.types.luau는 CLI의 제한된 구조 검사 전용이다. 10개 모듈은 직접 검사하고 5개는 분석 사본에만 Roblox 타입을 추가한다. 타입 검사에서 실제 권한, 리소스 표시 여부, 리그의 가중치와 애니메이션, 실기기 성능을 판정하지 않는다.
