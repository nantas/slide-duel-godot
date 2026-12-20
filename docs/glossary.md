# 工程词汇表

这里维护 Godot 骨架的工程术语和对应入口。派生游戏的玩法术语和规则记录在 [CONTEXT.md](../CONTEXT.md)。

| 术语 | 含义 |
| --- | --- |
| 入口场景（Main Scene） | Godot 启动时加载的场景。当前入口是 [`game/scenes/main.tscn`](../game/scenes/main.tscn)。 |
| 输入映射（InputMap） | Godot 将键盘、鼠标或手柄事件绑定到具名动作的机制。 |
| 体验测试（Playtest） | 用于人工验证玩法、视觉表现或操作手感的独立场景。放在 `game/playtests/`，由 PreviewShell 挂到统一 Web 预览，运行 `just preview` 后用 `?case=` 打开。 |
| 烟雾测试（Smoke Test） | 验证关键入口能否工作的最小测试。骨架的测试会加载并实例化入口场景。[测试脚本](../game/tests/unit/main_test.gd) |
| 五层单向依赖 | 工程代码从 `game/shared/` 第 0 层到 `game/{scenes,playtests,tools}/` 第 4 层组织，依赖只能从高层指向低层。[ADR 0001](adr/0001-unidirectional-layer-dependencies.md) |
| DuelLevel | 正式对局的关卡场景和装配脚本，位于 `game/levels/duel/duel_level.tscn` 与 `duel_level.gd`。 |
| DuelModelRig | 绑定物品模型部件、刚体和碰撞形状的关卡支持脚本，位于 `game/levels/duel/duel_model_rig.gd`。 |
| CatalogStore | 读取并校验共享物品目录的存储抽象，属于第 1 层，供物理和工具逻辑复用。 |
