# 重力对决 · Godot

在两条滑道上用日常物品比拼最终停点，先赢三轮获胜。本仓使用 Godot 4.8 和 Jolt。玩家流程见[对局说明](docs/duel-round.md)，界面沿用 Three.js 版的[设计文档](DESIGN.md)。

## 上手开发

### 环境准备

1. 安装 Godot 4.8、`just` 1.58+、Git、Bash 和 Python 3.9+。格式检查和提交校验还需要 `gdscript-formatter` 和 `cog`，导出 3D 模型需要 Blender 5.3.1。`blender` 不是该版本时，用 `BLENDER_BIN` 指定可执行文件。Web 预览还需要同版本的 Godot Web 导出模板。
2. 在仓库根目录运行 `just init`，检查工具并启用 Git hooks。
3. 运行 `just import` 建立本地资源和脚本类缓存，或用 Godot 编辑器打开 [game/project.godot](game/project.godot)。

### 单元测试

运行 `just check unit` 执行无窗口单测。骨架包含一条入口场景烟雾测试。有显示环境时，可以用 `bash scripts/run-gdunit.sh window` 运行有窗口的单测。

### 开发检查

- `just check affected` 根据 Git 暂存区的改动运行相关检查。
- `just check architecture` 校验五层单向依赖、场景边界、类名和资源路径门禁。
- `just check blender` 校验 Blender 碰撞体与产物清单。
- `just check all` 运行 Blender 模型校验、格式检查、lint、Markdown 正文标点、架构、Python 工具回归和 Godot 单测。

全部 3D 模型以 `scripts/blender/<id>.py` 的 bpy 代码为唯一真源。`just assets blender <id>` 用 Blender 5.3.1 导出单件，`just assets blender-all` 全量导出，`just check blender` 无需 Blender 即可校验清单与 GLB。流程见[3D 模型建模](workflows/blender-models.md)。

用 `just assets preview mug` 查看单件五视图，或按[Blender 预演工作流](workflows/blender-preview.md)拍摄热身和同轨迹双机位对照。预演需要 Blender 5.3.1、FFmpeg 和 ffprobe，产物写到仓库外。

更多开发命令、worktree 和 CI 用法见 [开发工作流](WORKFLOW.md)。

### Pi 开发模式

在本仓的 Pi 会话单独发送 `/skill:lead` 即可开启。当前会话负责沟通、派发和验收。在 Herdr Core 中，调研、实现和检查可由子 Agent 异步执行。说「我去睡了」进入半托管，说「全托管」切换至全托管，说「我回来了」恢复交流。[lead](.agents/skills/lead/SKILL.md) · [子 Agent 协作规范](specs/subagents.md)

## 运行游戏

在仓库根目录运行 `just play`，或用 Godot 编辑器打开 `game/project.godot` 并按 F5。默认显示[对局菜单](game/scenes/main.tscn)。按 F1 可以打开或收起开发导航，运行 `just play -- --case=hub` 可直接进入测试目录。全部模型、贴图、艺术字、字体与音乐随工程提供，详见[物品和素材说明](docs/duel-assets.md)。

## 体验测试（Playtest）

查看[基础玩具与多部件样品的造型记录](docs/toy-art-study.md)复现摄影棚、正式开场和 Blender 转台，或阅读 [Kenney Food Kit 技法拆解](docs/kenney-food-kit.md)。

统一 Web 预览由 [PreviewShell](game/scenes/preview_shell.gd) 挂载。运行 `just preview` 后，在网址中用 `case` 选择 `duel_main`、`physics_lab`、`toy_studio`、`items`、`items_tall`、`duel_showcase`、`smoke`。其中 `physics_lab` 支持 9 个 `preset` 值：`nunchaku`、`hotdog`、`rope_limit`、`joint_dof`、`jointed`、`overtake`、`wall_rebound`、`same_cell`、`catalog`。

[玩具摄影棚](game/playtests/toy_studio.tscn) 的入口为 `?case=toy_studio`。拖动转台或点「自动转动」查看玩具。按 `1` 到 `4` 切换转台、合照、选物尺寸和试滑，点「换组」或按 `N` 浏览五组基础玩具和一组多部件样品。按 `A`、`S`、`D` 选择当前组从左到右的物品。`T` 切换自动转动，`R` 复位或按相同初态再滑一次。`P`、`M`、`B` 分别切换分辨率、材质和背景。材质键在「渐变色带」「原材质」「纯色柔光」间循环。选择 `?case=toy_studio&mode=group&material=plain` 可直接观察同一组模型关闭色带后的效果。用 `?case=toy_studio&mode=slide&item=plunger` 看搋子绕长轴侧滚，用 `?case=toy_studio&mode=group&item=hotdog` 查看热狗和双截棍，或加上 `pixel=1&material=original&bg=dark` 复现粗像素、原材质和暗背景。

统一预览还支持 `mode=single` 与 `item` 直达单物体验证及 13 类机械约束原型（如 `?case=physics_lab&mode=single&item=proto_spring`），`review` 指定物品审阅队列，`compare` 指定基线对比，`tall` 切换长屏参数，`seed` 固定随机种子。常用查询参数为 `case`、`preset`、`mode`、`item`、`review`、`compare`、`tall`、`seed`。例如 `?case=physics_lab&preset=nunchaku`、`?case=physics_lab&mode=single&item=proto_spring` 和 `?case=physics_lab&review=hotdog&compare=baseline`。

物理实验室、物品图鉴和音效板的验证方法见 [verify-slide-duel 验证技能](.agents/skills/verify-slide-duel/SKILL.md)。投放记录的机械复跑用 `just check replay <record>`。批量姿态试验用 `just play --headless --fixed-fps 60 -s res://playtests/duel_trials.gd`。浏览器里能打开不等于人工体验通过，构图、观感与手感仍须验收人在同版本确认。

工程术语和实现说明见 [文档索引](docs/index.md)。
