# STR RELEASE 02

이 도구는 소유자 전용 DEV의 메모리 실행본을 오프라인에서 조립한다. 원격 쓰기와 게시 기능은 포함하지 않는다. 실행 중인 서비스에서 영수증이나 대상을 전달받지 않는다.

## 입력과 출력

- 기존 저장소 기준은 `f069918372f36af2c4ba9de0bbb07c6032db0ebe`이다. 입력은 RELEASE 01의 `review/build/R01-Playable.rbxlx`다. 117개 소스를 갖춘 이 파일의 SHA-256은 `0638bebccd55fe9c46529f89119bd1df4301dae67af142d5a9ff6be3f82ac043`이다.
- 승인 범위는 같은 검수본의 `review/registration/{01,02,03}.csv`에 고정한다. `guard.py`에서 파일별 SHA, 크기, 메시 및 이미지 수, 가격, 소유자와 대상을 확인한다. 보류 9개와 기존 70개 리소스 지문은 새로 등록할 수 없다.
- `R01`은 기존 검수본의 review 폴더, `OUT`은 비어 있는 출력 폴더다. 저장소 루트에서 Python 3.11 이상과 luau, luau-analyze, luau-compile을 사용한다. 빌드 원본을 덮어쓰지 않는다.

```sh
python3 -B tools/release_02/assemble.py "$R01/build/R01-Playable.rbxlx" "$R01/registration" "$OUT/R02-Local.rbxlx"
python3 -B tools/release_02/verify.py "$R01/build/R01-Playable.rbxlx" "$OUT/R02-Local.rbxlx" "$OUT/check.json"
python3 -B tools/release_02/persistence/check.py "$OUT/R02-Local.rbxlx" --assembled --out "$OUT/storage"
python3 -B tools/release_02/composition_test.py "$R01/build/R01-Playable.rbxlx" "$R01/registration" "$OUT/composition.json"
```

### 영수증 처리

영수증 없이 조립하면 기존 등록 경로만 남고 신규 ID는 0개다. 실등록 자료는 별도 작업 원장에 보존한다. 검수 기록을 근거로 소유자·작업 ID·SHA·종속 관계·가격 상한·심사·비공개·지정 DEV에서의 실제 로딩과 모델 크기 및 피벗을 확인한 경우에만 `--receipt`와 별도로 검증한 `--digest`를 함께 쓴다. 파일 자체에서 읽은 지문이나 외부 사용자가 제공한 값은 신뢰하지 않는다. 실등록에 사용한 작업별 응답은 `audit.py REGISTRATION OPERATIONS EVIDENCE`로 대조한다. 결과의 대상 Universe는 승인 범위다. 개별 권한 확인이나 설치 증명으로 대체할 수 없다.

1. `geometry.py`는 GLB에서 이름별로 로컬 정점·노멀·UV·인덱스를 추출해 비교한다. `crosslinks.csv`는 01의 실제 환경 공유 사례를 기록한다. `b/world02_shared.py`는 원래 SHA, 자식 이름, 메시 ID, 부모, 작업 ID 및 기하 키를 함께 고정한다. 승인된 자료의 243개 자식 연결을 유지한다. 도로의 높이 보정과 외관 피벗을 별개로 검사한다.
2. `c/batch01.py`는 기존 6본, PBR 및 색상 경로를 구분하고 166개 제품 GLB를 검증한다. 검증이 누락되면 합본이 생성되지 않는다.
3. 환경의 공유 ID 검사가 끝나면 D에는 동일 외부 메시의 참조만 하나로 줄인 사본을 건넨다. UI 원본 88개와 기존 경로를 합치면 슬롯 165개, 상세 90개가 대상이다. 이 숫자는 코드상 연결 범위다.
4. 01의 실제 결과가 확정되기 전에는 02와 03을 활성화할 수 없다. `composition_test.py`는 임시 폴더에서만 일부 가상 영수증을 만들어 연결 시험을 하며 출력 Place를 남기지 않는다.

## 실행 품질 및 데이터 보호

화면 전송을 서버 판정 직후 한 번으로 합쳤다. AI, 공격, 피해, 아이템, 제작 및 이동 계산은 유지한다. 캐릭터의 동일한 속성값 쓰기를 줄이고 카메라 및 UI 해제 시 이벤트를 정리한다. 5초 단위의 DEV 출력에는 화면명, 주야간, 실제 속도, 관측한 표시 오차, 교체 및 접촉 표본 수가 포함된다. 접촉 표본은 마커 상태 변화다. 실제 공격 명중은 서버 피해 결과로 확인한다.

[종료 저장 시험](persistence/RECORD.md)은 8초 예산을 그대로 유지한다. 장기 장애에는 미확정 상태를 남긴다. 실제 DataStore와 구매는 비활성이다. [macOS 관측](performance.py)은 기존 v5 Player의 5초 구간과 별도 시각의 프로세스 샘플을 나누어 집계한다. 연결 해제 이후 자원 사용량을 게임 프레임과 합산하지 않는다.
