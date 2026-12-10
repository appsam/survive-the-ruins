# 실제 S01 월드 · 일몰 · 조명 · 충전

PC Roblox Studio Play 1057×610, 55도 카메라에서 S01 시설 앞을 촬영했다. 광원·시설·로봇 초기 상태와 시계 위치는 격리된 로컬 검수 Place에서 준비했다. 조명과 충전은 게임의 실제 서버 명령을 사용했다. 같은 좌표에서 장면을 비교하고 두 시험 파일은 로컬에 보관했다.

| 실제 장면 | B01 환경과 이전 C 모델 | B02 환경과 C02 모델 |
| --- | --- | --- |
| 주간 240초 | [원본](baseline/day.jpg) | [원본](revision/day.jpg) |
| 일몰 525초 | [원본](baseline/sunset.jpg) | [원본](revision/sunset.jpg) |
| 야간 568초 | [원본](baseline/night.jpg) | [원본](revision/night.jpg) |
| 시간 변화 | [영상](baseline/cycle.mp4) | [영상](revision/cycle.mp4) |
| FAC-21 조명 | [스위치 영상](baseline/lighting.mp4) | [스위치 영상](revision/lighting.mp4) · [OFF](revision/light-off.jpg) · [ON](revision/light-on.jpg) |
| BOT-01 이동·충전 | [충전 영상](baseline/charge.mp4) | [충전 영상](revision/charge.mp4) · [충전 중](revision/robot-charging.jpg) |

B01의 이 Place에는 D02 효과 코드와 이전 C 모델이 들어 있다. 로봇·시설과 도시가 함께 초기화되면서 다섯 그룹이 EditableMesh 예산을 넘겨 18개 메시, 25,253개 삼각형만 보였다. 최초 스위치 명령 두 건도 시계 이동 직후 NOT_READY였다. 서버 전력 정산이 진행된 뒤 OFF와 ON이 모두 승인됐다. 같은 시각으로 고정한 개선판에서는 도시를 먼저 올린 뒤 시설을 준비해 주변 33개 메시와 54,497개 삼각형 전부를 표시했다. 원본 GLB 전체 162,591개 삼각형 중 162,257개가 검수 패킷에 들어갔다. 두 실행은 보이는 메시 수와 준비 순서가 달라 직접적인 프레임 전후 비교에 사용하지 않았다. [기준 실행과 오류](baseline/world-proof.json) · [개선 실행](revision/world-proof.json) · [B 원본 지문·좌표 ID](revision/intake.json)

개선판에서는 공장 앞 바닥과 벽 장식이 주간에 드러난다. 일몰에 따뜻한 색이 강해지고 야간에는 플레이어 주위의 원형 시야만 남아 바깥쪽 길은 어두워진다. FAC-21 스위치 명령이 승인된 같은 밤에 범위 24의 PointLight가 꺼졌다가 다시 켜졌다. 야간 HUD의 버튼은 계속 보인다. 플레이어 시야와 시설 조명의 범위는 각각 24 studs다.

실제 Robot.RequestCharge 응답은 OK였다. 서버가 복귀와 충전 상태를 보고했고, 충전 구간 에너지는 첫 관측 70.16 E에서 마지막 관측 87.89 E로 증가했다. 이후 MANUAL_STOP의 권위 에너지는 100 E였다. BOT-01의 6관절 움직임과 충전 효과 5건을 기록했다. 표시된 실제 C 모델은 BOT-01, FAC-01, FAC-17, FAC-20, FAC-21이다. [관절·이동·효과·권위 원자료](revision/observations.json)

### 녹화를 끈 PC 전경 측정

준비된 동일 B02·C02 장면에서 각 90프레임을 측정했다. 전경 상태를 구간 전후 모두 확인했다. Studio 총 메모리를 사용했으며 실기기 GPU·RAM 측정은 별도다. [각 구간의 시각·카메라·전경·메모리](revision/unrecorded-metrics.json)

| 장면 | p50 ms | p95 ms | Studio 총 MB |
| --- | ---: | ---: | ---: |
| 주간 · ON | 16.70 | 17.33 | 4317.07 |
| 일몰 · ON | 16.69 | 17.30 | 4305.57 |
| 야간 · ON | 16.69 | 17.36 | 4306.57 |
| 야간 · OFF | 16.67 | 17.31 | 4312.47 |
| 야간 · ON | 16.68 | 17.25 | 4312.30 |

### 재현

검수 ZIP의 places/S01-Light-Robot-LOCAL.rbxlx를 Studio에서 Play한 뒤 Robot setup READY 출력을 기다린다. J·U·L은 주간·일몰·야간 관측 시점, P는 조명 접근, N·O는 실제 스위치 끄기·켜기 요청, I는 관측 위치 복귀다. Y로 시간을 흐르게 하고 K로 충전을 요청한다. 일반 제품은 별도 places/Product.rbxlx이다. S01-Review.rbxlx는 제품에 B 시각 레이어만 연결한 로컬 Place다.

로컬 월드 메시에는 B의 UV와 BaseColor를 적용했다. 별도 normal·ORM·emissive 맵과 영구 Roblox 에셋 발급은 이 검수의 범위 밖이다. 주요 모델은 C의 실제 GLB LOD1을 썼다. 기준과 개선 원자료의 Studio 계정 표시는 QA로 치환했다. 캡처·영상 바이트 및 해시는 원본과 같다. [최종 Place 조립 기록](revision/D-World.assembly.json) · [제품용 시각 레이어 조립 기록](revision/D02-C02-B02-overlay.assembly.json)
