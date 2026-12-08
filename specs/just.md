# Just 命令规范

`just` 显示总览。`just help <分组> <命令>` 显示帮助，也接受顶层命令。接收透传参数的入口保持调用者给出的顺序和边界。[开发工作流](../WORKFLOW.md)

## 命令分组

- `assets` 负责有独立资产仓时的原件同步、锁切换和导入，以及把 Sculta 原型模型编译为 glTF。同步命令读取本地资产仓的 Git 对象。[资产规范](assets.md#同步交付包)、[原型 3D 占位模型](assets.md#原型-3d-占位模型sculta)
- `check` 负责项目检查。`just check assets` 在项目有资产锁时校验原件，`just check sculta` 校验 Sculta 源文件，`just check unit-review` 输出固定版本的单测差异。
- `lab` 负责 Playtest、有窗口的单测和验收媒体对比。`wt` 负责创建、查询及安全移除检出。

## 帮助格式

配方的单行注释或 `[doc("...")]` 提供中文摘要。用 `[metadata("usage", "<name> [branch]")]` 声明位置参数签名，用 `argument`、`option` 和 `example` 分别提供参数、选项和示例。每条 `argument` 和 `option` 含标签及说明，`example` 的说明可省略。每个配方最多一条 `usage`。

公开配方的 `-h` 和 `--help` 与 `just help <路径>` 一致，帮助直接退出，省去初始化与 Godot 启动。分组总览使用 `just <分组>` 或 `just help <分组>`。错误指向对应分组的帮助。

## 运行输出

帮助说明用途和参数，错误说明失败的输入或缺少的条件，能恢复时给出对应命令。要求协作方引用的程序输出保留原样。

## 排除范围

游戏界面、日志和 Playtest 文案按 Godot 工程术语书写。[标点与符号](writing/punctuation.md#适用范围)
