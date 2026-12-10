# 정식 맵 첫날 피격 실측

제품 기준은 `d850c17a31e1b921e73d6fb3fab6e91f2b138067`이다. 별도의 미게시 Place에서 제품 Main에 읽기 전용 관찰기를 붙여 HP 변경과 영속 사망 원인을 수집했다. PC 클라이언트에서 기본 속도로 이동하고 실제 파밍 명령을 보냈다. 장비·재료 지급, 강제 시간 변경, 무적 또는 서버 상태 주입은 사용하지 않았다. 입력은 자동화했으며 전투 회피를 수행한 플레이어의 생존율 측정에는 해당하지 않는다.

Outdoor-06와 S01-BL06 실내 바닥 두 곳에서 파밍했다. 사망 직전 가방에서는 배터리 부품·천·샌드위치를 확인했다. 장착할 공격 도구를 확보하기 전에 질주형이 접근했다. 최초 HP 감소는 활성 84초, 사망은 103초였다. 마지막 포만감은 83, 서버가 보존한 사망 원인은 ENEMY-RUNNER였다. 거리 수치는 HP 표본 시점에 읽은 정수 거리로서 공격 판정 시점의 거리를 뜻하지 않는다.

이 Run에서 제작대, 첫날 수리, 야간 방어, DAY 2, 생존 상태 재접속 및 특수품 획득은 미도달이다. 기존 99초 Run의 사망 원인은 미확인으로 유지한다. T3·출시 밸런스는 미통과이며 정본 수치 변경의 근거로 이 한 사례를 사용하지 않는다.

## 서버 관찰 기록

```text
LOADING t=0 hp=100.0 hunger=100.0 cause=nil nearby=
ACTIVE t=0 hp=100.0 hunger=100.0 cause=nil nearby=
ACTIVE t=84 hp=93.0 hunger=86.0 cause=nil nearby=ENEMY-RUNNER@2
ACTIVE t=85 hp=86.0 hunger=86.0 cause=nil nearby=ENEMY-RUNNER@2
ACTIVE t=87 hp=79.0 hunger=86.0 cause=nil nearby=ENEMY-RUNNER@2
ACTIVE t=88 hp=72.0 hunger=86.0 cause=nil nearby=ENEMY-RUNNER@2
ACTIVE t=89 hp=65.0 hunger=86.0 cause=nil nearby=ENEMY-RUNNER@6
ACTIVE t=91 hp=58.0 hunger=85.0 cause=nil nearby=ENEMY-RUNNER@0
ACTIVE t=92 hp=51.0 hunger=85.0 cause=nil nearby=ENEMY-RUNNER@0
ACTIVE t=93 hp=44.0 hunger=85.0 cause=nil nearby=ENEMY-RUNNER@0
ACTIVE t=95 hp=37.0 hunger=85.0 cause=nil nearby=ENEMY-RUNNER@0
ACTIVE t=96 hp=30.0 hunger=84.0 cause=nil nearby=ENEMY-RUNNER@0
ACTIVE t=97 hp=23.0 hunger=84.0 cause=nil nearby=ENEMY-RUNNER@0
ACTIVE t=99 hp=16.0 hunger=84.0 cause=nil nearby=ENEMY-RUNNER@0
ACTIVE t=100 hp=9.0 hunger=84.0 cause=nil nearby=ENEMY-RUNNER@0
ACTIVE t=102 hp=2.0 hunger=83.0 cause=nil nearby=ENEMY-RUNNER@2
DEAD_PENDING t=103 hp=0.0 hunger=83.0 cause=ENEMY-RUNNER nearby=ENEMY-RUNNER@2
```

로컬 영상 `runner-diagnostic.mp4`의 SHA-256은 `c6e5214e8c4ef674ef59bb1a2652288ea8a8187d7512af6f7f371e4029f2c44a`이다.
