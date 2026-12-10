# CONTENT-05 효과음과 시각 효과

## 제작·권리

`assets/source/audio/content05/synthesize.py`가 원래의 오실레이터, 시드 고정 노이즈, 필터 및 엔벌로프로 45개 효과음을 생성한다. `cues/`에는 개별 WAV가, `district-feedback.wav`에는 같은 PCM과 40 ms 무음 간격을 담은 음원 뱅크가 있다. 24 kHz 모노, 16비트 PCM이며 최대 피크는 −6.99 dBFS다. 합성기는 Python 표준 라이브러리만 사용한다. 원본, SHA-256, 구간과 출처는 `assets/manifest/content05-feedback.json`에서 확인할 수 있다.

프로젝트가 작성한 11종의 시각 효과는 텍스처 없이 로컬 Part의 크기·방향·색·궤적으로 표현한다. 품질 Low는 최대 12조각, 그 밖의 품질은 최대 30조각이다. 모든 조각은 충돌·접촉·쿼리·그림자를 끄고 0.38초 안에 정리한다.

## 재생 경로

- 플레이어 GUI의 `Content05MasterVolume`, `Content05EffectsVolume`, `Content05AmbientVolume` 범위는 0–1이다. UI는 스테레오 출력으로 직접 연결한다. 월드 효과와 환경음은 주인공 위치의 청취자와 월드 좌표에 놓인 송신기를 사용하며 58 studs에서 감쇠가 끝난다.
- 기본 경로는 Roblox가 설치한 8개 `rbxasset://sounds/` 소스를 런타임에서 참조한다. 개별 큐에 적용하는 재생 속도·길이, 믹스 및 공간 위치는 원장과 실행 코드에 있다. Roblox 배포본의 음원은 이 저장소에 복사하지 않았다. 기본 경로의 청감은 원본 합성 WAV와 다르다.
- 미공개 로컬 Studio Play의 Client Command Bar에서 `feedback_local_bank.luau`를 실행해 `district-feedback.wav`를 고른다. 이때 사용하는 `rbxtemp://` URI는 그 Play 세션의 File 객체 수명 동안 유효하다. 파일 선택·오디오 로드가 성공한 후 조작한다. [Studio 파일 선택](https://create.roblox.com/docs/reference/engine/classes/StudioService#PromptImportFileAsync) · [임시 URI 수명](https://create.roblox.com/docs/reference/engine/classes/File#GetTemporaryId)
- 승인된 영구 음원 ID가 발급되면 통합자가 `SoundService.Content05AudioBank`에 URI를 지정할 수 있다. 기본값은 미지정이다. `AudioPlayer.PlaybackRegion`이 합성 WAV의 샘플 위치에 해당하는 구간을 재생한다. [AudioPlayer](https://create.roblox.com/docs/reference/engine/classes/AudioPlayer#PlaybackRegion)
- 로컬 `SoundService.DistrictFeedback`의 `LastCue`와 `AudioSource`는 재생 요청을 표시한다. 원본 뱅크는 `ORIGINAL_BANK`, Roblox 기본 경로는 `ENGINE_FALLBACK`이다. 실측 시 해당 플레이어의 `IsReady`, `TimePosition` 및 실제 소리도 확인한다. 배경음악과 침공 예고음은 등록하지 않았다.

## 입력과 관찰 대상

| 영역 | 효과가 발생하는 근거 |
| --- | --- |
| 공격·채집·수리 | 유효한 명령 응답의 `Action.Begin` 수락. 시작 동작만 재생한다. 타격은 대상 HP 감소를 따로 관찰한다. |
| 인벤토리·파밍·제작·건설 | 해당 명령 수락. 실패는 UI 실패음으로 구분한다. 이전 세션 응답 및 반복 KeepAlive는 무음이다. |
| 로봇·전력 | 배치·작업 설정·시작·정지 명령 수락, 실제 `Activity`의 `CHARGING` 진입·종료, FAC-21 PointLight의 Enabled 변경을 관찰한다. |
| 체력·파괴 | 플레이어 Humanoid의 HP 감소, 월드 `ACTIVE → DEAD_PENDING`, 엔티티 HP 감소 및 0 도달을 관찰한다. 현재 서버는 적 처치 때 마지막 HP 대신 엔티티를 제거하므로 처치 전용 효과에는 A의 확정 이벤트 포트가 필요하다. 월드 교체·사거리 밖 제거가 오인되지 않도록 단순 제거는 무음이다. |
| 환경·UI | 접지한 실제 보행 거리와 바닥 재질, 권위 DAY/NIGHT, 가까운 지역 장벽 해금, GUI 버튼 Activated를 사용한다. |

## 재현

```sh
python3 assets/source/audio/content05/synthesize.py
python3 tests/integration/content05/feedback_check.py
luau tests/integration/content05/feedback_spec.luau
luau-analyze src/client/feedback/CueRouting.luau tests/integration/content05/feedback_spec.luau
luau-compile src/client/feedback/Effects.client.luau >/dev/null
```

별도 Studio 증빙에서는 가방을 열고 퀵슬롯을 선택한 뒤 보행·채집·실패 동작을 연속으로 기록한다. FAC-21과 로봇은 전력 및 실제 활동 전이와 큐가 일치하는지 확인한다. 조명·충전이 거절된 명령에서 성공음이 재생되면 실패다.
