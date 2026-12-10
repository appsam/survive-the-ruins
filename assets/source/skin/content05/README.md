# CONTENT-05 외형 원본

`FieldLibrary.blend`에는 정본 콘텐츠 137종, 플레이어 테마 3종, 로봇 6종의 테마 18종, 적·보스 7종이 있다. 원점은 발밑이며 +Z가 모델 앞쪽이다. 작품은 프로젝트 자체 제작물이고 D04의 DistrictKit 원본 재질, 작업 로봇, 워커, 소품 모듈을 재사용했다. 원장에는 모델별 GLB 경로·SHA-256·관절·삼각형 수·아이콘 좌표와 소스 파일 해시가 있다.

| 테마 | 플레이어와 로봇에 공통으로 보이는 형상 |
| --- | --- |
| 탐사지기 | 넓은 후드 챙, 비대칭 램프, 양쪽으로 갈라진 우의 |
| 용접공 | 차광 바이저, 한쪽 어깨 보호대, 등짐과 케이블 릴 |
| 야간 측량사 | 이중 관측 렌즈, 잠망경, 나침반 날개와 긴 코트 |

로봇 역할은 집게, 굴착기, 방패·충각, 조준 포탑, 양팔 천공기, 중장 갑판으로 구별한다. 스킨 미리보기는 독립 모델이다. 실제 캐릭터·로봇은 현재 SESSION/FULL과 일치하는 GameplayView에서 보유와 장착이 함께 확인된 테마만 표시한다. 기준 HEAD에서 해당 권위 투영은 통합 대기다. 선택된 무기와 도구는 서버의 퀵슬롯 참조·현재 선택·가방 항목으로 표시한다.

## 엔진 반입

`package_art.py`는 각 GLB의 실제 정점, 인덱스, 재질, 관절 가중치와 역바인드 행렬을 읽는다. 클라이언트가 해당 형상을 그릴 때만 EditableMesh와 MeshPart를 만들며, 동일 종류의 인스턴스들은 메시를 공유한다. 각각의 동작은 독립된 Bone.Transform으로 제어한다. 권한이나 메모리 예산 때문에 생성이 실패하면 D04 방식의 네이티브 Part 조립 모델을 사용한다. 모델의 `RenderPath`에 `GLB_MESHPART` 또는 `NATIVE_PROXY`가 기록된다. 영구 Asset ID는 사용하지 않는다.

아이콘은 같은 GLB 삼각형을 48×48 타일에 투영했다. 정적 원본은 `icons.png`이고 런타임은 동일 RGBA 픽셀을 한 장의 EditableImage로 공유한다. 이미지 생성이 불가능한 기기에서는 아이템별 ViewportFrame이 표시된다.

`WorkerMotions.blend`와 `WorkerMotions.glb`에는 이동·공격·작업·피격·파괴가 각각 편집 가능한 이름 있는 클립으로 들어 있다. 게임과 Blender는 `src/client/art/Motions.json`의 같은 6관절 포즈를 사용한다. 각 키의 순서는 시간(초), 몸통 피치·롤, 머리 요, 왼다리·오른다리 피치, 왼팔·오른팔 피치, 왼팔·오른팔 롤, 수직 이동(stud)이다. 회전 단위는 도다.

엔티티의 실제 위치 변화, HP 하락, 로봇 Activity와 성공한 플레이어 통합 액션을 읽어 재생한다. 기준 HEAD에 없는 개별 적의 공격 시점, 아이템 ID 없는 드롭, 제거 원인이 없는 소실은 통합 포트가 필요하다. Studio QA의 개별 동작 재생 시연은 로컬 마커 fixture다.

## 재생성

저장소 루트에서 Blender 5.2 LTS와 표준 Python 3으로 순서대로 실행한다.

```sh
blender --background --python-exit-code 1 --python assets/source/skin/content05/blender_build.py
blender --background --python-exit-code 1 --python assets/source/skin/content05/blender_motion.py
python3 assets/source/skin/content05/package_art.py
python3 tests/integration/content05/art_check.py
```

미공개 로컬 Studio Play의 클라이언트에서 `tests/integration/content05/art_studio_probe.luau`가 반환하는 함수를 실행하면, 전용 마커를 통해 5개 동작의 팔 변환 변화와 원래 마커의 보존·복원을 검사한다.
