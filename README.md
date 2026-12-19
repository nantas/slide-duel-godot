# 重力对决 · Godot

在两条滑道上用日常物品比拼最终停点，先赢三轮获胜。本仓使用 Godot 4.8 和 Jolt。玩家流程见[对局说明](docs/duel-round.md)，界面沿用 Three.js 版的[设计文档](DESIGN.md)。

## 上手开发

### 环境准备

1. 安装 Godot 4.8、`just` 1.58+、Git、Bash 和 Python 3.9+。格式检查和提交校验还需要 `gdscript-formatter` 和 `cog`，原型 3D 建模需要 `sculta` 0.4.6+（npm 包 `sculta-3d`）。Sculta 不在 `PATH` 时，用 `SCULTA_BIN` 指定可执行文件。Web 预览还需要同版本的 Godot Web 导出模板。
2. 在仓库根目录运行 `just init`，检查工具并启用 Git hooks。
3. 运行 `just import` 建立本地资源和脚本类缓存，或用 Godot 编辑器打开 [game/project.godot](game/project.godot)。

### 单元测试

运行 `just check unit` 执行无窗口单测。骨架包含一条入口场景烟雾测试。有显示环境时，可以用 `bash scripts/run-gdunit.sh window` 运行有窗口的单测。

### 开发检查

- `just check affected` 根据 Git 暂存区的改动运行相关检查。
- `just check all` 运行素材校验、Sculta 源文件校验、格式检查、lint、Markdown 正文标点、Python 工具回归和 Godot 单测。

原型阶段的 3D 占位模型用 Sculta 编写。`just assets sculta <源文件>` 把 `.sculta` 编译为 `.glb`，`just check sculta` 校验全部源文件。流程见[原型 3D 建模](workflows/prototype-3d.md)。

拆分资产仓的项目用 `just assets` 查看恢复、切换与校验命令。更多开发命令、worktree 和 CI 用法见 [开发工作流](WORKFLOW.md)。

### Pi 开发模式

在本仓的 Pi 会话单独发送 `/skill:lead` 即可开启。当前会话负责沟通、派发和验收。在 Herdr Core 中，调研、实现和检查可由子 Agent 异步执行。说「我去睡了」进入半托管，说「全托管」切换至全托管，说「我回来了」恢复交流。[lead](.agents/skills/lead/SKILL.md) · [子 Agent 协作规范](specs/subagents.md)

## 运行游戏

在仓库根目录运行 `just play`，或用 Godot 编辑器打开 `game/project.godot` 并按 F5。默认显示[对局菜单](game/scenes/main.tscn)。按 F1 可以打开或收起开发导航，运行 `just play -- --case=hub` 可直接进入测试目录。完整美术与音频需要按[物品和素材说明](docs/duel-assets.md)恢复本地资源。

## 体验测试（Playtest）

把专项体验场景放在 [game/playtests/](game/playtests/)，由 [PreviewShell](game/scenes/preview_shell.gd) 挂到统一 Web 预览。仓库内置可复跑样例 [smoke_playtest.tscn](game/playtests/smoke_playtest.tscn)。在仓库根目录运行 `just preview`，用浏览器打开命令打印的本机或局域网地址：

- 冒烟场景：`?case=smoke`。
- 默认进入正式对局，也可指定 `?case=duel_main`。测试目录为 `?case=hub`。
- 物理实验室：`?case=physics_lab`，双截棍预设为 `?case=physics_lab&preset=nunchaku`。
- 物品图鉴：`?case=items`，全面屏为 `?case=items_tall`。

投放记录的机械复跑用 `just check replay <record>`。批量姿态试验用 `just play --headless --fixed-fps 60 -s res://playtests/duel_trials.gd`。浏览器里能打开不等于人工体验通过，构图、观感与手感仍须验收人在同版本确认。

工程术语和实现说明见 [文档索引](docs/index.md)。
