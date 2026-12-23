# 正式对局流程

正式对局让玩家在 360×640 竖屏逻辑视口中从主菜单进入选物桌面，挑选己方出场物品（对手阵容由本机 AI 自动生成），经过亮牌、发射区摆位蓄力与双轨 Jolt 物理竞速完成整场计分结算。

## Sub-features

- `duel-web-load` 在浏览器加载 `?case=duel_main` 主菜单与蒙太奇展示画面。
- `duel-web-start` 在浏览器画布内点击开始进入选物桌面阶段。
- `duel-web-pose` 点选气球更换朝向，检查实心橡胶球隐藏入口。
- `duel-headless-matches` 使用固定种子 `17` 无头自动跑完两场完整对局（首场与再来一局）并生成投放清单 `manifest.json`。
- `duel-zero-tolerance-replay` 对生成的投放清单分别执行普通无头回放与 `--official` 回放，在 `0.0` 容差下逐字段精确一致。

## How to get to it (user POV)

- 在浏览器打开 `http://127.0.0.1:18088/?case=duel_main`，点击主菜单开始按钮进入选物桌面，拖拽己方物品放入底部黄色选区确认出场。
- 在终端运行固定种子无头整场对局与双端二进制回放比对。

## Driving it with verify_ctl.py and ego-browser

Preconditions:

- 隔离预览服务在 `18088` 端口运行且 `verify_ctl.py doctor --run-id <run_id> --port 18088` 返回 `"healthy": true`。
- 当前无并发 Godot 进程。

- **加载主菜单画面。** 用 `ego-browser` 打开 `http://127.0.0.1:18088/?case=duel_main`，确认 `document.querySelector("main") === null`、画布渲染主菜单标题与底部黄色「开始对决」入口，保存截图 `duel-menu.png`。
- **触发进入选物桌面。** 在画布底部主菜单开始按钮区域点击以启动首局，等待转场完成后保存截图 `duel-tabletop.png`，确认画面出现顶部教学提示和桌面 6 槽物品，选物前不显示「朝向」。
- **检查朝向预设。** 用 `?case=duel_main&seed=348` 开局，轻点气球并松手，再点「朝向」。保存 `duel-balloon-poses.png`，检查「左倒」「前倾」「原样」「后倾」「右倒」的顺序、缩略图和选中标记。连续点「左倒」「右倒」，检查菜单保持展开、勾选跟随变化且扎口换边。点空白处收起，确认气球仍选中并保持右倒。再展开点「原样」，直接拖动气球到底部，检查同一次拖动就能收起菜单并进入出场确认。点「再想想」，换实心橡胶球，检查「朝向」消失且仍能拖选。若阵容随样品准入变化，按实际物品重新选种子并记录。
- **运行固定种子两场对局与零容差回放。** 运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py headless --run-id <run_id> duel-replay`，确认 `headless-duel-replay.json` 中三步退出码均为 `0`，新生成的 `manifest.json` 记录 `seed: 17` 与两场对局投放，且 `--official --compare` 输出包含 `容差 0.0` 与全部轮次匹配。

## Gotchas

- 正式对局入口 ID 为 `duel_main`，`duel_showcase` 是带双截棍与热狗样品的快测场景，两者不可混用。
- 玩家在选物桌面只需挑选自己的出场物品，对手物品由 `DuelAi` 按人格权重自动选出，不存在手动替对手选物的步骤。
- `0.0` 容差由 `just check replay --official --compare` 在同平台、同 Godot 构建与同物理指纹下内置强制执行，无需也不可传额外容差放宽参数。
- 跑 `headless duel-replay` 期间严禁并行启动其他 Godot 命令，以免争抢 macOS `user://logs/godot.log`。
