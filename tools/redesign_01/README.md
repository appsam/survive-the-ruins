# Survive the Ruins · 08번 환승 정류소

STR-REDESIGN-01-PERSISTENT는 미게시 Studio의 첫 12분을 위한 독립 실험이다. 기존 비공개 DEV에 게시하지 않는다. 원본 파일은 작업 디렉터리 밖에 보관한다.

## 재현

소유자 권한의 v7 XML SHA-256은 `43fdfd111d02c8fa31fd9704b0c4938a007d3ec489768731371138b7571a6bee`다. v7을 다시 만들어야 한다면 tools/release_02_continue/build.py에 동결된 배치 01 v6 XML과 새 출력 경로를 전달한다. 등록 에셋과 대용량 Place는 Git에서 제외한다. Python 3, luau, luau-compile을 PATH에서 사용한다.

```sh
python3 -B tools/redesign_01/build.py "$V7" "$OUT"
python3 -B tools/redesign_01/qa/verify_slice.py "$V7" "$OUT"
luau tools/redesign_01/qa/contact.luau
```

OUT은 아직 없는 rbxlx 파일 경로다. 옆에 같은 이름의 json 원장이 생긴다. 배포 사본은 c5a30a7f6f8e74b5cdcc4ec607c90c23ec497adff736387c1c6375d940dc2076, 기존 118개 중 110개 원문 유지, 8개 수정, 7개 추가다. Studio 저장 시 XML 직렬화가 달라질 수 있으므로 검수본 복사본에서만 실행한다.

소유자 계정으로 미게시 파일을 열고 Play 단독 모드를 쓴다. Run과 클라우드 Place는 서버 가드에서 제외한다. WorldView가 ACTIVE이며 08번 정류소가 보이는지 확인한다. 상태와 구매 처리는 기존 메모리 전용 가드를 유지한다. 종료 후 진행 보존을 기대하지 않는다.

## 변경 지점

- level, accent, streets, terminal, junction이 정류소와 합류부를 조립한다. 가림은 Cover와 기존 Camera에, 상자의 국소 조명은 Departure에 있다.
- build.py는 기존 118개 스크립트와 고정된 입력을 대조한 뒤 새 트리만 조립한다. 서버의 일반 추격 선분은 StopAtContact에서 검사한다. 공격 접촉·피해·확률·수량은 기존 정의를 쓴다.
- 클라이언트에서 Scene과 MotionPose가 자세와 손 추종, Traveler가 선택형 R15 의상, Finish가 HUD를 맡는다. Sense와 ReadThreat는 시선 내 위협만 강조한다. FieldRead의 거리 표는 생성 시 정본에서 읽는다. 마지막 판단은 서버가 한다.

## 재현과 한계

qa 폴더의 Studio 도구는 제품에 삽입되지 않는다. 소유자의 새 미게시 Studio Play에서 검수 클라이언트로 한 번에 한 시나리오만 실행한다. 일반 플레이에는 필요 없다.

- studio_motion과 studio_cast는 시험 마커 및 별도 카메라를 사용한다. 실제 전투나 자동화의 근거로 사용할 수 없다.
- studio_day, studio_standoff, studio_retreat는 첫 물자 위치를 알고 있다. 클라이언트의 Humanoid 이동과 실제 서버 명령으로 동선을 측정한다. 정상 생성된 빈 가방이 필요하다. 툴에서 만든 입력으로 물리 키, 터치, 발견성, 재미를 판정하지 않는다.
- diagnose.py의 입력은 비식별 처리한 기존 단일 v7 이벤트 JSON과 새 evidence 디렉터리다. 17개 실패에 대응하는 원시 시선·명중점 정보는 없다. 근접 실패의 원인을 행마다 추정하지 않는다.
- 검수 ZIP의 index.html에 영상, 시점, 실패 사례, 성능과 다음 판정 조건이 있다. 보류된 배치, 실계정 저장, 결제 및 배포는 이 도구가 다루지 않는다.

## 식량 검증 추적

원래 studio_retreat는 실패 재현용이다. 이 기록은 GameplayView에서 허기를 찾으므로 식량을 사용하지 못했다. 보완판 studio_ration은 별도 ClientState 인스턴스가 실제 StateSync를 받는다. 기본값은 수령·한 번 섭취까지 검사하는 짧은 검수다. 같은 로컬 판에서 실제 음식이 있을 때 studio_meal_check는 추가 지급 없이 기존 식량 1개 감소와 포만도 상승을 함께 검사한다. 마지막 KeepAlive가 완료 직후 INVALID_TARGET으로 닫힐 수 있으므로 소비 결과를 별도로 읽는다. 수정된 장기 경로는 아직 다시 통과하지 않았다.
