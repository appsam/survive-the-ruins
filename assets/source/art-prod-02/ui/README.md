# C02 → D02 제품 에셋

C 납품 커밋은 `4dc84fd22f97c624c9625bbe21bdee50eb6b92fc`이다. D는 C 체크아웃의 `assets/source/art-prod-01/product/`를 읽어 MAT-01·MAT-03·TOOL-07의 슬롯 전용 투명 PNG와 다른 9종의 `model-renders/` PNG를 단일 아틀라스로 패키징했다. 제작 원본은 C에 있다. [렌더·원본 파일 해시](render-manifest.json)

FAC-01·17·20·21 및 BOT-01의 실제 LOD0/1 메시를 기존 게임 렌더러 형식으로 변환했다. 각 면의 UV에서 원본 BaseColor를 샘플링한 면 색상을 사용한다. 리그·피벗·기존 근거리/모바일 LOD 선택은 보존한다. [메시 해시·바운드·삼각형·바인드](product-meshes.json)

```sh
python3 assets/source/art-prod-02/ui/package_release.py "$C_PRODUCT" "$OUT_DIR"
python3 tests/integration/art_prod_01d/check_icons.py "$PRODUCT_PLACE" --manifest assets/source/art-prod-02/ui/render-manifest.json --product "$C_PRODUCT"
```

01D 검토판과 그 원장은 보존 SHA `c7567b6af1f24847300c62c7199c8e2fc8c11c5e`에서 재현할 수 있다.
