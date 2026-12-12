# 检查与单测

改动后按此流程选择、运行和记录检查、单测与 Playtest。

1. **选择验证**。按改动选择[检查](../specs/check-radius.md#检查命令)和[单测](../specs/coding.md#单元测试)，按候选差异选择检查时转[按变更运行检查](#按变更运行检查)。以实际文件为例：纯表现改动（如 `game/assets/ui/title.webp`）仅触发 `assets` 与 `unit`；物理或系统改动（如 `game/systems/physics/settlement.gd`、`game/systems/hud/score.gd`）触发 `fmt`、`lint` 与 `unit`。体验验收可[运行游戏](../README.md#运行游戏)，专项体验走对应 [Playtest](../README.md#体验测试playtest)。
2. **运行验证**。新检出按需先[建立缓存](../specs/coding.md#运行与诊断)，再执行 `just check unit`（发现或执行零条用例时直接失败）及适用的 Playtest。自动取证运行 `just lab capture <场景名>`，并用 `just lab verify <证据目录>` 核对 `godot_run.json`、非空 `run.log`、非空白 8-bit RGB/RGBA 截图与候选版本绑定。人工交互试玩加 `--interactive` 启动，按 F12 截图并在关闭窗口后生成证据目录。涉及入口启动时，运行 `just play --headless --quit-after 5` 验证。失败（如 `-- --simulate-failure`）或证据被拒绝时，修复后必须以新建隔离目录从同一 `just lab capture` + `just lab verify` 入口复跑，禁止复用旧目录覆盖。
3. **取证、交审与复验**。按[运行记录](../specs/pr.md#运行记录)选择证据，需要媒体时转[录制验收证据](recording.md#录制验收证据)。按[验证与评审](../specs/subagents.md#验证与评审)记录自动验证和人工体验，附实际执行的候选 SHA 或 `git write-tree`。自动取证通过不等于人工体验通过，`human_review.json` 固定为 `pending`，构图与手感必须由验收人在同版本实机试玩后单列结论。同版独立评审、人工退回后从同一入口重跑并复验，缺少应有证据时暂停交审并回报受阻。

## 最短可复跑示例与后续场景接入

1. **干净检出到复验**：依次运行 `just init`、`just import`、`just check unit`、`just lab capture smoke --seed 42`、`just lab verify game/reports/playtests/smoke/<run_id>`。输入为 `--seed 42` 与自动推进 2 步；验收人分别为自动校验脚本（核对日志、截图与候选绑定）与独立人工验收人（实机试玩 `just lab playtest smoke`）；预期自动校验退出码为 0、生成 1280×720 非空白截图且 `human_review` 保持 `pending`。
2. **接入后续场景**：在 `game/playtests/` 新建 `<场景名>_playtest.tscn` 与同名脚本，解析 `--capture-dir`、`--run-id`、`--seed`、`--auto` 并输出 `godot_run.json` 与实渲染截图，即可直接复用 `just lab playtest`、`just lab capture` 与 `just lab verify`。

## 按变更运行检查

1. **选定基准**。本地先暂存完整候选。核对 PR 或 CI 时先按[选查方式](../specs/check-radius.md#选查方式)取得对应的基准提交。部分暂存时，在内容与待交付候选一致的检出上运行检查。
2. **预览检查**。按需用[选查方式](../specs/check-radius.md#选查方式)中的命令预览命中的检查和路径，调整匹配规则后重新预览。
3. **执行检查**。按命中的检查准备项目资源和缓存。涉及独立资产仓时按[同步素材](assets-sync.md)恢复锁定素材，再按[选查方式](../specs/check-radius.md#选查方式)运行 `just check affected` 并记录结果。

## 已知风险与待验用例

下列玩法与集成风险对应后续工单，当前骨架未实现对应玩法，统一标记为「待验」。后续交付对应工单时须从实际入口补齐可执行用例与证据。

| 风险项 | 对应工单 | 状态 | 验证入口与操作 | 责任人 | 证据位置 |
| --- | --- | --- | --- | --- | --- |
| 隐藏信息（半盲选与信息隔离） | `#5`、`#6` | 待验 | `just check unit` 与桌面选物 Playtest 核对未公开的牌面或配置信息不提前泄露 | 玩法实现者与独立评审人 | `game/reports/` 与 PR 运行记录 |
| 固定步（物理步长与无窗口回放一致） | `#9` | 待验 | 同一场景与固定种子对比 `just check unit` 无窗口回放与 `just lab capture` 轨迹 | 物理实现者与独立评审人 | `game/reports/playtests/` 与单测报告 |
| 碰板误报（边界碰撞与出界判定） | `#4`、`#9`、`#10` | 待验 | 边界贴边投放与高速碰撞回归单测及 `just lab capture` 截帧核对 | 物理实现者与独立评审人 | `game/reports/playtests/` 与 PR 运行记录 |
| 同格（同格落点与边界归属） | `#4`、`#10` | 待验 | 同格落点判定与边界归属单测及 `just lab playtest` 实机核对 | 规则实现者与独立评审人 | `game/reports/` 与单测报告 |
| 跨局残留（局间状态与节点清理） | `#5`、`#8` | 待验 | 入口连续对局两场 `just play` 与 `just lab capture` 核对重置状态 | 系统实现者与独立评审人 | `game/reports/playtests/` 与 PR 运行记录 |
| 资源错位（多部件锚点、缩放与标尺） | `#3`、`#10`、`#11` | 待验 | `just check sculta`、`just check unit` 与 `just lab capture` 同视角截图对比 | 资产与场景实现者及人工验收人 | `game/reports/playtests/` 与前后对比图 |
