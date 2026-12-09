# R08·R09 최종 연결부 검증

기준 커밋은 `66544c27edeb38449bd8a9f063e8d38dcf752a1c`다. [공통 계약](contracts.md)에 상태 동기화, 시각·phase 공개, 커밋 이벤트 전달 경계를 갱신했다.

| 지적 | 수정 전 재현 | 보완 후 실제 결과 |
| --- | --- | --- |
| R08 | 첫 스냅샷을 놓치면 Run·nonce 없이 재요청할 경로가 없었다. 뒤늦은 이전 FULL이 새 세션을 덮어썼다. | 소유 Player의 빈 StateSync 재요청으로 초기 상태를 복구했다. 연결별 세대가 새 Run·nonce만 명시적으로 설치하고 이전 세대·nonce·리비전의 메시지를 폐기했다. 신규 클라이언트 재접속과 스냅샷 공개 직전 lease 만료를 별도 모의 검증했다. 같은 리비전에서 WorldView 활성 시간이 진행되는 동안 ClientState는 스냅샷을 유지했다. |
| R09 | 이벤트를 포함한 변경 계획이 커밋됐으나 ServerSession이 영수증을 전달하지 않았다. | 신규 영수증을 한 번 전달했다. 동일 seq 재전송, 충돌, 실패 및 이전 세션 요청에는 영수증이 없었다. 소비자의 오류 또는 양보를 주입했을 때 원래 커밋과 성공 응답을 유지했고, 재전송에서 소비를 반복하지 않았다. |

macOS Roblox Studio `0.749.0.7491426`의 로컬 Play에서 Fake DataStore와 검증 포트를 사용했다. 임시 Place에만 활성화한 검증 코드로 첫 SESSION을 버리고, 두 번째 실제 인벤토리 명령의 소비자에서 오류를 발생시켰다. 재전송이 같은 성공 리비전을 반환한 뒤 실제 Humanoid의 사망을 트리거했다. 새 SESSION 뒤에 이전 SESSION과 FULL을 지연 전송했고, 실제 LocalScript가 사망 상태를 유지하는 것을 확인했다. 이 검증의 재접속은 서버·클라이언트 연결부를 새로 만드는 모의 테스트다. 실제 DEV 실측은 **BLOCKED** 상태이며 운영 저장소와 Marketplace는 호출하지 않았다. [Studio 콘솔 증빙](review-fix-03-studio.txt)

## 검증 명령

저장소 루트에서 실행한다. 기준선은 별도 임시 경로에서 Rojo로 빌드한다.

```sh
mkdir -p build
baseline=$(mktemp -d)
git archive 66544c27edeb38449bd8a9f063e8d38dcf752a1c | tar -xf - -C "$baseline"
(cd "$baseline" && rojo build default.project.json --output "$baseline/baseline.rbxlx")
python3 tests/unit/review_fix03/check_review.py --baseline "$baseline/baseline.rbxlx"
python3 tools/generate_data.py --check
luau-analyze src/server/config/RuntimeData.luau src/shared/definitions/ContentDisplay.luau tests/unit/core01/check_modules.luau
luau tests/unit/core01/check_modules.luau
rojo build default.project.json --output build/review-03.rbxlx
python3 tests/unit/core01/check_data.py build/review-03.rbxlx
python3 tests/unit/review_fix03/check_review.py build/review-03.rbxlx
python3 tests/integration/core06/build_probe.py build/review-03.rbxlx build/core06-studio-probe.rbxlx
python3 tests/integration/review_fix03/build_probe.py build/core06-studio-probe.rbxlx build/review-03-studio.rbxlx
open -a RobloxStudio build/review-03-studio.rbxlx
```

Studio에서 Play한 뒤 R08의 재동기화와 R09의 재시도 로그를 확인한다. 임시 Play 서버에서 테스트 플레이어의 Humanoid HP를 0으로 만들어 지연 메시지를 주입하고 Stop한다.

수정 전 재현 2건, 보완 테스트 2건, CORE-01~06 및 R01~07 전체 회귀가 통과했다. Rojo 빌드의 모듈 33개에서 Luau 타입 오류, 미해결 require, 순환 의존성은 0건이었다. 서버·클라이언트 진입점 컴파일과 정본 생성물 일치 검사도 통과했다.
