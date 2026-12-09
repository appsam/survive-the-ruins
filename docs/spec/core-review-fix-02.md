# CORE-05 독립 리뷰 보완

기준 커밋은 `264c9e86e2c7a6b3bc22a6dc01acd4aec716cf26`이다. [공통 개발 계약 104절 §7](https://app.notion.com/p/4300842d874f81669536cfbcb887a1d9)의 CT-07/08/09/11을 적용했다.

| 지적 | 기준 커밋 재현 | 보완 후 검증 |
| --- | --- | --- |
| R05 | 저장 요청이 대기 중인 동안 월드가 60초 장애 경계와 새 서버의 lease 인수 이후에도 진행했다. | DataStore와 분리된 `WorldSession.pollAuthority`가 양보 없이 종료한다. 명령·커밋·시뮬레이션·경로 결과도 각 경계에서 현재 권위를 확인한다. 장애 60초와 lease 만료 경계, 새 epoch, 늦은 성공 응답 및 권위 상실의 지속을 확인했다. |
| R06 | 잘못된 사망 스냅샷이 월드를 ACTIVE로 되돌렸고 직접 DEAD_PENDING 전환이 가능했다. | `WorldSession.beginDeath`는 월드를 먼저 정지하고 서버에서 생성한 DeathId와 같은 캡처의 활성 시간·날짜·위치를 확정한다. 정상 사망 확정 전 부활·초기화를 차단하고, 스냅샷 검증이 실패하면 세션 권위를 종료한다. HP 0 직접 커밋, 날짜 경계 양쪽, autosave 경쟁, 응답 유실과 재접속을 검증했다. |
| R07 | 같은 OperationId와 새 RunId에 다른 초기 스냅샷을 전달해도 기존 성공을 반환했다. | 서버가 신규 RunId와 초기 상태를 생성한다. 저널에 초기 Run의 정규화된 SHA-256과 RunId를 남겨 동일 요청만 재응답한다. 바뀐 요청 거부와 account/payment/WorldId 및 영속 이력 보존을 확인했다. |

서버 초기 연결에서 `WorldSession.pollAuthority`는 저장을 실행하는 작업과 독립된 서버 주기에 호출한다. `WorldService`의 권위 검사도 같은 로컬 lease 정보를 읽는다. Studio 로컬 미리보기에서 Humanoid가 사망하면 미리보기 월드를 종료한다. 실제 Roblox DEV/PROD DataStore, Marketplace 및 Studio Play 실행은 미검증이다.

기존 저장 레코드의 초기화 이력에 지문이 없으면 이력과 현재 Run을 그대로 불러온다. 그 작업을 재요청하면 동일성을 증명할 수 없어 `CONFLICT`를 반환한다. 이후 초기화 이력에는 전체 월드 대신 64자 지문을 저장한다.

## 재현과 회귀 명령

아래 명령은 저장소 루트를 기준으로 실행한다. 기준 커밋의 Rojo 빌드는 임시 폴더에서 만들고 같은 저장소의 재현 스크립트로 검사했다.

```sh
baseline=$(mktemp -d)
git archive 264c9e86e2c7a6b3bc22a6dc01acd4aec716cf26 | tar -xf - -C "$baseline"
(cd "$baseline" && rojo build default.project.json --output "$baseline/baseline.rbxlx")
python3 tests/unit/review_fix02/check_review.py --baseline "$baseline/baseline.rbxlx"
python3 tools/generate_data.py --check
luau-analyze src/server/config/RuntimeData.luau src/shared/definitions/ContentDisplay.luau tests/unit/core01/check_modules.luau
luau tests/unit/core01/check_modules.luau
mkdir -p build
rojo build default.project.json --output build/review-02.rbxlx
python3 tests/unit/core01/check_data.py build/review-02.rbxlx
python3 tests/unit/review_fix02/check_review.py build/review-02.rbxlx
```

기준 재현 3건, 보완 계약 3건, CORE-01~05와 R01~04 회귀가 모두 통과했다. Rojo 빌드의 28개 모듈에서 타입 오류, 해석 실패 및 순환 의존성은 0건이었다.
