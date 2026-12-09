# 호미와 채집통

`scenes/equipment.tscn`의 `AnimationPlayer`에서 호미와 줍기 모션을 편집합니다. `RightHand/Hoe`와 `RightHand/HeldCatch`, `LeftHand/Bucket/Contents` 경로를 유지하세요.

| 동작 | 길이 | 게임 이벤트 |
|---|---:|---|
| 호미 | 0.75초 | 0.34초에 굴착 |
| 줍기 | 1.25초 | 0.35초에 손에 표시, 0.9초에 통에 담기 |

이벤트 시점은 `equipment.gd`에서 조정합니다. 호미 강화는 모션 재생 속도를 높입니다. 통에는 최대 6개의 생물 표본이 보이고 전체 수량은 HUD에 표시됩니다. Ctrl은 시점 높이와 이동 속도를 낮춥니다. 플레이어 충돌체는 같은 크기로 유지됩니다.
