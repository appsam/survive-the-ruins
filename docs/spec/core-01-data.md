# CORE-01 정본 데이터와 생성물

## 원본과 버전

STR-CONTRACT v1.0의 104A~C JSON 블록 11개를 `docs/spec/data/`에 저장했다. JSON 코드 펜스 내부 UTF-8 바이트와 마지막 줄바꿈을 보존했다. [파일별 원문 링크·Notion 리비전·데이터 버전·SHA-256](data-sources.json)

- [104A 콘텐츠·레시피·수리](https://app.notion.com/p/4300842d874f816f9bbad4205272ef12)
- [104B 파밍·맵·정적 검사](https://app.notion.com/p/4300842d874f815bb92ed6c7070b4e5b)
- [104C 월드 규칙·상품·업적](https://app.notion.com/p/4300842d874f81bd8594ef305fc4aadd)

승인된 개정이 생기면 해당 JSON 블록을 포매팅 없이 교체한 뒤 매니페스트의 출처 리비전, 데이터 버전, 바이트 길이와 SHA-256을 갱신한다. 예를 들어 `shasum -a 256 docs/spec/data/content.json`으로 원문 해시를 확인할 수 있다. `validation.json`은 공식 정적 검사 증빙이며, 생성기는 개수와 구역별 개수를 직접 다시 계산해 대조한다.

## Rojo 매핑과 공개 범위

| 경계 | 소스 및 생성물 | Studio |
| --- | --- | --- |
| 서버 | `src/server/config/RuntimeData.luau` | `ServerScriptService.Server.config` |
| 공통 공개 | `src/shared/definitions/ContentDisplay.luau` | `ReplicatedStorage.Shared.definitions` |
| 클라이언트 | `src/client/` | `StarterPlayer.StarterPlayerScripts.Client` |
| 서버 에셋 | `src/server_assets/` | `ServerStorage.ServerAssets` |

서버 모듈은 검증 증빙을 제외한 원본 10개를 포함한다. JSON `null`은 서버 모듈의 `RuntimeData.null`과 같은 센티널로 표현한다. 예를 들어 `rules.limits.maxOwnedRobots == RuntimeData.null`은 출시 상한 미결이고, `products.reviveRights.expiryMs`의 같은 표식은 원본의 무기한 정책이다. 배열에서도 원래 위치를 유지한다.

공개 모듈은 일반 파밍 카탈로그 106종의 `id`, `nameKo`, `category`, `form`만 제공한다. 맵·드롭 확률·전투 수치·레시피·상품·해금 조건은 서버 모듈에 둔다.

후보 좌표, 미결 야간 가중치, 위치와 출시 상한은 원문 값을 유지했다. 상품 23개는 판매 비활성이고 DEV·PROD 상품 ID가 모두 `null`이다. 서버 모듈의 `productionReady`는 `false`이며, 운영 확인 명령은 현 기준선에서 실패한다. 외부 환경이나 상품을 생성하지 않고 임시 밸런스 값을 넣지 않았다.

## 재생성과 로컬 검증

Python 3.12 이상, Luau CLI, Rojo 7이 필요하다. 외부 Python 패키지는 사용하지 않는다. 명령은 저장소 루트에서 실행한다.

```sh
python3 tools/generate_data.py
python3 tools/generate_data.py --check
luau-analyze src/server/config/RuntimeData.luau src/shared/definitions/ContentDisplay.luau tests/unit/core01/check_modules.luau
luau tests/unit/core01/check_modules.luau
mkdir -p build
rojo build default.project.json --output build/core-01.rbxlx
python3 tests/unit/core01/check_data.py build/core-01.rbxlx
```

`--check`는 동일한 원문으로 생성물을 재계산해 파일 바이트를 비교한다. Python 검사는 중복 ID·잘못된 참조·레시피 순환·상품 ID 삽입·원문 해시 불일치를 거부하는지와 실제 Rojo 빌드의 서버/공개 경계를 확인한다. Luau 검사는 공개 필드 제한과 서버의 `null` 표현을 실행한다.

운영 준비 확인은 별도다. `python3 tools/generate_data.py --check-production`은 성공 코드 대신 차단 사유와 실패 코드를 반환해야 한다.
