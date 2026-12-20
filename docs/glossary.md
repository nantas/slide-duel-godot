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
| DuelJointVisual | 按右手正交基渲染链环、连杆、螺旋弹簧、扭转弹簧和锚点标记的关节可视组件，位于 `game/levels/duel/duel_joint_visual.gd`。 |
| CatalogStore | 读取并校验共享物品目录的存储抽象，属于第 1 层，供物理和工具逻辑复用。 |
| DuelConstraintSpec | 解析 13 类机械约束规格、右手正交双附件帧、五桶同对冲突校验与指纹元组的第 1 层规格类，位于 `game/systems/physics/duel_constraint_spec.gd`。[多刚体与机械约束](mechanical-constraints.md) |
| DuelJointBridge | 全仓唯一允许实例化 `*Joint3D` 的 Jolt 原生关节适配器，位于 `game/systems/physics/duel_joint_bridge.gd`。[ADR 0005](adr/0005-hybrid-mechanical-constraint-engine.md) |
| DuelConstraintSolver | 在 60 Hz 固定步执行软约束累积冲量、PGS 冲量求解、绞盘、限位反弹与残差停稳监控的求解器，位于 `game/systems/physics/duel_constraint_solver.gd`。 |
| DuelConstraintEngine | 管理每条赛道的约束生命周期、动态启停、免碰撞引用计数台账与约束事件的控制器，位于 `game/systems/physics/duel_constraint_engine.gd`。 |
