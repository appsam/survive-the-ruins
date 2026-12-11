# ART-READY-01

동결 입력은 evidence/archive.json과 lock.json에 고정했다. 원장 경로는 ART-READY-01 보존 디렉터리 기준이다. 등록 ID는 비활성이다. 승인 ZIP의 kit/normal/models 및 kit/hero/models를 유지한 상태에서 저장소 루트에서 실행한다.

```sh
python3 tools/art_ready_01/from_checkout.py --repo . --models /path/to/extracted/kit --out fresh-kit
python3 fresh-kit/build.py --out rebuilt --rojo /path/to/rojo
python3 tools/art_ready_01/verification/suite.py --repo . --place rebuilt/S01-ART04-LOCAL.rbxlx --out results --rojo /path/to/rojo
```

Git은 제품 코드·조립 레시피·검사기·후보와 원장을 보존한다. 외부 패킷은 원본 ZIP과 개별 SHA로 확인한다. 일반과 HERO는 별도 출력이다. 승인된 37개 회귀, 임시 경로 차단 재현, 타입 검사와 제한 환경의 콜드 부팅 기록은 evidence/에 있다. 원래 전체 검수 증빙은 동결 ZIP의 SHA256SUMS.txt로 추적한다.
