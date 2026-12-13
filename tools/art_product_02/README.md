# ART-PRODUCT-02 · Session A

승인 조상은 `0259c7e01ae0d8a0d392fa67398a9b3226900d90`이다. 이 폴더의 빌더가 ART-PRODUCT-01의 일반 XML에 검수용 외형을 적용한다. 기본 Rojo 빌드만 실행하면 동결된 외부 제작물이 들어가지 않는다. 일반 파일과 권위 관찰용 사본, 준비 물자 시험, 배포 검토용 파일을 분리한다.

## 재현

저장소 루트에서 Python 3.14 이상(compression.zstd), ffmpeg, Luau와 기존 Rojo를 사용한다. 검증을 끄는 `-O`는 사용하지 않는다. 경로 인수는 절대 경로이며 자세한 입력 지문은 `assemble.py`에 있다.

| 변수 | 기존 동결 인계본 내 위치 |
|---|---|
| NORMAL | ART-PRODUCT-01/build/final/STR-PRODUCT-01-LOCAL.rbxlx |
| DIST | ART-WORLD-EXPAND-01-Districts |
| S02 | ART-WORLD-EXPAND-01 |
| B01 | ART-MODEL-EXPAND-01/packet. 형제 폴더 batch02, batch03도 사용 |
| PACK | ART-MODEL-EXPAND-02/packets/B01-B03. 후속 B04~08은 원장 대조에만 사용 |
| ICONS | ART-PRODUCT-01D-C03 |
| PILOT | ART-PILOT-04 |
| OUT | 새로 만들 로컬 검수 디렉터리 |

```sh
T=tools/art_product_02
LOCAL="$OUT/STR-PRODUCT-02-LOCAL.rbxlx"
python3 -B "$T/assemble.py" "$NORMAL" "$DIST/review/A-local-input.zip" "$PACK" "$ICONS/candidate/src/client/art" "$LOCAL"
python3 -B "$T/verify.py" "$NORMAL" "$LOCAL" "$DIST" "$S02" "$B01" "$PACK" "$ICONS" "$PILOT" "$OUT/evidence"
python3 -B "$T/stage_dev.py" "$LOCAL" "$OUT/STR-PRODUCT-02-DEV-HOLD.rbxlx"
python3 -B "$T/image_probe.py" "$LOCAL" "$OUT/image_probe.luau"
python3 -B tools/art_product_01/worker.py "$LOCAL" "$OUT/Worker02-FIXTURE.rbxlx"
python3 -B tools/generate_data.py --check
rojo build default.project.json --output "$OUT/core.rbxlx"
python3 -B tests/unit/core01/check_data.py "$OUT/core.rbxlx"
python3 -B tests/integration/content06/check_host.py "$OUT/core.rbxlx"
python3 -B tests/unit/proto10/check_slice.py "$OUT/core.rbxlx"
```

일반 XML의 검수 SHA-256은 `3df69bbb8237f33352428956f2d074226f7fd4fb314f3d9e974171639e90851a`다. 압축 라이브러리와 XML 직렬화가 다른 환경에서는 동일 SHA를 먼저 확인한다. 인계본과 다르면 배포 후보를 만들지 않는다. 대용량 XML과 제작 원본은 Git 추적에서 제외했다.

## 실행 경계

- 일반 파일은 로컬 Studio의 소유자 단독 Play에서 실행한다. 서버와 플레이어, 인벤토리, 저장소, 기존 UI 명령은 동결본과 동일하다. 실제 플레이용으로 열 파일은 LOCAL 한 개다.
- 사전 등록한 31개 ID는 원래의 소유자 단독 표시 경로를 사용한다. 외형은 기존 렌더러가 먼저 표시하고 승인된 원격 리소스가 준비되면 교체한다. 나머지는 LOCAL의 압축 패킷 또는 기존 대체 모델을 사용한다.
- `Districts.client.luau`는 카메라 거리로 두 블록까지 선택하고 가까운 한 곳에 근거리 LOD를 우선한다. 준비 중인 교체본은 상주 블록 수에 포함하지 않는다. 신규 메시를 한 번에 하나씩 구워 편집 객체를 해제한다. 동일 기하와 이미지의 참조가 0이면 반환한다. 교체 실패 시 기존 표시 또는 원래 월드가 남고 재시도를 지연한다. 시각 파트에 물리 충돌, 접촉, 질의를 부여하지 않는다.
- `tour.luau`와 `seam.luau`는 Client 카메라만 옮긴다. `paths.luau`는 Server에서 출입구부터 건물 중앙까지 경로만 질의한다. `check_models.luau`는 실제 AcquireVisual 결과를 읽고 폐기한다. `gallery.luau`와 생성된 image_probe는 격리한 표시 전용 시험이다. 이미지 시험은 별도 실행 컨텍스트에서 상세 표시기를 묶는다. `check_images.luau`는 생성기 템플릿으로 단독 실행하지 않는다.
- 준비 물자 시험은 기존 worker.py가 별도 파일에 시험 재료와 작업 명령을 넣는다. 도달 조건은 전선·배터리·로봇 제작, 목재 입고, 충전 중 에너지 증가 및 자동 복귀다. 무료 성장 통계에서 제외한다.
- 저장 비교는 기존 build_progression.py가 관찰자를 붙인 사본과 solo_rejoin.py가 만든 127.0.0.1 메모리 저장소를 썼다. 같은 프로세스를 유지한 두 번의 Solo Play만 비교한다. 임시 URL과 저장 행은 배포하거나 보존하지 않는다. 실행 중인 일반 Place와 서로 저장소를 공유하지 않는다.
- DEV-HOLD는 미게시 검토본이다. 기존 V4와 별개로 소유자·Universe·Place 검사와 승인 전 차단을 두고 실행 스크립트 11개를 껐다. 실제 배포 전 비공개 대상, 네이티브 리소스 범위, 부팅 및 저장 정책, 백업·복원·롤백을 따로 검수한다.

원본 증빙의 `evidence` 폴더에 대해 `python3 -B tools/art_product_02/review.py evidence`로 결과를 재계산한다. 검수 ZIP의 evidence와 사진은 함께 유지한다. 시험 결론은 [results.md](results.md)를 참조한다.
