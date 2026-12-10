# STR-UI-IMPLEMENT-01 · Industrial Survival 제품 클라이언트

기준은 A의 승인 SHA `2db33fcad0f78c6228b8095d73c4f7967a2ff96a`다. 실행 경로는 표준 default.project.json으로 빌드한 미게시 Studio Place의 StarterPlayerScripts/Client다. UI는 기존 WorldView, SESSION/FULL, GameplayView와 Command/CommandResult에 연결된다. 이전 PROTO-08 격리 Place 전용 포트는 해당 fixture가 있을 때만 사용한다.

|제품 화면|실제 연결|
|---|---|
|시작·동기화·HUD|권위가 준비될 때까지 대기 표시. HP, 포만감, 9분/3분 주기의 시계, 장탄·예비탄·내구도·방어구, 다섯 슬롯을 공개 상태에서 갱신한다. 공격·문맥 행동·장전은 기존 입력 경로를 사용한다.|
|가방·파밍|contentId로 아이콘과 현지화 이름을 조회한다. 장착·할당·줍기는 인스턴스 ID로 요청한다. 선택 수량과 전체 수령을 구분한다.|
|제작·수리·건설|작업 명세서에 재료·시간·대상을 표시한다. 같은 stationId/jobId의 취소 반환 미리보기, Claim 응답의 acceptedQuantity·remainingQuantity를 사용한다. 회전·배치 예상은 로컬, 확정은 서버 응답을 따른다.|
|로봇·전력|별도 보관함 선택과 기종별 작업 설정. 공개된 storageWaitReason·chargeStage, 같은 구간·망의 시설별 E 계측을 표시한다. 누락된 연결은 미확인 상태로 남긴다.|
|지도·기록·스킨·사망|선택한 실제 맵의 스폰·플레이어·장벽·전장을 표시한다. 기록·이정표·권리를 조회하며, 현재 사망의 Run/nonce 및 저장 revision과 일치하는 확인 결과만 부활권으로 사용한다. 무료 초기화에는 취소 가능한 확인창이 있다.|
|설정·언어|자동 또는 12개 언어를 선택한다. 수동 선택은 현재 접속 한정이다. 언어 전환은 같은 화면의 문구를 갱신하고 사용자 지정 이름을 보존한다.|

REF-03 준비본의 724개 번역 키를 재사용했고 실제 제작 수령 내역을 위한 ui.crafting.claimResult 한 개를 추가했다. 언어별 제품 모듈은 src/client/interface/localization/packs 아래에 있다. 영어 기본값과 현재 선택된 언어를 필요할 때 읽는다. 원어민 감수 전 AI 초안이다.

공통 계약, 서버 권위·정본·상품 설정을 변경하지 않았다. 서버가 공개하지 않은 전체 보관함의 합산 재료, 벤치 수리의 정확한 비용 등은 추정하지 않는다. 실제 계정 저장, 기기별 스토어 언어 게시, 실기기 성능 및 출시 승인은 별도다.

[Studio 조작·권위 응답·성능 증빙](studio/README.md) · [회귀 및 도구별 검사 범위](regression.md) · [정본 개정 PATCH_REQUEST](PATCH_REQUEST.md)
