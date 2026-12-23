# AGENTS.md

本仓库是可用于启动新游戏的 Godot 4.8 骨架。项目默认使用中文协作。

## 快速上手

### 入口

- [Godot 工程](game/project.godot) · [入口场景](game/scenes/main.tscn)
- [项目简介](README.md) · [工程文档索引](docs/index.md)
- [开发命令入口](justfile) · [开发工作流](WORKFLOW.md)
- [子 Agent 协作规范](specs/subagents.md) · [3D 模型建模](workflows/blender-models.md)

### 常用命令

在仓库根目录运行。

| 命令 | 用途 |
| --- | --- |
| `just init` | 首次检出后检查工具并启用 Git hooks。 |
| `just import` | 建立 Godot 资源和脚本类缓存。 |
| `just play` | 启动游戏并加载入口场景。 |
| `just preview` | 导出 Web，并在本机与局域网打开统一预览。 |
| `just check unit` | 无窗口运行单测。 |
| `just check architecture` | 校验五维架构门禁。 |
| `just check blender` | 校验 Blender 碰撞体与产物清单。 |
| `just check replay <record>` | 以 60 Hz 无窗口复跑投放记录。 |
| `just check calibration` | 无头采集全部或指定物品的 §9 物理分布指标。 |
| `just check solidify <子命令>` | 分析调参影响面（`impact`）、固化草稿（`solidify`）、登记签核（`signoff`）或刷新失效状态（`status`）。 |
| `just assets blender <ID>` | 用 Blender 5.3.1 从 bpy 真源导出单个模型，门禁通过后写入。`just assets blender-all` 全量导出。 |
| `just check blender [ID]` | 无需 Blender，校验模型清单与 GLB。 |
| `just check affected` | 按暂存改动运行受影响的检查。加 `--dry-run` 可预览。 |

运行 `just` 查看命令列表，用 `just help <分组> <命令>` 查看用法。

## 技术栈

- Godot 4.8、静态类型 GDScript、`gl_compatibility` 渲染、Jolt 3D 物理、gdUnit4 6.0.0。
- 设计视口为 1280×720，入口场景按屏幕缩放配置窗口。
- `just` 1.58+ 统一开发命令，仓库级脚本使用 Bash 和 Python 3。
- `gdscript-formatter` 用于格式检查和 lint，Cocogitto（`cog`）用于校验提交消息。
- 全部 3D 模型以 `scripts/blender/` 的 bpy 代码为唯一真源，由 Blender 5.3.1 导出为 glTF。`blender` 不是该版本时，用 `BLENDER_BIN` 指定可执行文件。

## 目录结构

```text
.
├── .agents/skills/lead/        # Pi 开发模式
├── .agents/skills/verify-slide-duel/ # 统一 Web 预览与无头验证技能
├── .githooks/                 # 提交前检查和提交消息校验
├── .pi/agents/                # 子 Agent 角色
├── .pi/decisions/             # decide 校准预筛预设
├── docs/                      # 工程文档、词汇表和架构决策
├── experimental/              # 试验流程
├── game/                      # Godot 工程
│   ├── addons/                # 第三方插件
│   ├── assets/                # 正式美术、音频和特效资源
│   ├── entities/              # 实体场景、脚本、配置和占位资源
│   ├── levels/                # 关卡及其专用资源
│   │   └── duel/              # 正式对局关卡与模型刚体接缝
│   ├── playtests/             # 体验验证和调参场景
│   ├── scenes/                # 启动及入口场景
│   ├── shared/                # 跨功能复用的代码和资源
│   ├── systems/               # 跨实体的游戏系统
│   │   ├── presentation/      # 表现系统
│   │   └── audio/             # 音频系统
│   ├── tests/unit/            # Godot 单元测试
│   └── tools/                 # 由 Godot 运行的开发工具
├── just/                      # Just 分组配方和命令帮助
├── scripts/                   # 仓库级开发工具
├── specs/                     # 编码、资产、检查范围和交付规范
├── workflows/                 # 开发、验证、协作与交付步骤
└── check-radius.json          # 变更路径与检查命令的映射
```

## 工作流程

修改前先读 [开发工作流](WORKFLOW.md)。核心行为按单测规范验证，视觉表现和操作手感通过 Playtest 验收。早期体验、造型或手感迭代先按[快速人审与交付门禁分档](workflows/checks.md#快速人审与交付门禁分档)走快速人审，由 Agent 运行 `just preview` 并提供浏览器链接供体验。收到「验证通过」等明确反馈后，当回合按[快速人审后的交付](workflows/checks.md#快速人审后的交付)继续检查、评审和已获授权的 PR 交付。调整物品物理参数、共享材质或固化草稿时，按[物品物理调优与固化](workflows/physics-tuning.md)执行。新增或修改 3D 模型与贴图时，先读 [3D 模型建模](workflows/blender-models.md)与 [3D 建模与贴图派发路由](specs/subagents.md#3d-建模与贴图派发路由)，按路由显式指定 HC 角色、模型与思考档位并遵守视觉路由红线。

产出多张实机截图或游玩录屏、做同机位前后视觉对比、大 diff 交审或拟写 PR 前，默认优先调用 `decide` 工具做校准预筛：实机截图与录屏体检用 `.pi/decisions/slide-duel-capture-health.json`（`slide-duel-capture-health@1`）或内置 `game.video-health@1`，同机位客观缺陷前后对照用 `game.ab-regression@1`（`op: "compare"`），大 diff 与候选文件排序用 `code.diff-fastpass@1`、`code.file-rerank@1`（`op: "rank"`），PR 草稿清单核查用 `.pi/decisions/slide-duel-pr-audit.json`（`slide-duel-pr-audit@1`）。详见[前置预筛](workflows/checks.md#前置预筛decide)。`decide` 仅作校准预筛与排序辅助，不得替代 Godot 确定性测试、机械门禁、独立冷审或人工构图与手感验收；子代理仅调用 `check`、`compare`、`rank`，不得自行调用 `op: "outcome"`。

用户说「同步 DWBonk 的设计」时，按[同步流程](experimental/sync-dwbonk.md)和[审核提示词](.pi/prompts/sync-dwbonk.md)执行，先同步 `main`，再审查并适配能在骨架复用的改动。

## 协作规则

Harness 按[书写规范](specs/authoring.md)分层。正文遵循[文风](specs/writing/style.md)和[标点与符号](specs/writing/punctuation.md)。[操作授权](specs/authorization.md)、[远端评论](specs/comments.md)和[汇报规范](specs/reporting.md)分别定义各自的记录要求。

委派任务时，先读[子 Agent 协作规范](specs/subagents.md)选择角色、模型路由、交接与评审，3D 建模与贴图任务遵守 [3D 建模与贴图派发路由](specs/subagents.md#3d-建模与贴图派发路由)。工单使用 GitHub Issues，标题与正文默认用中文。[工单规范](specs/tickets.md)

### 编辑与创建

- 修改 GDScript 或新增场景前阅读 [编码规范](specs/coding.md)。编辑场景前读取现有节点和脚本。场景及其同名脚本放在同一目录。
- 编写、修改或评审单测时遵守 [单元测试规范](specs/coding.md#单元测试)。
- 涉及美术、音频或占位资源时先读[资产规范](specs/assets.md)。编写或修改 3D 模型与贴图时，先读 [3D 模型](specs/assets.md#3d-模型blender-bpy)、[3D 模型建模](workflows/blender-models.md)和 [3D 建模与贴图派发路由](specs/subagents.md#3d-建模与贴图派发路由)。修改检查映射时遵循 [检查影响范围配置规范](specs/check-radius.md)。
- 保留 `specs/` 的目录结构。删除文件、大规模移动或覆盖、新增目录体系、批量重构、安装 Godot 插件和修改 `game/project.godot` 或 `game/.godot/` 前先确认。

### 搜索

- **工程术语和功能行为**。从 [工程文档索引](docs/index.md)、[工程词汇表](docs/glossary.md) 和 [项目上下文](CONTEXT.md) 定位术语和入口。涉及工程选择时查相关 [架构决策](docs/adr/)。
- **代码和场景**。从 `game/scenes/` 的入口沿场景引用和脚本查找。跨实体行为从 `game/systems/` 查找，再核对 `game/tests/unit/` 的断言。
- **开发命令和规范**。从 [WORKFLOW.md](WORKFLOW.md) 查用法，从 `justfile` 和 `just/` 查实现，从 `specs/` 查约定。
- **Godot API**。优先查本地 `~/docs/godot-docs/`。涉及引擎内部行为时查 `~/src/godot@godotengine/`。

### 防复发规则与强制执行

| 规则 | 强制执行 |
| --- | --- |
| 无窗口单测与脚本验证统一走 `just check unit`、`just import`、`just play --headless -s <脚本>`；禁止在非交互 shell 中传 `-d` / `--debug`，禁止在 `just check unit` 中传 `--quit` / `--quit-after` | `scripts/run-godot.sh` 拦截非 TTY `-d` / `--debug`；`scripts/run-gdunit.sh` 拒绝 `-d` / `--debug` / `--quit` / `--quit-after`；`scripts/tests/run_godot_test.py` 和 `scripts/tests/run_gdunit_test.py` 回归；`check-radius.json` 使相关改动触发检查 |
| 禁止传 `--log-file /dev/null`（或 `/dev/*` 设备路径），需要单独日志时传普通临时文件路径或省略 `--log-file` | `scripts/run-godot.sh` 启动前拦截；`scripts/tests/run_godot_test.py` 回归 |
| `game/` 下新增或恢复的 `.woff2` 字体必须带 `importer="keep"` 的同名 `.woff2.import`，导入前自动拦截 | `scripts/run-godot.sh` 在 `--import` 前门禁；`scripts/tests/run_godot_test.py` 回归 |

### 提交

暂存改动后运行 `just check affected`。直接交付且合入时已满足结案条件、关闭已获授权的 Issue，在提交或 PR 中逐行填写 `Closes #N`。其他工单按[结案复核](workflows/closeout.md)处理。经用户授权后执行提交、推送、发布工单或修改远程状态。PR 人工验收（G6）通过后，由 Agent 直接将草稿 PR 转为正式（Ready）并交用户自行合并；禁止 Agent 替用户合并 PR。[提交规范](specs/commit.md) · [PR 提交规范](specs/pr.md) · [授权规范](specs/authorization.md#研发-pr-合入授权)

### 本地产物

Godot 的 `.godot/` 缓存保留在本机。提交工程脚本时保留对应的 `.uid` 文件，以维持资源身份。
