# CONTENT-04 재현 절차

일반 Place는 저장 모델을 ServerStorage에 보관한다. 별도 검수 Place는 제작 모듈을 실행해 같은 정본으로 시내와 촬영용 갤러리를 만든다.

```sh
mkdir -p build
python3 tools/generate_data.py --check
rojo build default.project.json -o build/content04-base.rbxlx
python3 tests/integration/content04/check_map.py build/content04-base.rbxlx
rojo build tests/integration/content04/studio.project.json -o build/STR-CONTENT04-D-QA.rbxlx
```

두 번째 Place를 미게시 로컬 Studio에서 Play한다. 서버의 Workspace.Content04Report 속성에는 경로별 시도 수와 실패 ID, AuthorityProbe에는 파밍·건설 결과가 기록된다. CameraShot을 Gallery, Props, Block, Map, Walk로 바꿔 시점을 확인한다. Walk에서는 첫 주택 S01-BL01 입구로 아바타를 옮긴 뒤 실제로 걸어 들어간다. 출입구의 최종 폭은 15 studs다.

원본을 재생성할 때 Blender 5.2.5 LTS로 `blender --background --factory-startup --python-exit-code 1 --python assets/source/content04/blender_build.py`를 실행한다. `python3 assets/source/content04/import_kit.py`가 GLB에서 Studio 형상·재질·충돌 키트와 권리 원장을 만든다. 폐쇄 상태의 서버 Workspace.RuinsDistrict 모델 한 개를 Studio 로컬 바이너리 모델로 내보내 `src/server_assets/content04/RuinsDistrict.rbxm`에 보관하고 원장 생성을 다시 실행한다. 이번 제출에서는 Studio SerializationService로 해당 모델을 직렬화했다. 정적 맵에 실행 스크립트가 없는지 일반 Place 검사로 확인한다.

`studio.project.json`은 공통 Main을 로드하지 않는다. AuthorityProbe의 서버·공통 모듈은 승인된 소스에서 읽는다. 최종 게임의 맵 선택, 카메라 등록, 전력/개척 상태 연결은 [통합 요청](../../../docs/evidence/CONTENT-04/README.md)에 있다.
