# ART-READY-01 · 동결 메시 캐시 기술 검증

**모델은 같은 키로 회복했지만 `LastMeshError`는 남았다.** 이 속성은 마지막으로 기록된 한 오류를 유지한다. 모델 ID, LOD, 시각이 들어 있지 않고, 다른 키의 실패가 이전 값을 덮어쓴다. 현재 모델의 표시 경로는 그 호출이 반환한 모델의 `RenderPath`와 성공 시의 `ProductMeshLOD`로 확인할 수 있다.

## 입력과 실행

- 실제 일반 Place SHA-256은 `a227b3a2bc380a369a85d86800307a66fb45c3223f2bc4bc181fddb78e9c4121`이다.
- `/StarterPlayer/StarterPlayerScripts/Client/art/MeshLibrary`의 Source SHA-256은 `26108055616c51367826574b5fa88e3ec3018803abe13b3adc6a0ce87a2eed51`이다.
- 그 자식 `HeroSurface04`의 Source SHA-256은 `00cf19aaa63e57c59e45b0ea43002527d4d7c0d8a40bda1f14cbe744264768aa`이다.
- 원래 `tests/integration/content05/art_cache_check.py`의 SHA-256은 `3f2a2be90575b955618df90b87728587db18898ae7530df1766ffd4a5147afe4`이다. 재현을 위해 동일 파일을 동봉했다. Python 3, Luau CLI 및 luau-compile이 필요하다.

```sh
python3 run.py /path/to/S01-ART04-LOCAL.rbxlx --out /tmp/mesh-cache-results
```

실행기는 Place와 두 Source 및 기존 검증 파일의 지문을 검사한다. 임시 디렉터리에서 Luau를 실행하며, 결과 JSON과 각 시나리오의 로그를 지정 경로에 쓴다. 제품 저장소나 Studio를 수정하는 절차는 없다. [실행 결과](results/results.json)

## 기존 검증 보존

기존 스크립트는 전달된 Place를 읽지 않고 checkout 파일을 읽는다. [기존 checkout 대조 실행](results/checkout-baseline.log)과 [동결 Place 대상 실행](results/original.log)을 따로 남겼다.

동결 Place 대상 호환 시험은 기존 `ENGINE`, `ALLOCATOR`, `SCENARIOS` 문자열을 원본에서 그대로 읽어 각각의 지문을 기록한다. 새 필수 자식 `HeroSurface04`의 로딩만 지원하는 스텁을 덧붙였다. 기존 시나리오는 합성 성공 엔트리와 모의 메모리 한도를 사용하며 C 모델 경로에 진입하지 않는다. 기존 시나리오의 assert 7개 및 할당기 내부 assert 2개에서 **교체 0, 제외 0**이다. 지연 해제, 사용 중 참조 보호, 제한 이하에서도 발생하는 압박, 권한 거절 억제, 최대 재시도, 프록시 복구가 통과했다.

## 동결 제품 경로의 별도 시험

추가 6개 시나리오에서는 두 Source를 원문 그대로 실행했다. Place에 들어 있는 원래 JSON 패킷, C 기하 청크, 5개 맵, 원본 SHA, LOD, 조인트 입력을 사용했다. 일반 decode와 C decode, 캐시 키·대기시간, 축출, 프록시 선택, 정적·스킨 bake 호출, 참조 해제 결정은 제품 코드가 수행한다. C 경로의 두 LOD에서 여섯 개 bind와 실제 삼각형 수, 표면 속성도 검사했다.

| 시나리오 | 관측 결과 |
| --- | --- |
| [같은 키](results/same-key.log) | MELEE-02 할당 거절로 NATIVE_PROXY. 0.75초 대기 구간 안에서는 재할당 0회. 그 뒤 GLB_MESHPART로 복구되고 다음 조회는 캐시 적중. LastMeshError에는 여전히 editable mesh budget이 남음. |
| [다른 키](results/different-key.log) | MELEE-02의 권한 거절 후 MAT-02가 성공해도 오류가 남음. 이어 FAC-01/LOD0 bake가 실패해 진단이 덮어써짐. 두 실패 키 모두 복구한 뒤에도 마지막 BAKE_DENIED가 유지됨. |
| [C 맵과 LOD 분리](results/hero-image-and-lod.log) | 두 번째 이미지 생성 실패 시 이미 만든 맵 1개 해제. BOT-01/LOD0는 프록시이고 같은 ID의 LOD1은 즉시 스킨 메시로 생성됨. 이미지 예산 오류에는 일반 오류의 30초 대기가 적용됐고 LOD0도 이후 복구. C FAC-01 정적 bake 및 C 표면 재사용 확인. |
| [축출과 다시 만들기](results/eviction.log) | 한 번 거절된 할당이 유휴 엔트리를 축출한 뒤 성공. 표시 중 엔트리는 보존. 축출한 키 재요청에서 새로 할당. 성공한 실제 decode는 임시 EditableMesh를 파괴하고 MeshPart만 캐시함. |
| [입력 무효화](results/input-invalidation.log) | 미등록 ID는 nil. C 원본 SHA 불일치는 프록시. 시험 메모리에서 SHA를 복원해도 동일 키는 30초 후에 재검사함. 성공 엔트리가 있는 동안 SHA를 다시 바꾸어도 캐시 적중은 이전 값을 사용했고, 축출 후 재검사에서 불일치를 포착함. |
| [MeshPart 생성 실패](results/part-failure.log) | 스킨 bake 후 파트 생성이 실패하면 임시 메시를 한 번 파괴하고 프록시를 반환. 대기 후 성공하며 마지막 실패 문자열은 유지됨. |

각 시나리오가 끝날 때 생성·파괴한 모의 메시, 원형 파트, 이미지 수가 일치했다. 로그의 `OBS` 열은 시험명, 단계, 요청 키, 반환 경로, LastMeshError, 메시 생성 시도, 이미지 생성, 메시 해제, 파트 생성, 파트 해제 순서다. 요청 키는 시험 관측기가 기록한다.

**모의 범위.** Roblox 서비스·Instance·시계·이벤트 큐·벡터·CFrame 및 실제 엔진 기하/이미지 생성·bake·클론 API는 결정적 대역을 사용한다. JSONDecode는 동일한 원본 문자열에 대한 사전 파싱 결과를 반환하며 Base64는 실제로 해제한다. Catalog의 프록시는 모델 대역이다. GPU 메모리, 화면, 정점·조인트의 실제 렌더링 품질, 다중 호출의 동시 스케줄링은 이 결과의 측정 대상 밖이다. 0.75초와 30초는 시험 시계에서 관측한 제품 정책이다.

## 시험이 회귀를 검출하는지 확인

별도 임시 사본에서 유휴 축출 제거, 음성 캐시 대기 제거, LOD 키 합치기, 성공 시 전역 오류 지우기를 각각 주입했다. 4개 모두 컴파일에 성공하고 목표 시나리오의 assertion에서 실패했다. 마지막 항목은 현재 동결 제품의 진단 잔존을 관측하는 시험의 민감도를 확인한다. 원본의 PASS 집계와 이 대조군의 의도된 실패는 [결과 JSON](results/results.json)에 구분했다.
