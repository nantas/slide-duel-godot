# Godot Template

Godot Template 是新游戏项目的 Godot 4.7 骨架，包含入口场景、gdUnit4 单测和开发命令。

## 上手开发

### 环境准备

1. 安装 Godot 4.7、`just` 1.58+、Git、Bash 和 Python 3.9+。格式检查和提交校验还需要 `gdscript-formatter` 和 `cog`，原型 3D 建模需要 `sculta` 0.4.6+（npm 包 `sculta-3d`）。Sculta 不在 `PATH` 时，用 `SCULTA_BIN` 指定可执行文件。
2. 在仓库根目录运行 `just init`，检查工具并启用 Git hooks。
3. 运行 `just import` 建立本地资源和脚本类缓存，或用 Godot 编辑器打开 [game/project.godot](game/project.godot)。

### 单元测试

运行 `just check unit` 执行无窗口单测。骨架包含一条入口场景烟雾测试。有显示环境时，可以用 `just lab window` 运行有窗口的单测。

### 开发检查

- `just check affected` 根据 Git 暂存区的改动运行相关检查。
- `just check all` 运行素材校验、Sculta 源文件校验、格式检查、lint、Markdown 正文标点、Python 工具回归和 Godot 单测。

原型阶段的 3D 占位模型用 Sculta 编写。`just assets sculta <源文件>` 把 `.sculta` 编译为 `.glb`，`just check sculta` 校验全部源文件。流程见[原型 3D 建模](workflows/prototype-3d.md)。

拆分资产仓的项目用 `just assets` 查看恢复、切换与校验命令。验收媒体可用 `just lab compare` 合成对比，需安装 FFmpeg 和 ffprobe。更多开发命令、worktree 和 CI 用法见 [开发工作流](WORKFLOW.md)。

### Pi 开发模式

在本仓的 Pi 会话单独发送 `/skill:lead` 即可开启。当前会话负责沟通、派发和验收。在 Herdr Core 中，调研、实现和检查可由子 Agent 异步执行。说「我去睡了」进入半托管，说「全托管」切换至全托管，说「我回来了」恢复交流。[lead](.agents/skills/lead/SKILL.md) · [子 Agent 协作规范](specs/subagents.md)

## 运行游戏

在仓库根目录运行 `just play`，或用 Godot 编辑器打开 `game/project.godot` 并按 F5。派生项目可从 [入口场景](game/scenes/main.tscn) 接入菜单或关卡，并在 [项目上下文](CONTEXT.md) 记录玩法术语。

## 体验测试（Playtest）

把专项体验场景放在 [game/playtests/](game/playtests/)，命名为 `<场景名>_playtest.tscn`。仓库内置可复跑样例 [smoke_playtest.tscn](game/playtests/smoke_playtest.tscn)，首次上手可直接运行：

- 人工交互试玩：`just lab playtest smoke`（窗口内按 Space 或点击按钮推进状态，关闭窗口退出）。
- 隔离自动取证：`just lab capture smoke --seed 42`（在 `game/reports/playtests/` 下生成独立运行目录，记录版本、配置、输入、日志和真实渲染截图）。
- 校验证据目录：`just lab verify game/reports/playtests/smoke/<run_id>`（核对日志、PNG 有效性及候选版本一致性）。

用 `just lab` 查看全部命令帮助。自动取证通过不等于人工体验通过，构图、观感与手感须由验收人在同版本实机试玩后确认。

工程术语和实现说明见 [文档索引](docs/index.md)。
