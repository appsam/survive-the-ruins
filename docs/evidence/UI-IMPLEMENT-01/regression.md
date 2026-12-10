# STR-UI-IMPLEMENT-01 회귀 결과

승인 기준 2db33fcad0f78c6228b8095d73c4f7967a2ff96a에서 분기한 제품 코드 커밋 `3b4419a9614e3e7aabbe0667a62bc68308943cc4`의 소스로 검사했다. 모든 서비스·프로토콜 회귀는 일반 Rojo Place의 실제 ModuleScript를 읽어 실행했다. 모바일의 기존 authority-trace 파일 검사는 이전 영상·로그의 무결성 확인이다. 이번 버전의 실제 Studio 입력 결과는 별도 Studio 증빙을 따른다.

|대상|검증 결과|
|---|---|
|정본·빌드|python3 tools/generate_data.py --check 통과. Rojo 7.7.0으로 default.project.json 빌드 성공|
|Luau|src의 84개 Luau 파일 컴파일 통과. Require graph: 78 ModuleScripts, 0 unresolved edges, 0 cycles. 빌드 안의 ModuleScript 및 검사 하네스에 standalone luau-analyze를 적용했다. LocalScript와 Script의 엔진 타입에 대해서는 컴파일만 수행했다.|
|기존 28개 진입점|CONTENT-06의 21개 단위 검사와 PROTO-07·CONTENT-04/05/06 통합 검사 7개 통과. CORE-06, R01~R09, PROTO-08/10, 정본·지도·아트·SFX·명령·데이터 분리 회귀 포함|
|모바일 회귀|PROTO-10 모바일 명령 피드백 및 기존 T2-C authority trace 검사 통과|
|클라이언트 추가 검사|ui_redesign_localization-check_catalog, ui_implement01-telemetry_spec, ui_redesign_localization-recovery_spec, ui_implement01-rojo-mirror 통과. 12개 언어 각각 725개 키의 표와 매개변수를 검사했다.|

제품 Place SHA-256은 `dfc40064901aa0dc51e2fb2554a91fd401faf108111354844e7d84e2adde3532`이다. 검사 전·후 src 원문 트리 SHA-256은 `2d8ab921d23f6ee08a385c768a14899f5c1ffc65039f698f8c3856ed4d402f92`이다. 트리 해시는 정렬한 파일마다 저장소 상대 경로, NUL 바이트, 파일 내용을 순서대로 SHA-256에 누적했다.

총 37개 명령이 종료 코드 0으로 완료됐다. 각 명령, 출력과 소요 시간은 [실행 기록](regression-results.json)에 보존했다.

## 재현

도구는 Python 3.15.2, Rojo 7.7.0, Homebrew Luau를 사용했다. 저장소 루트에서 다음과 같이 실행한다.

```sh
python3 tools/generate_data.py --check
rojo build default.project.json -o /tmp/ui-implement01-product.rbxlx
rg --files src -g "*.luau" -0 | xargs -0 luau-compile --null
python3 tests/unit/content02/check_economy.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/core01/check_data.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/core02/check_place.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/core03/check_place.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/core04/check_inventory.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/core05/check_save.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/core06/check_base.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto01/check_proto.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto02/check_enemy.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto03/check_resources.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto04/check_crafting.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto05/check_power.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto06/check_robot.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto08/check_client.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto09/check_death.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto10/check_slice.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto_integration/check_integration.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/proto_ports/check_ports.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/review_fix01/check_review.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/review_fix02/check_review.py /tmp/ui-implement01-product.rbxlx
python3 tests/unit/review_fix03/check_review.py /tmp/ui-implement01-product.rbxlx
python3 tests/integration/proto07/check_asset.py /tmp/ui-implement01-product.rbxlx
python3 tests/integration/content04/check_map.py /tmp/ui-implement01-product.rbxlx
python3 tests/integration/content05/art_cache_check.py /tmp/ui-implement01-product.rbxlx
python3 tests/integration/content05/art_check.py /tmp/ui-implement01-product.rbxlx
python3 tests/integration/content05/feedback_check.py /tmp/ui-implement01-product.rbxlx
python3 tests/integration/content05/ui_check.py /tmp/ui-implement01-product.rbxlx
python3 tests/integration/content06/check_host.py /tmp/ui-implement01-product.rbxlx
python3 tests/integration/proto10_mobile/check_client.py /tmp/ui-implement01-product.rbxlx
python3 tests/integration/proto10_mobile/check_trace.py
python3 tests/unit/ui_redesign_localization/check_catalog.py
luau tests/unit/ui_implement01/telemetry_spec.luau
luau tests/unit/ui_redesign_localization/recovery_spec.luau
python3 -c 'from pathlib import Path; import runpy, sys; runpy.run_path("tests/unit/core02/check_place.py")["main"](*(Path(s) for s in sys.argv[1:]))' /tmp/ui-implement01-product.rbxlx tests/unit/ui_implement01/snapshot_confirmation_spec.luau tests/unit/ui_implement01/view_changes_spec.luau
```
