# 检查与单测

改动后按此流程选择、运行和记录检查、单测与 Playtest。

1. **选择验证**。按改动选择[检查](../specs/check-radius.md#检查命令)和[单测](../specs/coding.md#单元测试)，按候选差异选择检查时转[按变更运行检查](#按变更运行检查)。以实际文件为例：纯表现改动（如 `game/assets/ui/title.webp`）仅触发 `assets` 与 `unit`；物理或系统改动（如 `game/systems/physics/duel_track.gd`、`game/systems/presentation/duel_hud_layout.gd`、`game/levels/duel/duel_level.tscn`）触发 `fmt`、`lint`、`architecture` 与 `unit`。体验验收可[运行游戏](../README.md#运行游戏)，专项体验走对应 [Playtest](../README.md#体验测试playtest)。
2. **运行验证**。新检出按需先[建立缓存](../specs/coding.md#运行与诊断)，再执行 `just check unit`（发现或执行零条用例时直接失败）及适用的体验场景。`just check unit` 严禁传 `--quit-after`，`scripts/run-gdunit.sh` 会拦截该参数。人工体验运行 `just preview`，在浏览器打开对应 `?case=`。无头 Playtest 验收使用场景自身支持的 `--auto` 或 `--quit-on-settle`。投放记录用 `just check replay <record>` 做 60 Hz 无窗口复跑。批量姿态试验用 `just play --headless --fixed-fps 60 -s res://playtests/duel_trials.gd`。失败后从同一命令入口复跑。
3. **取证、交审与复验**。按[运行记录](../specs/pr.md#运行记录)选择证据，需要媒体时转[录制验收证据](recording.md#录制验收证据)。按[验证与评审](../specs/subagents.md#验证与评审)记录自动验证和人工体验，附实际执行的候选 SHA 或 `git write-tree`。浏览器能打开不等于人工体验通过，构图与手感必须由验收人在同版本试玩后单列结论。同版独立评审、人工退回后从同一入口重跑并复验，缺少应有证据时暂停交审并回报受阻。

## 最短可复跑示例与后续场景接入

1. **干净检出到复验**：依次运行 `just init`、`just import`、`just check unit`，再运行 `just preview` 并在浏览器打开 `?case=smoke`。单测退出码应为 0。独立人工验收人在浏览器确认冒烟场景可推进。投放记录另用 `just check replay <record>` 复跑。
2. **接入后续场景**。在 `game/playtests/` 新建场景，并登记到 `PreviewCatalog` 后，即可从 `just preview` 的目录或 `?case=` 打开。架构改动还要运行 `just check architecture`。

## 按变更运行检查

1. **选定基准**。本地先暂存完整候选。核对 PR 或 CI 时先按[选查方式](../specs/check-radius.md#选查方式)取得对应的基准提交。部分暂存时，在内容与待交付候选一致的检出上运行检查。
2. **预览检查**。按需用[选查方式](../specs/check-radius.md#选查方式)中的命令预览命中的检查和路径，调整匹配规则后重新预览。
3. **执行检查**。按命中的检查准备项目资源和缓存。涉及独立资产仓时按[同步素材](assets-sync.md)恢复锁定素材，再按[选查方式](../specs/check-radius.md#选查方式)运行 `just check affected` 并记录结果。

## 已知风险与待验用例

下列玩法与集成风险对应后续工单，当前骨架未实现对应玩法，统一标记为「待验」。后续交付对应工单时须从实际入口补齐可执行用例与证据。

| 风险项 | 对应工单 | 状态 | 验证入口与操作 | 责任人 | 证据位置 |
| --- | --- | --- | --- | --- | --- |
| 隐藏信息（半盲选与信息隔离） | `#5`、`#6` | 待验 | `just check unit` 与桌面选物 Playtest 核对未公开的牌面或配置信息不提前泄露 | 玩法实现者与独立评审人 | `game/reports/` 与 PR 运行记录 |
| 固定步（物理步长与无窗口回放一致） | `#9` | 待验 | 同一场景与固定种子对比 `just check unit` 与 `just check replay` 轨迹 | 物理实现者与独立评审人 | `game/reports/physics_replay/` 与单测报告 |
| 碰板误报（边界碰撞与出界判定） | `#4`、`#9`、`#10` | 待验 | 边界贴边投放与高速碰撞回归单测，并在 `just preview` 的 `?case=physics_lab` 核对 | 物理实现者与独立评审人 | PR 运行记录与单测报告 |
| 同格（同格落点与边界归属） | `#4`、`#10` | 待验 | 同格落点判定与边界归属单测，并用 `just preview` 打开 `?case=physics_lab&preset=same_cell` 实机核对 | 规则实现者与独立评审人 | `game/reports/` 与单测报告 |
| 跨局残留（局间状态与节点清理） | `#5`、`#8` | 待验 | 入口连续对局两场，用 `just play` 或 `just preview` 的 `?case=duel_main` 核对重置状态 | 系统实现者与独立评审人 | PR 运行记录 |
| 资源错位（多部件锚点、缩放与标尺） | `#3`、`#10`、`#11` | 待验 | `just check sculta`、`just check unit` 与 `just preview` 的 `?case=items` 同视角对比 | 资产与场景实现者及人工验收人 | PR 运行记录与前后对比图 |
