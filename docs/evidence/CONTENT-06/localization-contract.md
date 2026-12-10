# CONTENT-06 다국어 공개 계약

D의 UI-REF-03 요청에 대한 제품 호스트 계약이다. 같은 Run·nonce의 증가하는 GameplayView.viewRevision만 수신한다. 세션 교체 시 직전 표시 캐시를 비운다.

| 대상 | 클라이언트가 읽을 값 |
|---|---|
| 가방·장착·전리품·수리 후보·로봇 화물 | Item.contentId로 번역과 아이콘을 조회한다. Item.id는 개별 아이템 명령 및 퀵슬롯 참조에 사용한다. name은 구 버전 표시용이다. |
| 시설·로봇·건설 | facility/station/storage/robot.definitionId 및 builds[].contentId로 정의를 찾는다. robot.customName은 사용자 문자열이다. loot.kind와 siteId로 획득처를 구분한다. |
| 제작·업적 | recipeBook[].id와 outputId, ingredients[].contentId, journal.milestones의 ACH 키를 사용한다. 요구량·보유량·남은 시간은 숫자로 포맷한다. |
| 오류·작업 | CommandResult.code, jobProgress.status, robot.mode/status는 언어 독립 코드다. jobProgress.cancelReturn은 중단 가능한 현재 작업의 반환 미리보기다. 각 행의 contentId, quantity, destination은 실제 취소 계획의 재료와 가방을 가리킨다. 수리 원물에는 itemId도 있다. 확정은 같은 jobId의 취소 성공 응답을 따른다. |
| 부활권 | GameplayView.rightsStatus.state는 PENDING, CONFIRMED, UNAVAILABLE다. revision은 확인된 저장 revision이다. DEAD_PENDING에서 FULL.death.revision과 일치하는 CONFIRMED일 때만 FULL.death.rights가 현재 목록이다. 그때 빈 목록은 보유 0이다. 준비 중이거나 FULL이 빠졌으면 기존 소유자 재요청을 사용한다. WorldView.Phase가 LOAD_FAILED, PAUSED_STORAGE 또는 SESSION_LOST이면 캐시를 무효화한다. 영수증·저장 키는 공개하지 않는다. |
| 전력 | power.windowStartMs/windowEndMs는 실제 정산 활성 시간이다. meters는 시선이 열린 시설 중 계측 가능한 행이다. facilityId는 개체, definitionId는 유형, gridId는 해당 구간 정산에 사용한 배터리다. nil은 귀속 미확인이다. generatedE/consumedE는 해당 구간 E, storedE/capacityE는 배터리 E, chargerSupply는 POWERED/NO_POWER/IDLE다. 동일 구간·gridId에서만 합산하고 E/분은 E×60000/구간ms로 환산한다. 보이지 않는 시설이 있으면 부분 합계다. |
| 로봇 | storageWaitReason은 WAIT_STORAGE일 때 현재 대상·필터·수용량 기준 UNCONFIGURED/UNAVAILABLE/FILTERED/FULL/WAITING이다. chargeStage는 REQUESTED/APPROACH/QUEUED/DOCKED, chargeStationId는 선택된 충전소다. 실제 공급량은 같은 구간 충전소의 consumedE로 확인한다. |

## 언어 선택

표시 목표는 ko, en, ja, zh-Hans, zh-Hant, es, pt-BR, id, th, vi, fr, de이다. auto는 기기 언어를 다시 따르는 클라이언트 설정이다. D가 언어 선택, 폴백, 번역 표와 UI를 담당한다. 이 후보에서 수동 선택은 현재 클라이언트 세션에만 적용할 수 있다. 재접속 때는 기기 설정을 다시 읽는다. Settings.Update 언어 키, 계정 저장, FULL 복원 계약은 열려 있지 않다. 계정 간 동기화가 필요하면 저장 범위를 별도로 승인한다. 현 정본 supportedLocales는 en/ko이며 새 목록 발행은 정본 개정 및 번역 검수 후 진행한다. 언어 선택은 명령 인자, 서버 판정, 상품 매핑 또는 저장 스키마에 들어가지 않는다.

## 검증 증빙

제품 프로젝트를 Rojo로 빌드하고 전체 28개 검사 진입점을 실행했다. Luau 컴파일·타입 검사, 모듈 그래프 61개(미해결·순환 0), tools/generate_data.py --check가 통과했다. save_spec은 조회 전·읽기 실패·정상 획득의 상태와 revision을 확인했다. slice_spec은 실제 사이트에서 나온 개별 ID와 정본 ID, 작업의 MAT-01 2개 취소 반환, 동일 200ms 구간 태양광·배터리·조명 계측을 확인했다. robot_spec은 가득 찬 보관함과 필터 불일치를 구분했다.

미게시 Studio, Fake DataStore, 정식 맵에 기존 시험 시나리오를 추가한 Place에서 실제 GameplayView RemoteEvent를 클라이언트로 수신했다. viewRevision 118, rightsStatus CONFIRMED, 저장 revision 3, 첫 물품 TOOL-07, power.meters 4행이었다. 서버 시험 결과는 C06Fixture, C06RestoreResult, C06Economy, C06BossResult, C06DefenseResult 모두 PASS였다. 로봇 6종 수리와 복원, 실제 생산물 1개 납품, 두 보스와 방어시설 판정을 확인했다. 해당 시험의 준비 물자와 상태 설정은 정상 무료 플레이 증빙에서 제외한다. Play 중지 후 전용 창에 정상 종료를 요청했다.

정상 플레이·PC/모바일 조작·동계정 실제 재접속 범위는 [FIX 검증 기록](fix.md)을 따른다. 전체 T3와 12개 언어 번역 품질은 미통과·미검수 상태다.
