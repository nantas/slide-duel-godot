# 物理校准签核记录

本文件由 `scripts/physics_solidify.py` 根据 `docs/physics-signoff.json` 与当前物理分层指纹自动生成。

- 环境指纹：`325a2b38bf4b`
- 正式目录指纹：`d64cf4acfcb6`
- 当前已签核通过的正式物品（3/13，后续更新 `PHYSICS_CONFIRMED_IDS` 依据）：`balloon`、`poop_plush`、`sponge`

## 逐件签核状态

| 物品 | 类型 | 材质 | 状态 | 裸放 / 实战中位 | 物品指纹 | 备注 |
| --- | --- | --- | --- | --- | --- | --- |
| 气球 (`balloon`) | 正式 | `rubber_bouncy` | 通过 | 17.08 / 18.15 m | `408d9cabd2` | 已通过同品 A/B 与审阅队列确认单件体感 |
| 书本 (`book`) | 正式 | `paper` | 待验 | — | `de440d62db` | — |
| 热狗 (`hotdog`) | 样例 | `bun:foam_plush`, `sausage:rubber_grip` | 通过 | 样例中位 8.84 m | `8762623a8a` | 已通过多件审阅队列确认热狗面包材质联动表现 |
| 动圈麦克风 (`microphone`) | 正式 | `metal_hard` | 待验 | — | `1e732cc22d` | — |
| 马克杯 (`mug`) | 正式 | `ceramic` | 待验 | — | `d775a98a59` | — |
| 双截棍 (`nunchaku`) | 样例 | `stick_a:wood`, `stick_b:wood` | 待验 | — | `986c13b703` | — |
| 纸团 (`paper_ball`) | 正式 | `paper` | 待验 | — | `0c770a45b7` | — |
| 企鹅不倒翁 (`penguin_tumbler`) | 正式 | `hard_plastic` | 待验 | — | `78ae58c455` | — |
| 小猪存钱罐 (`piggy_bank`) | 正式 | `ceramic` | 待验 | — | `9109fedd82` | — |
| 马桶搋子 (`plunger`) | 正式 | `rubber_grip` | 待验 | — | `319702d451` | — |
| 粉色便便毛绒玩具 (`poop_plush`) | 正式 | `foam_plush` | 通过 | 10.59 / 11.65 m | `ac764ba76b` | 已通过多件审阅队列确认粉色便便毛绒手感 |
| 实心橡胶球 (`rubber_ball`) | 正式 | `rubber_bouncy` | 待验 | — | `f32d45c210` | — |
| 肥皂 (`soap`) | 正式 | `soap_wax` | 待验 | — | `7ddcb5f959` | — |
| 海绵 (`sponge`) | 正式 | `foam_plush` | 通过 | 7.67 / 7.29 m | `4f5e4bd884` | 已通过多件审阅队列确认海绵受共享材质联动表现 |
| 订书机 (`stapler`) | 正式 | `metal_hard` | 待验 | — | `cfc3245236` | — |

## 统计前配对预期

- 待十三件正式物品全部确认后补充。
