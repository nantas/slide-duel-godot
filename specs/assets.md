# 资产规范

- 正式美术、音频和特效资源放在 `game/assets/`。随实体维护的规格占位资源放在对应实体的 `placeholder/` 子目录。可复用的通用资源放在 `game/shared/`。
- 目录和文件使用 `snake_case`。文件名体现用途和对应对象，例如 `tex_unit_portrait.png`、`sfx_menu_confirm.ogg`。贴图可用 `_d`、`_n` 等后缀标记用途。
- 资源按用途分组，可使用 `textures/`、`models/`、`materials/`、`audio/` 或 `vfx/` 等子目录。工程自有资源提交原件和适用的导入设置。Godot 的 `.godot/` 保持在本机。
- 像素风 2D 资源可使用最近邻过滤（nearest），以符合项目的视觉约定。实体占位资源应提供与正式资源一致的尺寸、朝向和动画约定，供美术制作、关卡编辑和测试使用。

- 全部游戏资产（模型、贴图、艺术字、字体与许可、音频）随本仓 Git 提交，检出后直接导入运行，不从外部仓库或资产锁恢复。

## 3D 模型（Blender bpy）

全部 3D 模型以 `scripts/blender/<id>.py` 中的语义 bpy 建模代码为唯一真源，用固定版本的 Blender 无界面导出为 glTF 2.0 二进制（`.glb`）后交给 Godot 导入。仓库不保存 `.blend` 文件，也不维护第二套建模流程。[3D 模型建模](../workflows/blender-models.md)

- **版本与工具边界**：导出固定使用 Blender 5.3.1，`blender` 命令不是该版本时用 `BLENDER_BIN` 指定可执行文件，版本不符时导出失败。Blender 只在开发时离线运行，游戏不链接该工具。
- **目录与命名**：bpy 源放在 `scripts/blender/`，文件名即模型 ID，用 `snake_case` 并体现用途。共享建模与导出工具在 `scripts/blender/_export_lib.py`。对局物品导出到 `game/assets/duel_local/models/`，可复用的通用模型导出到 `game/shared/models/`。随工程提交 bpy 源、`.glb` 和 `.glb.import`。
- **清单**：[模型清单](../game/assets/duel_assets.json) 的 `blender_models` 为每个模型登记 `kind`、bpy 源、GLB 路径、Blender 版本、许可、来源、SHA-256、整件尺寸与中心和部件契约。`assembly` 模型另登记刚体质量、碰撞体、初始间隙与视觉模板，`display` 模型逐件登记材质、尺寸与中心。
- **建模方式**：用 `box`、`revolve`、`loft`、`extrude2d`、`tube`、`cylinder` 等语义构件，配合倒角、平移旋转缩放和 Manifold 布尔运算描述造型，数值写成具名常量或截面表，不嵌入导出后的顶点数据。
- **坐标系**：bpy 源使用 Blender 的米制 Z-up 坐标，导出时按 `Blender (x, y, z) → Godot (x, z, -y)` 映射。热狗和双截棍的顶点表沿用 glTF 坐标，经 `to_blender` 转换。
- **部件与材质**：每个部件导出为 glTF 场景的同名顶层节点。`display` 部件的顶点烘焙到物品坐标系，节点无变换，单材质、单表面并带法线与 UV。材质为按名称复用的纯色 Principled BSDF，颜色按 sRGB 书写。GLB 不嵌入位图，贴图由 Godot 材质按名称绑定。
- **门禁**：导出时，Blender 端检查每个 `display` 部件为单个封闭流形、法线一致、体积为正、无退化面，且任意两个部件不重叠。`just check blender` 只用 Python 标准库复核 GLB：版本、许可、锚点、部件、材质、整件与逐件尺寸和中心、SHA-256；`display` 部件还须焊接后封闭、单壳、无退化三角形；`assembly` 模型核对层级变换、碰撞体对齐与初始间隙。校验未通过时不替换现有 GLB。
- **碰撞体**：`.glb` 不含碰撞形状。在 Godot 场景中挂载模型后，单独为实体配置 Jolt 碰撞体。
