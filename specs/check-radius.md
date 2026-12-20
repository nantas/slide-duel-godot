# 检查影响范围配置规范

在 `check-radius.json` 中维护 Just 检查命令和变更路径的映射。[配置文件](../check-radius.json)

## 书写格式

- 顶层是规则数组。每条规则先写 `checks`，再写 `files`，两者都是非空数组。
- 使用两个空格缩进。每个数组项单独占一行，只有一项时也换行。
- `checks` 按完整命令排序，`files` 按完整路径或 glob 排序。两者都使用区分大小写的字典序升序。

## 检查命令

`checks` 的每一项都是以 `just` 开头的完整命令，可带参数。命令按规则的排列顺序执行，拆分后参数相同的命令只执行一次。含空格的参数可用引号括起来。

| `checks` | 执行内容 |
| --- | --- |
| `just check assets` | 有资产锁时核对已落地的原件。 |
| `just check sculta` | 按[资产规范](assets.md#原型-3d-占位模型sculta)的门禁校验 `game/` 下的全部 `.sculta` 源文件。 |
| `just check fmt` | 检查 GDScript 格式和声明顺序。 |
| `just check architecture` | 校验五层单向依赖与相关架构门禁。 |
| `just check blender` | 校验 Blender 碰撞体与产物清单。 |
| `just check lint` | 检查 GDScript 代码风格。 |
| `just check punctuation` | 检查 Git 跟踪的 Markdown 正文标点。 |
| `just check scripts` | 运行 Python 工具回归测试。 |
| `just check unit` | 运行 `game/tests/unit/` 下的全部 gdUnit4 套件。 |

## 文件匹配

`files` 使用相对于仓库根目录的正斜杠路径。可以写完整文件路径，也可以写类似 `rg -g` 的 glob。`*` 匹配单层路径中的任意字符，`**/` 匹配零层或多层目录。`game/**/*.gd` 因此同时匹配 `game/main.gd` 和 `game/entities/player/player.gd`。末尾的 `/` 也表示递归目录匹配，`game/assets/` 等同于 `game/assets/**`。

以 `!` 开头的 glob 从同一规则的匹配结果中排除路径。每条规则至少要有一个包含模式。

```json
[
  {
    "checks": [
      "just check fmt",
      "just check lint"
    ],
    "files": [
      "!game/.godot/**",
      "!game/addons/**",
      "game/**/*.gd"
    ]
  }
]
```

## 选查方式

- `just check affected` 默认按暂存路径选查，运行检查时读取工作区。加 `--dry-run` 预览命令与命中路径。
- 在 CI 中将 `GODOT_CHECK_BASE` 设为可解析的基准提交，选查该提交与 `HEAD` 间的路径。PR 可用实际目标分支与候选的共同祖先。分支推送可用推送前的提交。
- `just check pre-commit` 从暂存区读取选查映射和变更路径，省略 Godot 单测。使用 `--pre-commit` 时，`just check unit` 会显示显式跳过提示。标点读取暂存文件，格式与 lint 读取工作区。部分暂存时，用干净检出核对准备交付的版本。未匹配路径必须闭合检查映射，不能静默跳过。
- `just check all` 运行素材校验、Sculta 源文件校验、格式、lint、架构、Blender、标点、Python 回归及 Godot 单测。[检查与单测](../workflows/checks.md)
