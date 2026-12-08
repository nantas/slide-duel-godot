# 原型 3D 建模

玩法原型需要 3D 占位模型时，按此流程用 Sculta 编写源文件、编译为 glTF 并接入 Godot 场景。正式模型由资产仓交付时转[升级素材](assets-upgrade.md)。

1. **编写源文件**。随实体维护的原型占位模型放在对应实体的 `placeholder/` 子目录，可复用的通用原型模型放在 `game/shared/models/`，文件名用 `snake_case` 并体现用途。首行写 `units("m")`，每个命名零件用 `z0=0` 或 `| on(<零件>)` 贴合，并接 `mat(...)` 与 `unwrap()`。用 `sculta spec` 查看语法。目录、坐标系和零件约定见[资产规范](../specs/assets.md#原型-3d-占位模型sculta)。
2. **编译并预览**。运行 `just assets sculta <源文件>`，在与源文件相同的目录生成 `.glb`。需要查看效果时加 `--preview <PNG>`，用 `--view`、`--size` 和 `--unit` 调整预览。预览图放在仓库外的临时目录。编译按[门禁](../specs/assets.md#原型-3d-占位模型sculta)判定，未通过时不写入 `.glb`，并打印 finding 代码和涉及的零件。按诊断修改源文件后重新编译。
3. **导入工程**。运行 `just import`，为新的 `.glb` 生成 `.glb.import`。把 `.sculta`、`.glb` 和 `.glb.import` 一起提交。
4. **挂载到场景**。在实体场景中实例化 `.glb`，按 `Sculta (x, y, z) → Godot (x, z, -y)` 核对尺寸和朝向。`.glb` 不含碰撞形状，在实体场景中为 `StaticBody3D`、`CharacterBody3D` 或 `RigidBody3D` 单独添加 Jolt 使用的 `CollisionShape3D`。
5. **验证**。模型被场景或单测加载时，暂存改动后运行 `just check affected`。交付前运行 `just check all`，其中 `just check sculta` 只读校验 `game/` 下的全部 `.sculta` 源文件，`just check unit` 运行模型加载的单测。修改源文件后先重新编译再运行检查。

模型加载失败或尺寸不符时，用 `just check sculta <路径>` 单独校验该文件，并用 `just assets sculta <源文件> --preview <PNG>` 查看渲染结果。
