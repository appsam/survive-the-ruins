# ART-PROD-02D · 통합 검수 입력

[시각 검토판](design-review.html) · [화면 점유와 시각 평가](design-review.md) · [모바일 실측](performance/README.md)

| 입력 | 고정값 |
| --- | --- |
| A 공통 기준 | 563438cb2bb3571139d1497c34b85fc125af7a0c |
| 보존한 01D 기술·디자인 후보 | c7567b6af1f24847300c62c7199c8e2fc8c11c5e |
| D02 실제 제품 코드·에셋 | d0272a1070a4bb1c3faf8671b7cd41bc3da80fa0 |
| Product.rbxlx SHA-256 | ca1910b0d75b0179bba4a901821646a9d5a6de5bfca6cbe66a383c1ae90ab2c7 |
| C02 모델 원본 (12종) | 4dc84fd22f97c624c9625bbe21bdee50eb6b92fc |
| B02 S01_near.glb SHA-256 | 240fd4865b14e23ebe359e4b94e23131e69e2b4ae3fafaebdef1db2e834a5e9c |

places/Product.rbxlx는 제품 Rojo 빌드다. places/S01-Review.rbxlx는 같은 제품에 B02 시각 레이어만 연결한 미게시 사본이며 A의 시험 환경을 연결할 수 있다. places/S01-Light-Robot-LOCAL.rbxlx에는 시간·시설·로봇을 준비하는 시험 fixture가 있다. ZIP 루트의 manifest.json에서 각 파일 및 증빙 커밋의 해시를 확인할 수 있다. D-development.bundle은 위 A 공통 기준 이후의 D 커밋을 포함한다.

### S01 월드와 실제 조작

B02 도시를 C02 시설·로봇과 같은 카메라에서 확인했다. 원본 GLB의 197개 노드와 162,591개 삼각형에서 만든 검수용 시각 레이어다. B02 원본은 위 파일 SHA-256으로 식별한다. 단계별 낮·일몰·야간 화면과 FAC-21의 실제 토글, 로봇의 이동·충전 효과를 같은 Place에서 수집했다. [월드 화면과 입력 기록](world/README.md)

같은 적·노드·야외 보관처에서 01D와 02D 모두 적 HP 60→46, 플레이어 HP 55→45, 목재 20→28, 접착제 1→3을 확인했다. 충격·목재 파편·획득 효과는 클라이언트에 생성됐고, 열린 루팅 패널에 가려진 획득 효과는 영상에서 궤적을 식별하기 어렵다. [실제 조작과 전후 영상](action/README.md)

### 모바일 메모리

이전 같은 Studio 프로세스의 비교에서는 +133~203MB가 관측됐다. 새 프로세스에서 실행 순서를 바꿔 비교한 결과는 이 증가를 재현하지 못했다. 기준 그래픽과 최종 C02 제품의 세 번째 가방 닫기 총량은 **4190.6 / 4161.3 MB**였다. 독립 실행 간 총량 차이를 코드의 절감량으로 계산하지 않았다.

동일한 B01 장면에서 텍스처만 비활성화하면 GraphicsTexture가 5.42MB 줄었다. UI 아틀라스의 추가 원시 픽셀은 1.03MiB, UI 비활성 실험의 동일 태그 차이는 0.08MB였다. 엔진 태그와 원시 픽셀은 다른 지표다. 로봇 LOD1의 같은 키로 생성·해제를 반복해 참조가 2→0으로 돌아오는 것을 확인했다. 이번 제품은 메시 패킷을 계속 이중 보관하던 부분을 없애고 관절 원점과 소스 해시만 재사용한다. [분리 조건과 측정값](performance/README.md) · [실험별 값](performance/comparison.csv) · [Place 바이트 원장](asset-bytes.json)

iPhone 13 가로 Device Simulator에서 가방을 터치한 여섯 관측 구간의 p95 중앙값은 전경 기준 24.89ms, 최종 19.64ms였다. 최종판에서 가장 느린 구간은 53.46ms였다. 이 요인 분리 비교는 B01 환경을 고정했다. B02 전체 장면 표본은 별도 월드 시험으로 기록한다. 실제 저사양 기기 RAM·GPU 측정은 후속 검증이다.

### 검증 경계

37개 자동 회귀가 제품 커밋에서 통과했다. UI-R01, 기존 세션·서버 권위, 5개 퀵슬롯, 12개 언어별 725/725키를 확인했다. 게임 서버·공통 계약·정본에는 변경이 없다. [회귀 명령·종료 코드](regression.json) · [UI-R01](regression/ui_implement01-rojo-mirror.log) · [언어별 결과](regression/ui_redesign_localization-check_catalog.log)

대표 세 화면의 시각 디자인은 사용자 승인 대기 중이다. 원어민 감수, 실기기 성능 및 출시는 이 제출로 승인되지 않는다.
