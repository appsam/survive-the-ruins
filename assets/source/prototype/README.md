# PROTO-07 맵 원본

`Layout.luau`는 250×250 studs 개발용 맵의 좌표, 크기, 4-stud 격자, 정본 참조 ID를 정의한다. `Map.luau`는 Roblox 기본 Part, Material, Font로 외형 세 종과 내부 및 외부 구조를 조립한다. 직접 제작한 지붕, 벽, 표지판, 자원 블록, 바리케이드와 경기장에 외부 모델·텍스처·음원·마켓플레이스 ID를 사용하지 않았다. 프로젝트 자체 제작 에셋으로 기록하며 제3자 라이선스나 공개 배포 권리를 부여하지 않는다. 엔진 내장 재질과 글꼴은 Roblox에서만 사용한다.

- 주택 3개는 경사 지붕과 12-stud 출입구, 식료품점은 차양과 16-stud 출입구를 사용한다.
- 정비소와 창고는 높이가 다른 두 지붕 및 16-stud 출입구를 사용하는 산업형 외형이다.
- 시작 광장, 중앙 가로, 주거 보행로와 정비소 쪽 통로가 여섯 건물을 연결한다. 북동쪽 Region A 시험 경기장은 바리케이드가 유일한 입구다.
- 시작 공급 지점은 회복용 배치 후보를 나타낸다. 파밍 표시 및 참조 ID는 상호작용과 지급을 통합할 때 사용한다.

## Studio에서 모델 재생성

저장소 루트에서 다음 명령을 실행한다.

```sh
mkdir -p build
rojo build assets/source/prototype/author.project.json --output build/PROTO07-Local-Author.rbxlx
```

이 파일을 Studio 편집 모드에서 열고 Command Bar에서 원본을 조립한 뒤 로컬 파일에 저장한다.

```luau
local storage = game:GetService("ServerStorage")
require(storage.PrototypeAuthor.Map).build().Parent = storage
```

생성 위치와 매니페스트의 SHA-256을 함께 갱신한다.

```sh
python3 assets/source/prototype/export_model.py build/PROTO07-Local-Author.rbxlx src/server_assets/prototype/DEV-PROTO-07.rbxmx
shasum -a 256 assets/source/prototype/* src/server_assets/prototype/DEV-PROTO-07.rbxmx
```
