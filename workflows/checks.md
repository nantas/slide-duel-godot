# 检查与单测

改动后按阶段选择检查、单测与 Playtest，避免把交付前全量门禁前置到早期体验的每一轮微调。

## 快速人审与交付门禁分档

按当前目标在两档之间切换，不降低合入前的最终质量门槛。

- **快速人审（早期迭代与画面手感调优）**：适用于需要人工尽快体验模型、渲染、镜头或手感并定方向的中间轮次。
  - **轻量自检**：只运行直接受改动影响的快速检查。改 3D 模型运行 `just assets blender <id>`（导出自带部件与 GLB 门禁），按需补 `just import` 与 `just check blender <id>`；改 GDScript 或场景只运行对应定向单测（例如 `just check unit tests/unit/<套件>.gd`），无直接对应套件时记录无适用定向单测，不虚构用例也不因此退回全仓单测。
  - **暂缓项**：中间人审轮次不运行全量 `just check affected`、`just check all`、全仓单测，也暂缓独立评审。已在独立 worktree 内修改时，直接在正式路径保留工作区改动并用 `git diff` 核对增量，不在临时目录重复制作试样再搬回正式路径；若要执行正式提交，仍须获授权并遵循提交前选查与 pre-commit 钩子。
  - **预览与人审入口**：中段自查时不反复重打 Web 包，仅在准备交人体验前由 Agent 运行一次 `just preview` 更新导出并启动或复用后台服务（端口被其他检出占用时另指定 `--port`）。按 `PreviewCatalog` 中实际承载本次改动的场景填入 `?case=<场景名>`；未登记的新场景先登记，或在无法走 Web 预览时说明原因并改用本机 `just play`。离线截图或录屏经 `just preview stage` 托管后，按[UI Hub 呈现与外链规范](../specs/reporting.md#ui-hub-呈现与外链规范)发布 `review-<topic>` 决策卡（内嵌轻量缩略图，顶部 `links` 附 `?case=<场景名>` 与 `/review/<bundle_id>/` 局域网链接、改动摘要与观察点），交用户快速体验并回收结论。
- **完整门禁（推送、提 PR 或合入前）**：适用于人工确认方向，准备推送分支、创建或更新 PR、合入目标分支前。
  - **集中全检**：未提交候选先暂存，运行一次 `just check affected`；已提交的 PR 按[按变更运行检查](#按变更运行检查)以目标分支共同祖先为基准运行 `just check affected`。需要全仓基线核对时，先用 `just check affected --dry-run` 核对路径闭合，再运行一次 `just check all`，不在同一冻结树上把覆盖范围完全相同的各项检查重复执行两遍。
  - **独立评审**：在最终交付候选上按[验证与评审](../specs/subagents.md#验证与评审)集中执行一次独立 `reviewer` 评审。同一候选树、范围与有效证据已有同版通过评审时直接复用，不重复评审。
  - **人验入口**：适用浏览器体验的人工验收项，由 Agent 先运行 `just preview` 同步至当前候选，并按[UI Hub 呈现与外链规范](../specs/reporting.md#ui-hub-呈现与外链规范)通过 `decision` 卡片附含对应 `?case=<场景名>` 与 `/review/<bundle_id>/` 的局域网访问地址、候选 SHA 与观察点；纯规则差异核对或无法走 Web 预览的验收项，按[汇报规范](../specs/reporting.md#请求决定)提供差异链接或本机入口。
- **减弱动态默认不随版本附加**：后续功能迭代、快速人审、交付录制与验收默认不再额外制作、验收或维护「减弱动态（`&motion=reduced`）」版本，也不在无明确需求时为新演出同步补齐减弱动态分支；仅在用户明确提出相关需求时再单独设计与验收。

## 快速人审后的交付

开发、修复或重构任务交人试玩时，保留「完整检查与独立评审」「交付并读回」待办。记录预览对应的提交或工作区内容、体验范围和入口。收到用户答复或对应决策卡提交后，由主 Agent 在当回合继续处理。

1. **核对反馈**。用户明确表示当前体验通过时，记录已验证的行为。若还要求调整，先改动并复验受影响的部分。仅表示偏好、反馈指向旧版或未答复时，不推定验收通过。只做方案或试玩、明确要求停下时，遵守原任务边界。
2. **启动完整门禁**。体验通过且实现范围已完成，立即按[完整门禁](#快速人审与交付门禁分档)选查、补齐运行证据并对同一候选独立评审。还有其他实现项时继续剩余工作。检查或评审未通过时先修复、复验。
3. **按已有授权交付**。核对用户指令和用户明确启用的协作模式所覆盖的仓库、分支与动作。例如，当前任务已获准提交、推送个人分支和创建草稿 PR 时，检查和评审通过后直接转[研发 PR 交付](pull-request.md)，读回现有 PR 并按权限更新，或创建草稿并读回链接与候选 SHA。无需等用户再说「提 PR」。明确只交本地时按[本地交付](../specs/pr.md#本地交付)收尾。缺少授权时先完成可执行步骤、准备正文，再主动请求缺少的动作授权并保留待办。

试玩结论只覆盖当时验证的内容。按[授权规范](../specs/authorization.md#版本绑定)核对正式人验的版本和范围，未覆盖的变更另列验收项。提交、推送、更新已有 PR 和发版分别核对权限，不能从「验证通过」推导这些授权。当前 PR 候选的正式 G6 验收通过后，由 Agent 直接将草稿 PR 转为正式（Ready）交用户自行合并；合并永远由用户执行，禁止 Agent 代合并。

## 前置预筛（`decide`）

在产出多张截图与录屏、做同机位前后视觉对比、派发独立 `reviewer` 评审大 diff，或拟写与交接 PR 前，默认优先使用 Pi 内置 `decide` 工具做低成本 `advisory` 预筛与风险分流，减少无效轮次并避免把大量截图或长录屏直接塞入主会话上下文。

- **截图与录屏健康预筛**：对 `verify_ctl.py capture` 截图、Web 预览抓图或游玩录屏，用 `op: "check"` 搭配仓库预设 `slide-duel-capture-health@1`（`.pi/decisions/slide-duel-capture-health.json`）或内置 `game.video-health@1` 过滤黑屏、纹理破损与 HUD 裁切；单次请求内联媒体总上限 `20 MiB`（单文件原始 `64 MiB`），瞬态动作或长录屏可配 `slowMo` 精确时间窗裁剪。同机位客观缺陷前后对照用 `op: "compare"` 与 `game.ab-regression@1`，工具会自动剥离 `label` 与路径做双盲互换，判据须写候选中立的可观测目标状态（勿写 `Before`/`After`），传入拼图时仍须用 `roi` 裁去画面内文字标题。
- **交付前 Diff 与单测断言预筛**：派发独立 `reviewer` 或处理多文件改动前，用 `code.diff-fastpass@1` 扫描候选差异，大仓候选文件重排用 `code.file-rerank@1`（`op: "rank"`）；涉及 `game/tests/unit/*.gd` 断言修改时，用 `hc.assertion-integrity@3` 提前圈出可能削弱断言的改动供评审重点复核。
- **PR 草稿清单预筛**：交付 `pr` 子代理或发布前，用仓库预设 `slide-duel-pr-audit@1`（`.pi/decisions/slide-duel-pr-audit.json`）对照 [PR 提交规范](../specs/pr.md)核查 WHY/HOW/WHAT、候选 SHA、实跑验证结果与四维合并风险评分是否齐备。
- **不可替代红线**：`decide` 仅用于前置分流与排序辅助，不替代 `just check affected`、`just check blender`、`just check replay`、`just check calibration`、独立 `reviewer` 评审以及人工构图与手感验收。子代理仅调用 `check`、`compare`、`rank`，严禁自行调用 `op: "outcome"`。贴图观感严格遵守 [3D 建模与贴图派发路由](../specs/subagents.md#3d-建模与贴图派发路由)，禁止任何 AI 视觉打分。

## 检查与验收步骤

1. **选择验证**。早期体验轮次按[快速人审](#快速人审与交付门禁分档)只选定向检查；准备交付时按[检查](../specs/check-radius.md#检查命令)和[单测](../specs/coding.md#单元测试)选查，按候选差异选查转[按变更运行检查](#按变更运行检查)。以实际文件为例：纯贴图资产（如 `game/assets/ui/duel_controls.svg`）仅触发 `unit`；GDScript 改动（如 `game/systems/physics/duel_track.gd`、`game/systems/presentation/duel_hud_layout.gd`）触发 `fmt`、`lint`、`architecture` 与 `unit`；场景改动（如 `game/levels/duel/duel_level.tscn`）触发 `architecture` 与 `unit`。体验验收可[运行游戏](../README.md#运行游戏)，专项体验走对应 [Playtest](../README.md#体验测试playtest)。
2. **运行验证**。新检出按需先[建立缓存](../specs/coding.md#运行与诊断)，再执行对应档位的检查及适用体验场景。`just check unit` 发现或执行零条用例时直接失败，严禁传 `--quit-after`，`scripts/run-gdunit.sh` 会拦截该参数。交人体验时由 Agent 运行 `just preview` 更新服务，并提供含对应 `?case=` 的浏览器链接。无头 Playtest 验收使用场景自身支持的 `--auto` 或 `--quit-on-settle`。投放记录用 `just check replay <record>` 做 60 Hz 无窗口复跑。批量姿态试验用 `just play --headless --fixed-fps 60 -s res://playtests/duel_trials.gd`。失败后从同一命令入口复跑。
3. **取证、交审与复验**。交付前按[运行记录](../specs/pr.md#运行记录)选择证据，需要媒体时转[录制验收证据](recording.md#录制验收证据)。按[验证与评审](../specs/subagents.md#验证与评审)记录自动验证和人工体验，附实际执行的候选 SHA 或 `git write-tree`。浏览器能打开不等于人工体验通过，构图与手感必须由验收人在同版本试玩后单列结论。同版独立评审或人工退回后从同一入口重跑并复验，缺少应有证据时暂停交审并回报受阻。

## 最短可复跑示例与后续场景接入

1. **干净检出到复验**：依次运行 `just init`、`just import`、`just check unit`，再运行 `just preview` 并在浏览器打开 `?case=smoke`。单测退出码应为 0。独立人工验收人在浏览器确认冒烟场景可推进。投放记录另用 `just check replay <record>` 复跑。
2. **接入后续场景**。在 `game/playtests/` 新建场景，并登记到 `PreviewCatalog` 后，即可从 `just preview` 的目录或 `?case=` 打开。架构改动还要运行 `just check architecture`。

## 按变更运行检查

1. **选定基准**。本地先暂存完整候选。核对 PR 或 CI 时先按[选查方式](../specs/check-radius.md#选查方式)取得对应的基准提交。部分暂存时，在内容与待交付候选一致的检出上运行检查。
2. **预览检查**。按需用[选查方式](../specs/check-radius.md#选查方式)中的命令预览命中的检查和路径，调整匹配规则后重新预览。
3. **执行检查**。按命中的检查准备项目资源和缓存，再按[选查方式](../specs/check-radius.md#选查方式)运行 `just check affected` 并记录结果。

## 已知风险与待验用例

下列玩法与集成风险对应后续工单，当前骨架未实现对应玩法，统一标记为「待验」。后续交付对应工单时须从实际入口补齐可执行用例与证据。

| 风险项 | 对应工单 | 状态 | 验证入口与操作 | 责任人 | 证据位置 |
| --- | --- | --- | --- | --- | --- |
| 隐藏信息（半盲选与信息隔离） | `#5`、`#6` | 待验 | `just check unit` 与桌面选物 Playtest 核对未公开的牌面或配置信息不提前泄露 | 玩法实现者与独立评审人 | `game/reports/` 与 PR 运行记录 |
| 固定步（物理步长与无窗口回放一致） | `#9` | 待验 | 同一场景与固定种子对比 `just check unit` 与 `just check replay` 轨迹 | 物理实现者与独立评审人 | `game/reports/physics_replay/` 与单测报告 |
| 碰板误报（边界碰撞与出界判定） | `#4`、`#9`、`#10` | 待验 | 边界贴边投放与高速碰撞回归单测，并在 `just preview` 的 `?case=physics_lab` 核对 | 物理实现者与独立评审人 | PR 运行记录与单测报告 |
| 同格（同格落点与边界归属） | `#4`、`#10` | 待验 | 同格落点判定与边界归属单测，并用 `just preview` 打开 `?case=physics_lab&preset=same_cell` 实机核对 | 规则实现者与独立评审人 | `game/reports/` 与单测报告 |
| 跨局残留（局间状态与节点清理） | `#5`、`#8` | 待验 | 入口连续对局两场，用 `just play` 或 `just preview` 的 `?case=duel_main` 核对重置状态 | 系统实现者与独立评审人 | PR 运行记录 |
| 资源错位（多部件锚点、缩放与标尺） | `#3`、`#10`、`#11` | 待验 | `just check blender`、`just check unit` 与 `just preview` 的 `?case=items` 同视角对比 | 资产与场景实现者及人工验收人 | PR 运行记录与前后对比图 |
