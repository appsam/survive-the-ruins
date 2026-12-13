# ART-PRODUCT-03

기준은 `ff4054169cbbab4bdfd96932c44c60ebf41ecc9e`이다. 작업은 미게시 검수본 조립과 테스트로 제한했다. 원격 DEV v4, 저장소, 정본 및 Studio 공용 입력을 사용하지 않는다. 아래 경로 변수는 로컬 동결 폴더다. 저장소 루트에서 Python 3.14 이상, git, Luau, Rojo를 사용한다.

| 변수 | 내용 |
|---|---|
| L | 검수 02 일반본 STR-PRODUCT-02-LOCAL.rbxlx, 3df69bbb… |
| B3 | ART-PRODUCT-03B/Bridge03. 같은 상위 폴더의 Details03, Edge03도 필요하다 |
| B9, B | ART-WORLD-EXPAND-01-Districts 및 ART-WORLD-EXPAND-01 |
| Y | ART-MODEL-EXPAND-02/FINAL. 165개 원본 경로가 바뀌면 동일한 파일 트리를 보존한 별도 환경에서 대조한다 |
| UI | ART-MODEL-EXPAND-02D/B08. all165.csv와 candidate/src/client/art |
| A | ART-PILOT-04. 등록 이력은 evidence/resources.json으로 식별한다 |
| OUT | 이전 결과가 없는 검수 디렉터리 |

```sh
export PYTHONPATH=tools/art_product_02:tools/art_pilot_01
X=tools/art_product_03
V="$OUT/build/final/STR-PRODUCT-03-LOCAL.rbxlx"
python3 -B "$X/build.py" "$L" "$B3" "$Y" "$UI" "$V"
python3 -B "$X/stage_dev.py" "$V" "$OUT/build/STR-PRODUCT-03-DEV-MEMORY.rbxlx"
python3 -B "$X/registration.py" "$V" "$Y" "$A" "$OUT/registration"
python3 -B "$X/batch_one.py" "$OUT/registration"
# READY는 동결 ART-READY-01 루트이다.
python3 -B "$X/reconcile.py" "$OUT/registration" "$READY" "$A"
```

빌드는 원본 SHA 및 정본 연결, 청크 바이트, 삼각형과 본 수, 최종 스크립트 112개의 변경 집합을 검사한다. B03의 경계·실내·UV 보정과 D의 재시도 패치를 순서대로 적용한다. 전체 Rojo 빌드는 정본 회귀용이며 외부 제작 입력을 포함한 조립물과 구분한다. verify03.py는 증빙 재검사 전용이다. 실제 계측에 사용한 직전 LOCAL 사본을 build/에, Studio 모델 결과를 evidence/model-audit.json에 보존한 뒤 아래와 같이 대조한다. 두 조립본의 코드와 모델·아이콘 트리 일치가 필요하다.

```sh
python3 -B "$X/verify03.py" "$L" "$V" "$B9" "$B" "$Y" "$A" "$OUT/evidence"
python3 -B "$X/fault.py" "$X/Districts.client.luau" > "$OUT/fault.luau"
```

## 시험 경계

- Studio 로컬 전용이다. 일반본은 빈 가방, 정상 시계, 메모리 저장이다. 닫은 다음 자동 복원용으로 사용하지 않는다.
- 성장 시험은 기존 build_progression.py의 읽기 관찰자와 solo_rejoin.py의 127.0.0.1 메모리 어댑터를 사용했다. 일회용 URL과 사용자 식별자가 포함될 수 있는 시험 파일을 공유하지 않는다. 검수 ZIP의 automation에 실제 실행된 운전기 스냅샷을 분리한다.
- worker_probe.py는 별도 준비 물자와 위치 설정을 사용한다. 첫 로봇을 무료 성장으로 집계하지 않는다. 다음 Play에서 보존 시설이 있으면 다시 지급하지 않는다.
- check_models, check_images, display, atlas_failure, native_probe, map_cycle, tour, seam, observe는 미게시 전용 Studio 검수 코드다. fault.py는 공개된 조명이나 맵을 건드리지 않는 가짜 컨테이너에 실제 표시·해제 코드를 적용한다. 마우스나 키보드를 주입하지 않는다.
- 장면 교체는 새 층을 전부 준비해 표시한 뒤 이전 층을 해제한다. 숨김은 부품별 소유 횟수로 관리한다. 메모리 기록은 Studio의 측정값과 표시·준비·캐시 인스턴스 수를 분리한다. 텍스처 RGBA 수치는 계산치다.
- DEV-MEMORY는 승인된 대상 소유자 전용 메모리 후보이고 기존 DEV-HOLD와 다르다. Place 또는 Universe가 다르면 비활성화한다. 게시와 저장소 활성화는 별도 승인 사항이다.
- 등록 도구는 로컬 파일을 생성한다. first-only.csv가 최소 요청 후보이고 approval.csv는 S01/S02 확장 가정이다. Model 컨테이너와 Mesh가 GLB당 1개씩이라는 가정이다. 권리·비용·심사·대상 확인 전에는 전송하지 않는다.

검수 패키지 루트에서 Python 3으로 결과를 재집계할 수 있다.

```sh
python3 -B source/tools/art_product_03/acceptance.py evidence
```
