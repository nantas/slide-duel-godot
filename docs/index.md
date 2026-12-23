# 工程文档索引

`docs/` 记录 Godot 工程当前的架构和实现设计。上手、运行和日常命令见 [README](../README.md) 与 [开发工作流](../WORKFLOW.md)。

## 当前架构

- [产品与设计](../PRODUCT.md)说明竖屏操作目标，以及 [DESIGN.md](../DESIGN.md) 和 Godot 界面组件之间的对应关系。

- [双轨回合与投放记录](duel-round.md)说明桌面拖选、朝向预设与倒计时投放、Jolt 判停、跨场记录和十三件逐件复跑。[入口场景](../game/scenes/main.tscn) · [入口脚本](../game/scenes/main.gd)
- [多刚体与机械约束](mechanical-constraints.md)说明物理目录 Schema v2、对标 Roblox 的 13 类机械约束混合求解、双附件帧与五桶同对冲突校验、关节可视件及单物体验证入口。[单测脚本](../game/tests/unit/duel_constraints_test.gd)
- [Web 预览](../game/scenes/preview_shell.gd)把正式对局和 Playtest 挂到同一入口。运行 `just preview` 后，用 `?case=` 在浏览器直达用例。统一验证流程见 [verify-slide-duel](../.agents/skills/verify-slide-duel/SKILL.md)。
- [正式对局关卡](../game/levels/duel/duel_level.tscn)、[关卡脚本](../game/levels/duel/duel_level.gd)、[模型刚体接缝](../game/levels/duel/duel_model_rig.gd)负责对局场景和物品模型的装配。
- [对局类型](../game/systems/duel/duel_types.gd)定义跨入口复用的对局状态和结果数据。
- gdUnit4 入口测试从项目设置加载场景，验证双指操作、两场连打和返回菜单后的记录。[单测脚本](../game/tests/unit/main_test.gd)
- [原型占位块](../scripts/blender/prototype_block.py)由 Blender 导出为 glTF，Godot 导入为 `Node3D` 根节点和 `base`、`top_cap` 两个 `MeshInstance3D` 子节点。[单测脚本](../game/tests/unit/prototype_block_test.gd)、[资产规范](../specs/assets.md#3d-模型blender-bpy)
- [对决物品与竖屏展示](duel-assets.md)说明十三件正式物品的模型恢复、姿态目录、材质音色和十个 HUD 画面的核对方法。
- [物理校准签核记录](physics-signoff.md)记录[物理目录](../game/entities/items/physics_catalog.json)的逐件人工确认状态、分层指纹与失效追踪，配合[物品物理调优与固化](../workflows/physics-tuning.md)维护。

[工程词汇表](glossary.md) · [项目上下文](../CONTEXT.md) · [架构决策](adr/)

- [ADR 0001 五层单向依赖](adr/0001-unidirectional-layer-dependencies.md)
- [ADR 0002 JSON 物理目录与分层指纹](adr/0002-json-physics-catalog-and-layered-fingerprints.md)
- [ADR 0003 独立 World3D 与零容差二进制回放](adr/0003-isolated-world3d-zero-tolerance-binary-replay.md)
- [ADR 0004 关卡场景与模型刚体接缝](adr/0004-level-scenes-and-model-rig-binding.md)
- [ADR 0005 混合机械约束引擎](adr/0005-hybrid-mechanical-constraint-engine.md)

## 设计与预演

- [物品的前进方式与造型](duel-assets.md#物品的前进方式与造型)列出 13 件基础物品的摆法、触地部位和双向选手的距离对照方法。
- [十三件基础玩具与两件多部件样品](toy-art-study.md)记录造型调整、换机复现、影像对照与待验项目。[Kenney Food Kit 技法拆解](kenney-food-kit.md)说明截面、色带与法线的测量方法和项目用法。

- [首局开场演出设计](duel-opening.md)说明固定六件热身、贴地跟拍、停稳读尺、桌面交权和开发调镜。[试镜样片与复核步骤](../experimental/duel-opening.md)

## 文档写法

- 先写当前入口与模块职责，再写依赖、关键流程和约束。代码或配置细节链接到对应文件。
- 使用 [工程词汇表](glossary.md) 和 [项目上下文](../CONTEXT.md) 中的术语。需要解释工程选择及其依据时，在 `docs/adr/` 记录决策。
- 新增功能文档时记录当前行为和验证入口，并将文档链接加入此索引。
- 工程文档遵循[文风](../specs/writing/style.md)和[标点与符号](../specs/writing/punctuation.md)。
