# Survive the Ruins

## 기준 문서

- [기획 기준서](https://app.notion.com/p/4300842d874f81a49605fc84c7e7380f)
- [아키텍처](https://app.notion.com/p/4300842d874f81058254c84df5352432)
- [공통 개발 계약](https://app.notion.com/p/4300842d874f81669536cfbcb887a1d9)
- [개발 태스크](https://app.notion.com/p/4300842d874f81d4a788dbe8714d27e0)

## 작업 원칙

- 기능 브랜치는 `develop`에서 `feature/<작업명>`으로 만든다. 통합 순서는 `feature → develop → main`이다.
- 승인된 태스크의 범위와 선행 조건을 따른다.
- CORE-05부터 각 작업의 로컬 검증을 완료하면 해당 `feature/<작업명>` 브랜치를 원격 저장소에 Push할 수 있다. 제출 후 ChatGPT 총괄의 독립 리뷰 결과를 받은 뒤 리뷰에 따른 수정 및 통합을 진행한다.
- 그 밖의 원격 Push, PR 생성, 병합, Roblox 공개, 유료 지출은 별도 승인을 받는다.
- 서버 판정과 서버 전용 데이터는 `src/server/`에 둔다. `src/shared/`는 클라이언트에 복제되므로 공개 가능한 데이터만 둔다. Luau 모듈에는 `--!strict`를 적용한다.
- `docs/spec/data/`의 JSON 원문이 데이터 정본이다. 생성된 Luau를 직접 편집하지 않는다. 미결 설정, 상품 ID, 출시 상한은 승인 근거 없이 채우지 않는다.

## 데이터 작업 완료 조건

- [데이터 재생성 및 검증](docs/spec/core-01-data.md)에 따라 정적 검사, 생성물 일치 검사, Rojo 빌드를 수행한다.
- 검증한 명령과 실제 결과, 남은 출시 조건을 기록한다.
