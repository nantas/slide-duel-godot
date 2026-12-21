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

## Blender 离线预演

[预演工作流](../workflows/blender-preview.md)使用 Blender 5.3.1 的 EEVEE。每次预演在同一进程内装配场景、切换机位并连续出帧。输入模型须通过现有 GLB 校验。预演只读正式模型，简化场地、灯光和临时材质只用于出片。正式模型仍由 bpy 源导出。

### 镜头清单

单件审校直接指定模型 ID。组合场景用 `--shots` 指定 JSON 清单，帧号和轨号从 0 开始。位置采用 Blender 米制坐标，Z 向上。轨迹路径相对于清单所在目录。

| 字段 | 用法 |
| --- | --- |
| `scene`、`items` | `table` 用于桌面表演，`race` 按轨迹的 `ids` 顺序装配两件物品。每件的 `id` 对应模型清单 |
| `width`、`height`、`fps`、`frames` | 用偶数像素指定宽高，用正整数指定帧率和总帧数 |
| `board` | 按列列出要拼进分镜的帧号 |
| `views` | 填一或两个机位，`name` 唯一，以小写字母开头，可用小写字母、数字、下划线和连字符。保留一个机位即可单独出片 |
| `trajectory`、`clock` | 比赛共用一份双轨位姿和时钟。`release` 是开闸帧，之前保持第 0 步。`mode` 选 `opening` 时按[开场剪辑公式](../experimental/duel-opening.md#样片来源与时间换算)从 60 Hz 采样到 30 帧/秒，用清单的开闸帧和轨迹末步替换示例中的 25 和 459。选 `realtime` 时按源帧率与输出帧率换算至最近物理步。到达最后一步后保持停点 |

- **场景**。可用 `lighting` 指定环境色 `world`、采样数 `samples` 和灯光数组 `lights`。每盏灯包含 `type`、`at`、`aim`、`power`、`size` 和 `color`。
- **动作**。桌面物品用 `at` 指定位置，可设 `rotate` 和 `scale`。比赛物品直接使用源位姿，可用 `stripes` 添加旋转参考环。可选的 `readout` 用 `from` 指定读数首帧，`size` 和 `lift` 指定字号和抬高距离，单位为米。
- **机位**。每个机位的 `stages` 按 `from` 从 0 起严格递增。每段包含机位 `eye` 和注视点 `target`。垂直视野 `fov` 取大于 0 且小于 180 的角度。`blend` 为过渡帧数，省略或设为 0 时直接切换。动作与跟拍参数示例见[调整清单](../workflows/blender-preview.md#调整清单)。

### 轨迹与采样

轨迹 JSON 包含按轨号排列的模型 `ids`、源采样频率 `fps` 和逐步位姿 `frames`。每步两轨，每轨记录一个刚体。`frames[步号][轨号]` 为 `[x, y, z, qx, qy, qz, qw, s]`。位置单位为米，`s` 是 [Godot 按计分锚点计算](../game/systems/physics/duel_body.gd)并[限制在 0 到 35 格](../game/systems/physics/duel_track.gd)的读数。预演直接使用 `s`，因为刚体原点可能偏离计分锚点。轨号 0 为玩家，1 为对手。将 Godot 位置转换为 Blender 的 `(x, -z, y)`，将旋转传为 Blender 四元数 `(qw, qx, -qz, qy)`。样例只含单刚体位姿，不能传给 `just check replay`，也不能替代[正式回放记录](../docs/duel-round.md)。

比赛双机位共用同一份轨迹、轨号顺序、画幅、帧率和逐帧物理步号。镜头可以平滑跟随锚点，物品始终按对应物理步的原始位姿和模型尺度显示。预演不重算碰撞或修改落点。

### 预演产物

- 每次写入仓库外的新目录或空目录。工具缺失、版本错误、输入无效、渲染失败、缺帧或编码失败时命令返回非零状态，不发布残片或覆盖旧片。
- `frames/<机位名>/` 从 `000000.png` 连续编号。`storyboard.jpg` 的单件视图依次为前、右、后、左和右前斜 45°。组合场景按 `views` 顺序排列各行，同列对应 `board` 中的同一帧。
- 单件只出静帧和拼图。组合场景生成无声 H.264 视频 `preview.mp4`，双机位另有 `alternate.mp4` 和 `comparison.mp4`。对照左侧为第一机位，右侧为第二机位，中间留 8 像素。每路原片的画幅、帧率和解码帧数须与清单一致，对照保持原片高度、帧率和帧数。
- `manifest.json` 记录工具版本、输入摘要、镜头清单、输出路径、冷启动、首帧和后续帧耗时。比赛另记源频率、源帧数、逐帧步号和末帧读数。视频交付遵循 [PR 运行记录](pr.md#运行记录)。
