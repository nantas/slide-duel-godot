# 物理校准签核记录

本文件由 `scripts/physics_solidify.py` 根据 `docs/physics-signoff.json` 与当前物理分层指纹自动生成。

- 环境指纹：`05e8b09cca41`
- 正式目录指纹：`0e3ce8c0e8e3`
- 当前已签核通过的正式物品（3/13，后续更新 `PHYSICS_CONFIRMED_IDS` 依据）：`balloon`、`poop_plush`、`sponge`

## 逐件签核状态

| 物品 | 类型 | 材质 | 状态 | 裸放 / 实战中位 | 物品指纹 | 备注 |
| --- | --- | --- | --- | --- | --- | --- |
| 气球 (`balloon`) | 正式 | `rubber_bouncy` | 通过 | 17.71 / 17.93 m | `408d9cabd2` | 2026-12-23 弧坡修正后试滑通过（book43-recheck 第 9 次提交） |
| 书本 (`book`) | 正式 | `paper` | 待验 | — | `de440d62db` | — |
| 热狗 (`hotdog`) | 样例 | `bun:foam_plush`, `sausage:rubber_grip` | 通过 | 样例中位 15.07 m | `cbd6109170` | 2026-12-23 拱形面包底与侧滚复验通过，恢复正式抽签（bun43-review 第 11 次提交） |
| 动圈麦克风 (`microphone`) | 正式 | `metal_hard` | 待验 | — | `1e732cc22d` | — |
| 马克杯 (`mug`) | 正式 | `ceramic` | 待验 | — | `d775a98a59` | — |
| 双截棍 (`nunchaku`) | 样例 | `stick_a:wood`, `stick_b:wood` | 待验 | — | `986c13b703` | — |
| 纸团 (`paper_ball`) | 正式 | `paper` | 待验 | — | `c6b1452346` | — |
| 企鹅不倒翁 (`penguin_tumbler`) | 正式 | `hard_plastic` | 待验 | — | `78ae58c455` | — |
| 小猪存钱罐 (`piggy_bank`) | 正式 | `ceramic` | 待验 | — | `9109fedd82` | — |
| 马桶搋子 (`plunger`) | 正式 | `rubber_grip` | 待验 | — | `319702d451` | — |
| 粉色便便毛绒玩具 (`poop_plush`) | 正式 | `foam_plush` | 通过 | 11.91 / 11.58 m | `ac764ba76b` | 2026-12-23 弧坡修正后试滑通过（book43-recheck 第 9 次提交） |
| 实心橡胶球 (`rubber_ball`) | 正式 | `rubber_bouncy` | 待验 | — | `f32d45c210` | — |
| 肥皂 (`soap`) | 正式 | `soap_wax` | 待验 | — | `7ddcb5f959` | — |
| 海绵 (`sponge`) | 正式 | `foam_plush` | 通过 | 7.65 / 7.65 m | `4f5e4bd884` | 2026-12-23 弧坡修正后试滑通过（book43-recheck 第 9 次提交） |
| 订书机 (`stapler`) | 正式 | `metal_hard` | 待验 | — | `cfc3245236` | — |

## 统计前配对预期

- 待十三件正式物品全部确认后补充。
