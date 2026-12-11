# 512px 상세 이미지

`detail-pngs.zip`에는 CONTENT-05 모델 ID별 512×512 투명 PNG 원본 165장이 들어 있다. 품목 137종과 프레젠테이션용 모델 28종이다. 렌더링 원본·픽셀·압축 데이터의 SHA-256, 실제 알파 경계, 카메라 설정은 `detail-manifest.json`에서 ID로 조회할 수 있다.

| 화면에 사용한 입력 | 수량 | 출처 |
| --- | ---: | --- |
| CONTENT-05 모델 | 153 | 프로젝트의 FieldLibrary.blend와 ID별 GLB |
| ART-PROD-03C 모델 | 9 | 승인 커밋 0351b17의 Blender 원본 및 LOD0. 개별 SHA-256과 Git blob은 `c03-sources.json`에 있다. |
| ART-PROD-04C 이미지 | 3 | MAT-01, MAT-03, TOOL-07. C의 1280px 모델 렌더에서 만든 승인 512px PNG를 바이트 그대로 보존했다. `c04-icon-mapping.json`은 C의 원본 매핑이다. |

D 렌더는 Blender Cycles CPU에서 D03의 카메라 방향, 절차적 재질, AgX 색 관리 및 조명을 재사용한다. 각 품목을 독립적으로 512픽셀에 렌더한 후 알파 실루엣의 중심과 폭을 측정한다. 경계가 목표를 벗어나면 실제 직교 카메라를 이동하고 렌즈를 조정해 다시 렌더한다. 최종 실루엣의 긴 변은 약 430픽셀이다.

`DetailPlates.rbxmx`는 ID마다 독립적인 zstd 프레임 한 개를 저장한다. 압축 해제한 데이터의 처음 4바이트에는 little-endian uint16 너비와 높이가 있다. 그 뒤에는 위에서 아래, 왼쪽에서 오른쪽 순서의 8비트 RGBA가 이어진다. ID의 StringValue들을 이름순으로 읽고 Base64를 각각 해제한 뒤 압축 바이트를 이어 붙인다. zstd 프레임의 명시적 원래 크기는 헤더를 포함해 1,048,580바이트다.

## 재현

Blender 5.2 LTS, Python 3, ffmpeg, zstd를 사용한다. `C_PRODUCT`는 커밋 `0351b17b4f1754ffc17bfdd47f93ba09d76f9a7b`의 `assets/source/art-prod-01/product` 경로다. `C_ICONS`는 C가 제공한 `C04-icons.zip`으로, 입력 SHA-256은 원장에 기록했다. 세션 D 저장소 루트에서 실행한다.

```sh
blender -b -t 5 --python-exit-code 1 -P assets/source/art-prod-04/ui/render_detail.py -- "$PWD" "$C_PRODUCT" "$RENDER_DIR"
python3 assets/source/art-prod-04/ui/pack_details.py "$PWD" "$RENDER_DIR" "$C_ICONS" "$PWD"
python3 tests/integration/art_prod_04d/check_detail_assets.py --c-product "$C_PRODUCT"
```

검증기는 165개 프레임을 모두 복호화해 원본 PNG와 픽셀 단위로 비교하며, 알파 경계, 모델 입력, C04 교체 이미지, 조각 순서와 크기를 확인한다. `--place`에 Rojo가 빌드한 XML Place를 지정하면 실제 Place 안에 직렬화된 StringValue를 검사한다.
