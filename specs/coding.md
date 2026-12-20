# Godot 编码规范

- GDScript 使用静态类型。参数和返回值显式标注类型，局部变量类型明确时使用 `:=`。
- 使用 Tab 缩进（显示宽度 4）、UTF-8 和 LF 换行。函数间留两个空行，多行数组和字典保留尾逗号。使用 `just fmt` 应用代码格式。
- 文件、函数、变量使用 `snake_case`，类和节点使用 `PascalCase`，常量使用 `CONSTANT_CASE`，私有成员以 `_` 开头。
- 按信号、枚举、常量、导出变量、普通变量、`@onready`、方法组织脚本。
- 优先用清晰的命名、参数和代码逻辑表达意图，尽量不写注释。只有代码本身难以说明意图，或有特别重要的约束和提醒时，才用简短的中文注释说明原因。
- 同一场景及其脚本放在同一目录，使用相同的文件名。项目级常驻服务有实际需求时再登记 autoload。

## 目录

| 路径 | 用途 |
| --- | --- |
| `game/addons/` | 第三方 Godot 插件。 |
| `game/assets/` | 正式美术、音频和特效资源。 |
| `game/entities/` | 实体场景、脚本、配置和占位资源。 |
| `game/levels/` | 关卡场景及其专用资源。 |
| `game/playtests/` | 用于体验验证和所见即所得调参的场景。 |
| `game/scenes/` | 启动及入口场景。 |
| `game/shared/` | 跨功能复用的脚本、场景和通用资源。目录名统一为 `shared/`。 |
| `game/systems/` | 跨实体的游戏系统。 |
| `game/tests/unit/` | Godot 单元测试。 |
| `game/tools/` | 由 Godot 运行的开发工具。 |
| `scripts/` | 仓库级开发脚本，如检查、测试运行器和 worktree 管理。 |

可在 Playtest 中即时调节的手感数值、批量编辑的成长数值均可作为 `.tres` 配置在项目启动时加载。给实体提供与其资源规格一致的占位资源，支持关卡编辑、独立测试和正式资源加载失败时的回退。

## 性能测量

基线测量记录须包含基线 SHA、场景、机器、Godot 构建和采样设置，并附重复测量所得的波动。对比优化前后结果时，候选与基线使用相同的负载和测量方法。

## 单元测试

单测文件命名为 `<被测对象>_test.gd`，继承 `GdUnitTestSuite`。用 `just check unit` 无窗口运行单测。依赖窗口输入的用例在有显示环境时用 `bash scripts/run-gdunit.sh window` 验证。

### 覆盖范围

优先覆盖下列可独立验证的行为。

- **玩法核心逻辑**，如输入边界、计分、资源消耗和结算。
- **资产加载**，如项目自己的资源解析、加载和缺失资源的回退与恢复。
- **系统核心**，如生命周期、状态转换、计时和调用方依赖的信号，包括触发玩法结算的动画事件。
- **可独立验证的通用抽象**，如状态机、几何计算和方向投影。

视觉表现与体验反馈通过 Playtest 验收，包括动画观感、镜头构图、特效表现和操作手感。

### 按代码分层

工程采用五层单向依赖。第 0 层是 `game/shared/`，提供 `VisualPrimitives`、`PcmSynth` 等通用能力。第 1 层是 `game/entities/` 与 `game/systems/physics/`，包含 `DuelToolSupport`、`CatalogStore` 等实体和物理支持。第 2 层是 `game/systems/duel/` 与 `game/systems/ai/`，包含 `DuelTypes`、`DuelOpponentPersona` 等对局和 AI 规则。第 3 层是 `game/levels/` 与 `game/systems/{presentation,audio,input}/`，包含 `DuelLevel`、`DuelModelRig` 和表现、音频、输入系统。第 4 层是 `game/{scenes,playtests,tools}/`。

依赖只能从高层指向低层。实现与门禁见[ADR 0001 五层单向依赖](../docs/adr/0001-unidirectional-layer-dependencies.md)，用 `just check architecture` 校验。

各层单元测试覆盖要求如下。

- **`game/systems/`** 的系统核心代码需要单元测试，覆盖核心规则、状态转换、关键时序和调用方依赖的信号。
- **`game/entities/`** 中，抽象父类节点的核心功能按需编写单元测试。
- **`game/shared/`** 中被核心系统广泛复用的底层代码需要单元测试。

### 断言要求

用 `auto_free()` 登记测试创建的场景实例。使用最小节点、临时规格和合成数据验证输入边界、结果、可观察的状态变化，以及信号的载荷与次数。信号顺序影响调用方时也要验证。

### 运行与诊断

- 新检出如需单独建立脚本类和资源缓存，运行 `just import`。`just check unit` 在启动 gdUnit4 前也会导入项目资源。
- 用 `just check unit [SUITE]` 无窗口运行全部或指定套件。`SUITE` 接受 `game/` 下的目录或文件。测试报告在 `game/reports/`。有显示环境时，可用 `bash scripts/run-gdunit.sh window [SUITE]` 运行有窗口的单测。参数见 `just help check unit`。
- 日志可能混入同一检出中其他 Godot 进程的输出时，在独立检出或无其他 Godot 进程的检出上重跑失败的套件，保留终端输出及测试报告。macOS 上同一工程的多个 worktree 共享 `user://logs/godot.log`，避免从多个 worktree 并发运行 `just check unit`，以免干扰 `GodotGdErrorMonitor` 读取的日志。
- 需要无窗口跑一次性脚本时，用 `just play --headless -s <脚本>`，经 `scripts/run-godot.sh` 启动以套用崩溃防护。
