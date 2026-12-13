# ART-PRODUCT-04 | 개인 DEV 메모리 검수본

대상은 사용자 11384580889의 비공개 Universe 10785089729, 시작 Place 134180887388155이다.
기준 커밋은 `774421781c93977e7b58469c789da45174e8190f`이다. Studio에서 게시한 파일의 로컬 SHA-256은 `faf2ccc40114ce8d08864fccf65f6d3fdd9bbace7b9de8deb47393f178c0404d`이다.
공식 버전 이력에 2026-12-13T07:31:48.806Z에 게시된 버전 5와 이전 파일럿 버전 4가 있다.
서버가 다시 직렬화한 파일의 해시는 별도로 확인하지 않았다.

## 재현

승인된 A03 작업 디렉터리를 A03, ART-PILOT-04 작업 디렉터리를 PILOT, 이 작업의 원장과 증빙 디렉터리를 A04로 지정한다.
원본 번들, 바이트 단위 승인 원장 및 89,744,623바이트 Place는 Git에서 제외했다.
Python 3과 luau, luau-compile을 쓸 수 있는 저장소 루트에서 실행한다. 출력 경로는 기존 파일을 덮어쓰지 않는다.

```sh
python3 -B tools/art_product_04/assemble04.py "$A03" "$PILOT" "$A04" "$OUT/STR-PRODUCT-04-DEV-MEMORY.rbxlx"
python3 -B tools/art_product_04/test_stage.py "$A03" "$PILOT" "$A04" "$OUT/STR-PRODUCT-04-DEV-MEMORY.rbxlx"
python3 -B tools/art_product_04/diagnose.py "$A03/review"
```

승인 입력은 A03의 review/registration/first-only.csv와 원본 압축파일, build/STR-PRODUCT-03-DEV-MEMORY.rbxlx, 시각 바인딩 원장, PILOT의 evidence/dev-scope.json이다.
위 명령은 등록, 게시, 클라우드 저장을 호출하지 않는다. Python 최적화 플래그를 사용하면 검증이 중단된다.

## 동작과 검증 경계

* 21개 등록 작업에서 신규 Model 14개, Mesh 14개, Image 7개를 받았다. 기존 35개와 합쳐 70개이다. 18개 컨테이너를 제외한 52개를 렌더링에 쓴다. 작업별 expectedPrice는 0이다.
* 미등록 리소스에는 기존 대체 경로를 유지한다. FAC-06, FAC-14, TOOL-07은 단색이다. FAC-01, TOOL-02, ENEMY-WALKER는 검증된 FAC-17의 5채널을 공유한다. 추가 입면 두 곳은 등록 이미지 네 장을 공유하며 할당 실패 시 승인 색상 맵을 사용한다. 직접 URI를 모든 재질 채널에 할당하는 경로는 제외했다.
* Import는 승인된 MeshPart와 본만 검증하여 복제한다. 서버는 대상 소유자·Place·Universe와 기존 시뮬레이션을 유지한다. 일반 서버에서 저장은 메모리 한정이고 결제 경로는 없다. 재입장 시 이전 진행을 보장하지 않는다.
* 개발자 소유의 별도 로컬 Solo에서 verify_visuals.luau가 복제본을 분리 검사한다. 6종의 LOD0→1→0, 기존 2종 LOD0 유지, 이미지 렌더 대상 네 쌍과 마운트된 입면을 검사했다. 게임에 이 검사 파일을 주입해 게시하지 않았다.
* 근거리·원거리 전환 검사와 52개 ID 로드는 Studio에서 확인한 범위다. 실제 플레이 중 정상 획득한 증거와 Player 측정은 별도 기록을 따른다. 게시 직후 같은 로컬 편집창에서 CreatorId가 0으로 남으면 게임은 시작하지 않는다. 소유자 가드를 완화하지 않는다.
* 복구가 필요하면 소유자가 Creator Dashboard 버전 기록에서 시작 Place의 v4를 선택해 복구하고 새 버전을 확인한다. 백업 RBXM은 5개 주요 루트만 담고 있다. 복구 시 게시된 버전 기록을 우선한다.
