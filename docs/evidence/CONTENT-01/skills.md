# CONTENT-01 Skill 적용과 공유 설정 제안

외부 저장소 커밋 `38c4a0267b7fc7e454a53186992ba30d209f04ac`을 임시 체크아웃해 아래 여덟 SKILL.md 원문을 직접 읽었다. 이번 세션의 설치 목록에는 해당 이름이 없었다. 설치 및 전역 등록은 수행하지 않았다. Studio에 노출된 공식 가이드 목록에서 `rbx-unit-test`를 실제 로드해 기존 계약 시험의 형식, 모의 의존성, 실제 서버 Play 실행을 사용했다.

| 외부 지침 | 반영한 작업 |
|---|---|
| [roblox-luau](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/other-engines/roblox-luau/SKILL.md) | 기존 strict 서버 서비스·ChangeSet을 유지하고 제품 모듈을 분석했다. |
| [roblox-networking](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/other-engines/roblox-networking/SKILL.md) | Action.Begin은 의도만 받는다. 서버 facing, ray와 명령 seq로 적중 및 중복 비용을 검사했다. |
| [roblox-physics](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/other-engines/roblox-physics/SKILL.md) | 닫힌 벽과 개방된 출입구를 실제 Part로 만들고 필터링된 레이캐스트와 엔진 경로를 비교했다. |
| [roblox-characters](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/other-engines/roblox-characters/SKILL.md) | 캐릭터 교체와 화면 표현에서 피해를 발생시키지 않는다. 치명타를 기존 beginDeath로 전달하고 사망 후 수명 경계를 검증했다. |
| [roblox-studio-workflow](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/other-engines/roblox-studio-workflow/SKILL.md) | 제품 Rojo 빌드와 미게시 시험 Place를 구분하고 실제 Play, 영상, 정상 종료를 기록했다. |
| [game-feel](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/disciplines/game-feel/SKILL.md) | 보스 공격 시작 때 목표 지점을 고정해 예고 뒤 회피할 수 있게 했다. 실제 판정과 시각화를 위한 공개 데이터를 분리했다. |
| [prototype-fast](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/workflows/prototype-fast/SKILL.md) | 간단한 전장·출입구에서 가려진 공격, 유효 공격, 독립 처치를 먼저 판정했다. 실패한 운전자 동작은 영상에 남겼다. |
| [performance-optimization](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/disciplines/performance-optimization/SKILL.md) | 기존 AI 거리별 갱신·경로 큐를 재사용하고 실제 경로 수·출입구 통과 수·피해 발생 구간을 측정했다. FPS 및 실제 기기의 성능 판정은 후속 실측 대상이다. |

## 프로젝트 운영안

공통 AGENTS.md에는 추후 승인 시 한 문단만 추가한다. “Roblox 작업은 프로젝트 정본과 소유 계약을 먼저 적용한다. 외부 Skill은 저장소·불변 SHA·읽은 파일·적용 사례를 해당 태스크 증빙에 남기고, Studio 내장 Skill은 실제 로드한 이름을 기록한다. 공통 Skill 버전 또는 설치 구성 변경은 통합 담당자가 한 번 제안해 승인을 받는다.” 이 브랜치에서는 승인 요청의 근거만 기록했다.
