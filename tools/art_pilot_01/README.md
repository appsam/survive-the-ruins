# ART-PILOT-01

이 디렉터리는 ART04 제품에 자동 로드되지 않는다. 2a1dd65는 승인된 ART-READY 오프라인 기반이고 해당 커밋의 tools/art_ready_01/lock.json에 기존 제품 지문과 B/C/D 입력이 있다.

## 등록 준비

ledger/registration.csv에서 원본 파일과 제출 파일의 SHA-256, 소유 권리와 검토 항목을 확인한다. geometry-only GLB 4개와 SHA 중복 제거 PNG 13개를 준비했다. 네이티브 MeshPart 참조 18개(R15 15개 포함), Image 참조 13개가 예상된다. 파생 모델 패키지·애니메이션 ID는 범위 밖이다. 제출 전 미리보기에서 이 단위가 달라지면 중단한다. 31개 행은 모두 비활성이다.

```sh
python3 tools/art_pilot_01/pilot_inputs.py --ready /path/to/ART-READY-01 --out pilot-files
python3 tools/art_pilot_01/check_inputs.py pilot-files
python3 tools/art_pilot_01/build_lod.py --kit /path/to/ART-READY-01/kit --out candidate.client.luau
cd tools/art_pilot_01/candidate
luau check_images.luau
luau check_dependencies.luau
```

pilot_inputs.py는 대용량 원본 보존 폴더의 production-originals/가 필요하다. 검수 ZIP에는 실제 선별 파일과 지문을 담는다. 로봇 GLB에는 스킨·가중치를 유지하고, 별도 애니메이션 등록이나 자동 중복 이미지 업로드를 막기 위해 원본 클립과 내장 텍스처를 제출 사본에서 제외한다. 환경 한 조각은 승인된 패킷의 정점·UV·인덱스를 GLB로 내보낸다. 환경 피벗과 축척은 원장에 있다.

## 제품 호스트 연결 후보

RegisteredVisual.new는 REGISTERED_PILOT 프로필에서만 검증된 소유자·종류·경험·권한을 확인한다. 모형과 각 재질 URI의 fetch가 성공해야 표시를 교체한다. R15는 limb별 URI를 확인하고 기존 캐릭터의 각 부위와 피벗을 따르며 종료 시 클라이언트 투명도를 복원한다. BOT-01은 6개 본을 검증하고 승인된 게임 상태의 포즈를 표현하는 포트를 제공한다. 모델은 비충돌·비쿼리·비접촉이다. 서버 AI, HP, 인벤토리, 세션과 저장 데이터에 접근하는 포트는 없다. 실제 등록 경로의 수명은 selectVisual → step/robotPose → close다. 새 Run이나 캐릭터 교체에서 close를 호출한다.

PresentationHost.nativeImages는 정본 contentId로 슬롯·상세 리소스를 찾는다. 화면 닫기, 시간 초과, 이전 선택 취소 후에는 해당 요청의 완료가 표시를 변경할 수 없다. 네트워크 요청의 엔진 내부 캐시는 앱 수준 취소 이후에도 완료될 수 있다. 의존성 시간 초과는 호출자가 정하는 정식 프로필 입력이다. 50ms는 Studio 타이머 시험에서만 썼다.

## 검증

qa/cold.py는 새 Studio 프로세스의 데스크톱 접근을 차단하는 macOS 대조 시험이다. qa/lod.py, qa/rig.py, qa/host.py는 명시적으로 배정된 기존 미게시 Play에서만 사용하는 별도 시험 도구다. 전담 슬롯이 없으면 실행을 보류한다. 기존 37개 회귀, 후보 시나리오와 실패 증거는 results/에 있다. 정상 성장과 실제 사용자의 입력은 검수 ZIP에서 별도 판정한다.

## 실측의 경계

첫 LOD 후보는 45개 동일 파트를 재사용했고 같은 55도 화면에서 185→140개를 확인했다. 최종 소스에는 표시 직전 예외에서 기존 파트와 벽 가림 이벤트까지 복원하는 처리를 추가했다. 그 경계는 실제 Studio MeshPart 95개의 격리 시험으로 확인했다. 최종 재비교 시 원본 로더부터 첫 EditableMesh 할당이 거절되어 최종 소스의 전체 재질/성능 재측정은 미완료다.

BOT-01 6본과 실제 5채널 외형, R15 15부위·합성 관절 14개·기존 4채널 외형은 엔진에서 검증됐다. 추가 5채널 R15 조합은 메시 예산으로 미완료다. 등록된 자산의 권리·로드·실기기는 미검증이다. 실제 정상 플레이는 배포 파일로 사용자가 직접 수행하며 이전 T3 실패 기록은 유지한다.
