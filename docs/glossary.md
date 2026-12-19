# 工程词汇表

这里维护 Godot 骨架的工程术语和对应入口。派生游戏的玩法术语和规则记录在 [CONTEXT.md](../CONTEXT.md)。

| 术语 | 含义 |
| --- | --- |
| 入口场景（Main Scene） | Godot 启动时加载的场景。当前入口是 [`game/scenes/main.tscn`](../game/scenes/main.tscn)。 |
| 输入映射（InputMap） | Godot 将键盘、鼠标或手柄事件绑定到具名动作的机制。 |
| 体验测试（Playtest） | 用于人工验证玩法、视觉表现或操作手感的独立场景。放在 `game/playtests/`，由 PreviewShell 挂到统一 Web 预览，运行 `just preview` 后用 `?case=` 打开。 |
| 烟雾测试（Smoke Test） | 验证关键入口能否工作的最小测试。骨架的测试会加载并实例化入口场景。[测试脚本](../game/tests/unit/main_test.gd) |
