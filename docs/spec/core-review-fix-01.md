# CORE-01~04 독립 리뷰 보완 검증

재현 기준 커밋은 `4f970307a27729c7a0f4a95fc96b6cffff90e20e`다. 아래 증빙은 Rojo로 빌드한 ModuleScript와 Luau 테스트 시계·경로 어댑터를 사용했다.

| 지적 | 기준선에서 재현한 결과 | 수정본에서 확인한 결과 |
| --- | --- | --- |
| R01 | BOSS-03과 BOSS-04를 퀵슬롯에 지정해도 활성 손이 비어 있었다. | 사용 능력 데이터가 있는 드릴·해머와 일반 도구를 활성 손에서 읽는다. BOSS-01/02 코어는 제외한다. |
| R02 | 장벽 HP가 먼저 감소하고 별도 도구 차감이 리비전 충돌로 실패했다. | World가 발행한 불변 계획을 Inventory 또는 Power 계획과 한 리비전에서 커밋한다. 인위적 충돌에서 HP·내구도·에너지 및 회복 기한은 그대로였고, 성공 후 회복과 영구 개방이 정상 처리됐다. 복제한 장벽 계획은 거부됐다. |
| R03 | 계획 도중 정지·재개한 뒤 이전 요청이 최신 컨텍스트로 커밋됐다. | Router가 WorldService의 권위를 직접 사용하고 원래 컨텍스트로 커밋한다. 다른 Run·nonce·lease·epoch 요청과 이전 phase에서 만든 계획을 차단했다. |
| R04 | 설정은 32 studs였으나 64 studs 셀을 사용했다. 콜백 없이 정지·재개하면 32개 경로 슬롯을 다시 사용할 수 없었다. | 셀 크기는 `rules.ai.spatialCellStuds`를 읽는다. 5초의 요청 수명과 무효화·phase 변경으로 슬롯을 회수하며, 이미 끝난 요청의 콜백은 무시한다. 실패 결과를 읽지 않아도 만료된다. |

`WorldService.planBarrierHit`가 돌려주는 계획은 같은 리비전의 다른 소유자 계획과 묶을 수 있다. WorldService는 자신이 발행한 원본 계획을 검증하고 Coordinator 커밋 뒤에만 해당 회복 기한을 갱신한다. 5초는 경로 처리 슬롯 회수를 위한 로컬 제한으로, NPC 행동 주기나 출시 상한과 독립적이다.

## 재현 및 회귀 검사

**수정 전**은 기준 커밋을 별도 임시 경로에 내보내 Rojo로 빌드하고, 보완 브랜치에서 실행한다.

```sh
baseline_dir=$(mktemp -d)
git archive 4f970307a27729c7a0f4a95fc96b6cffff90e20e | tar -xf - -C "$baseline_dir"
rojo build "$baseline_dir/default.project.json" --output "$baseline_dir/baseline.rbxlx"
python3 tests/unit/review_fix01/check_review.py --baseline "$baseline_dir/baseline.rbxlx"
```

**수정 후**는 보완 브랜치에서 실행한다.

```sh
python3 tools/generate_data.py --check
luau tests/unit/core01/check_modules.luau
rojo build --output build/review-fix.rbxlx
python3 tests/unit/core01/check_data.py build/review-fix.rbxlx
python3 tests/unit/review_fix01/check_review.py build/review-fix.rbxlx
```

실제 RemoteEvent, 저장 및 NPC 경로 탐색 성능 실측은 후속 범위다.
