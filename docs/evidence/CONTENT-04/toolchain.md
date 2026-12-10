# STR-TOOLCHAIN-AUDIT-01 · 2026-12-10 KST

MacBook Pro M5 Max, CPU 18코어, GPU 40코어, 통합 메모리 64GB, macOS 26.6.2. Xcode 개발자 경로는 `/Applications/Xcode.app/Contents/Developer`다. D에서만 점검했다.

| 도구 | 상태 | 확인 내용 |
| --- | --- | --- |
| Codex CLI | EXECUTED | `/opt/homebrew/bin/codex` 0.173.0. `codex mcp list --json`의 이름·활성 여부·전송 유형만 대조했다. |
| 데스크톱 | CONNECTED | 데스크톱 채팅·실행 요약 호출 성공. 실행 중인 ChatGPT 호스트는 `/Applications/ChatGPT.app` 26.1201.41126. 독립 Codex.app 설치 경로와 버전은 UNKNOWN. |
| Roblox Studio | EXECUTED | `/Applications/RobloxStudio.app` 0.749.0.7491426. 미게시 Place에서 실제 클라이언트·서버 Play, 캡처, 이동, 공간 질의, 직렬화 실행. |
| Roblox Studio Agent Plugin | UNKNOWN | 공식 플러그인 배포물의 별도 등록은 확인되지 않았다. Studio에 내장된 Assistant.rbxm과 동작하는 MCP 서버를 확인했다. |
| Roblox_Studio MCP | EXECUTED | stdio 등록. StudioMCP는 Studio 앱의 Contents/MacOS에 있다. 인스턴스 열거, Luau, Play, 화면 녹화 실행. 목록에 메시·재질·애니메이션 생성 API가 있다. 클라우드 생성은 호출하지 않았다. |
| Roblox 내장 Skills | EXECUTED | 15개 가이드 목록 조회. rbx-import-asset의 스케일·피벗·충돌 확인, rbx-scene-analysis의 실제 렌더 패스 통계, rbx-perf-profiling의 프레임 측정 적용. |
| Rojo / Luau / Python | EXECUTED | `/Users/hoc/develop/game/roblox/.tools/bin/rojo` 7.7.0, Homebrew Luau 0.748, `/opt/homebrew/bin/python3` 3.15.2. 일반 Place와 검수 Place를 빌드하고 테스트 실행. |
| Node / npx | EXECUTED | `~/.local/bin/node` v22.22.2, 같은 경로의 npx 10.9.7. 버전 조회. |
| uv / uvx | EXECUTED | `/opt/homebrew/bin/{uv,uvx}` 0.13.12. 버전 조회. |
| Blender / Blender Python | EXECUTED | 최초 NOT_INSTALLED. 사용자 승인 후 `~/Applications/Blender.app` 5.2.5 LTS, Python 3.13.13. 모델링·리그·GLB·Cycles 렌더·GUI 화면 캡처를 실행했다. 공식 ARM64 DMG 346,321,744 bytes, 설치 앱 907 MiB. SHA-256 `3703b832f5cb04c404a96bcb3da192b20e26a78d619abc46a6ac4578e76fbdf4` 검증. |
| Blender MCP | NOT_INSTALLED | Codex 등록·애드온 설치 기록 없음. 모델·재질 변경, 렌더, 내보내기는 Blender Python으로 실행했다. |
| AssetFurnace / MCP | NOT_INSTALLED | 실행 파일, 설치 트리, 등록된 MCP 없음. 모델 다운로드·실행 건수 0. |
| 외부 Gamedev Skills | NOT_INSTALLED | D worktree, 사용자 `~/.codex/skills` 및 `~/.agents/skills` 경로를 확인했다. README·라이선스·SKILL.md·관련 references를 임시 연구 폴더에서 읽었다. |

### 공식 배포물과 도입 판단

- Roblox 공식 Agent Plugin은 MIT다. Codex 설치 경로는 공식 marketplace 추가 후 플러그인을 선택하는 방식이다. 이미 연결된 Studio MCP로 이번 작업을 수행했다. 별도 플러그인이 필요한 경우에만 설치를 요청한다. GitHub 저장소 지표 35 KiB, 실제 설치 크기 미측정. [README 및 설치 절차](https://github.com/Roblox/roblox-studio-agent-plugin/tree/57d72048b1d36da3621628dc280baa86e0c6b125)
- Blender 5.2 LTS는 Apple Silicon에서 실행된다. 애플리케이션은 GPL이고 직접 제작한 아트의 권리는 제작자에게 있다. [공식 배포](https://download.blender.org/release/Blender5.2/) · [권리 설명](https://www.blender.org/about/license/)
- Blender MCP 2.5.2는 GPL-3.0-or-later, Python ≥3.10이다. wheel 270,597 bytes이며 의존성과 애드온은 별도다. 시각적으로 반복 편집할 필요가 생기면 승인 후 버전을 고정하고 로컬 전용 애드온과 MCP를 구성할 수 있다. 외부 AI 서비스는 선택 기능이다. [소스·설치 절차](https://github.com/ahujasid/mcp-for-blender/tree/7bb410676253997ff174edc08a460f7e49baeeea) · [배포](https://pypi.org/project/mcp-for-blender/2.5.2/)
- Gamedev Skills는 Apache-2.0이다. 검토한 12종의 마크다운과 참조는 디스크 약 264 KiB다. 프로젝트 설치가 필요하면 버전을 고정하고 `npx skills add`에서 필요한 항목과 Codex를 선택한다. 이번에는 create-game-assets의 원본·반입 검증, level-design의 왕복 동선, roblox-physics의 충돌 필터, camera-systems의 화면 크기, roblox-characters의 강체 파츠, performance-optimization의 측정, roblox-studio-workflow와 prototype-fast의 격리 Play를 적용했다. UI·game-feel·audio-design은 후속 연출 작업 범위다. [원문](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/tree/38c4a0267b7fc7e454a53186992ba30d209f04ac)
- AssetFurnace v0.7.0의 파이프라인 코드는 Apache-2.0이다. 설치 스크립트가 Python 환경을 만들고 백엔드를 추가한다. 이 Mac의 메모리와 GPU는 공개된 Apple Silicon 권장 사양에 해당한다. README는 Roblox export, 자동 리깅·애니메이션, GLB 및 Blender 후처리를 지원한다고 설명한다. 실제 Mac 처리 시간·메모리와 내보내기 품질은 미측정이다. 버전 고정 설치와 모델별 다운로드는 별도 승인 항목이다. [README 및 라이선스](https://github.com/Bingeljell/image-to-3dlab/tree/019edc47351e8d0a5734517f1c286213456cfc9c)
- Pixal3D의 Mac Metal 경로는 Xcode와 약 8.4GB 가중치를 사용한다. TRELLIS.2의 Mac 포트는 uv·Python 3.11·Xcode 도구와 약 15~16.5GB 가중치를 사용한다. 두 모델의 주요 코드·가중치는 MIT이고 DINOv3 인코더에는 별도 이용·배포·용도 제한이 있다. 확인한 문서에서 한국 일반 상업 게임에 대한 지역 배제는 발견되지 않았다. 입력 이미지·모델 버전·결과물의 제3자 권리는 건별 검토 대상이다. [Pixal3D](https://huggingface.co/TencentARC/Pixal3D) · [TRELLIS.2](https://huggingface.co/microsoft/TRELLIS.2-4B) · [DINOv3 약관](https://github.com/facebookresearch/dinov3/blob/main/LICENSE.md)
- Hunyuan3D 2/2.1의 Tencent 가중치 약관은 한국을 허용 지역에서 제외하므로 후보에서 제외했다. Stable Fast 3D는 gated weights와 Stability Community License의 상업 매출 조건이 적용된다. 두 경로 모두 출시 채택 대상에서 제외했다. [Hunyuan3D 약관](https://huggingface.co/tencent/Hunyuan3D-2.1/blob/main/LICENSE) · [SF3D 모델 카드](https://huggingface.co/stabilityai/stable-fast-3d)
- Kenney·Quaternius의 로우폴리 소품, Poly Pizza의 개별 모델, ambientCG·Poly Haven의 콘크리트 재질, Creator Store의 공구를 검토 대상으로 삼았다. 팔레트와 단순 충돌 형상을 직접 통일할 수 있어 외부 파일 채택은 0건이다. Poly Pizza와 Creator Store는 개별 항목의 권리 확인이 필요하다. [Kenney](https://kenney.nl/assets) · [Quaternius](https://quaternius.com/) · [Poly Pizza](https://poly.pizza/) · [ambientCG](https://docs.ambientcg.com/license/) · [Poly Haven](https://polyhaven.com/license) · [Creator Store](https://create.roblox.com/store)
