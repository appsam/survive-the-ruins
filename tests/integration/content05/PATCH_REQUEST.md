# CONTENT-05 공통 연동 요청

대상은 A 통합 담당이다. 기준은 `68560beacedc66b4ffc7532a41d6fe2556bc4819`이며 요청 필드는 공개 가능한 표시용 투영이다. 기존 SESSION/FULL의 runId·sessionNonce·단조 증가 viewRevision 검사를 유지한다.

| 영역 | 기준 HEAD에서 연결된 경로 | 통합 요청 및 수락 조건 |
| --- | --- | --- |
| 맵 | Main이 개발용 DEV-PROTO-07을 선택한다. D05 카메라와 지도는 Workspace.ActiveMapName을 우선한다. | 승인된 RuinsDistrict를 선택할 때 하나의 서버 모델을 배치하고 ActiveMapName과 권위 지형·광원·경로·A/B 장벽을 같은 맵에 연결한다. 시험 전용 복제는 배포에서 제외한다. |
| 전력·조명 | WorldView.Entities의 FAC-21 PointLight.Enabled가 스위치와 실제 공급 상태를 함께 나타낸다. HP, Range 24, 소비 2E/분은 기존 기준을 사용한다. | A의 최종 발전/배터리/소비 투영에도 이 논리를 보존한다. D04 오일 발전기의 TransferFuel 검사에서는 NOT_READY, 정산 후 INVALID_TARGET을 관측했다. VerticalWorld의 accessInventory.check가 플레이어 bag ownerRef도 시설 ID로 확인하는 경로를 검토한다. 태양광→배터리→조명 경로는 Studio에서 확인했다. |
| COLLECT | 미연결 시 시설 종류·출력·보관함을 미리 볼 수 있다. 옵션 변경 시 기존 선택을 정리한다. | 현재 작업 로봇에 대해 collectOptions={enabled,producers={{definitionId,outputs={contentId,…}}},storages={{id,name}}}를 제공한다. C03의 Robot.Configure에 mode=COLLECT, targetId=생산 시설 종류, resourceId=출력 품목, storageId=보관함을 전달한다. BOT-01/02/05, 허용 품목, 보관함 권한을 서버가 다시 검사해야 한다. |
| 기록·상점·스킨 | 30개 업적 목표와 한·영 목록, 플레이어·로봇 외형 미리보기. 실제 권리·가격·기록은 미투영 시 대기 상태다. | journal={records={metric:number},milestones={id:boolean}}, offers={productKey={price?,owned?}}, wardrobe={owned={theme:boolean},equipped={PLAYER 또는 robotId:theme},canSelect:boolean}를 세션 범위로 제공한다. Skin.Select와 창고·보유 확인은 서버가 처리한다. 공식 가격, 영구 상품/음원 ID는 별도 승인 대상이다. |
| 제작·수리·무기 | 기존 public view의 가방·퀵슬롯·시설·작업·탄창·내구도 및 승인된 명령을 사용한다. | recipeBook={id,outputId,stationTypeId?,durationSeconds?,ingredients={{contentId,required,bag,storage?}},canStart?,reason?} 행 목록, jobProgress={stationId,jobId,remainingSeconds,status}, weaponDetail={reserve,reloading}, durabilityCaps={itemId=maxDurability}를 지원할 때만 상세 수치를 보여 준다. |
| 전투·외형·VFX | 이동 좌표, Activity, HP, 승인된 클라이언트 액션을 읽는다. 제거 이유가 모호하면 파괴 효과를 확정하지 않는다. | 적 개별 공격 타이밍은 ActionSequence + VisualAction을, 드롭에는 공개 가능한 ContentId/DefinitionId를 제공한다. 적 처치·시설 파괴·공간 관심영역 이탈을 구분할 확정 이벤트나 최종 HP를 제공한다. |
| 배포 | LOCAL Studio 전용 Main과 UI 기동 게이트를 보존한다. 로컬 메시 생성에 실패하면 Part 대체 모델을 쓴다. | 실제 환경 활성화, 메시/이미지 권한과 성능 실기기 승인, 계정 권리/결제 연결은 별도 검수한다. 독자 합성 음원을 배포하려면 사용자 승인 후 단일 뱅크 ID 및 사용 권한을 설정한다. |

Core Main, VerticalWorld, GameplayView, Protocol, 데이터 정본, 상품 권리 및 공유 브랜치는 이 패치에서 수정하지 않았다.
