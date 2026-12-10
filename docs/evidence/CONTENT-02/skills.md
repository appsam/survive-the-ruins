# 외부 Skill 적용 기록

공유 도구에 설치하지 않고 `gamedev-skills/awesome-gamedev-agent-skills`의 Apache-2.0 소스를 임시 체크아웃해 여섯 SKILL.md를 확인했다. 아래 링크는 모두 읽은 리비전 `38c4a0267b7fc7e454a53186992ba30d209f04ac`을 가리킨다. Roblox Studio 내장 `rbx-unit-test`와 `get_best_practices`의 서버 권위 지침도 확인했다. 정본과 소유권 계약을 우선했다.

| Skill 원문 | 이번 적용 |
| --- | --- |
| [roblox-luau](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/other-engines/roblox-luau/SKILL.md) | 서버 ModuleScript의 strict 타입, 기존 읽기 포트와 ChangeSet을 사용했다. Rojo가 매핑한 실제 모듈을 분석했다. |
| [roblox-networking](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/other-engines/roblox-networking/SKILL.md) | 클라이언트는 대상과 명령만 제출한다. 서버가 재료·거리·시야·세대·수량을 확인하고 리비전 충돌을 거절하는지 검사했다. |
| [roblox-simulator-economy](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/other-engines/roblox-simulator-economy/SKILL.md) | 수급원과 소비처를 분리하고 첫날 가정별 목재·고철 수급량과 제작대 도달률을 측정했다. 실제 빈 가방에서 비용 전액을 지불하는 경로를 대조했다. |
| [roblox-studio-workflow](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/other-engines/roblox-studio-workflow/SKILL.md) | Rojo 원본에서 미게시 로컬 Place를 빌드하고 Studio Play에서 HUD 조작과 실제 서버 명령을 검증했다. |
| [prototype-fast](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/workflows/prototype-fast/SKILL.md) | 일반 수색 → 정착 → 가공 → 발전 → 첫 로봇 경로를 실행 가능한 검증 시나리오로 만들었다. |
| [performance-optimization](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/blob/38c4a0267b7fc7e454a53186992ba30d209f04ac/skills/disciplines/performance-optimization/SKILL.md) | 방어 후보는 사망·거리 조건을 먼저 검사하고 가시선 통과 대상만 정렬한다. 전력은 기존 200ms 슬라이스를 사용한다. 대규모 방어시설의 프레임 시간은 이번 경제 기능 검사의 측정 대상 밖이다. |
