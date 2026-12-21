# 对决物品与竖屏展示

[物品目录](../game/entities/items/duel_items.gd)提供十三件物品的米制规格、碰撞描述和投放姿态。[模型加载器](../game/entities/items/duel_item_model.gd)按同一 ID 实例化受检 GLB。[DuelVisuals](../game/systems/presentation/duel_visuals.gd)提供标题、字体、头像和语义色。[展示场景](../game/playtests/items_playtest.tscn)用真实模型和声音展示十个 HUD 画面，独立于游戏入口。

## 资产与复验

全部游戏资产随本仓 Git 跟踪，运行和测试不依赖外部仓库或恢复脚本。十三件基础物品、热狗、双截棍和[原型占位块](../game/shared/models/prototype_block.glb)共 16 个模型的唯一真源是 `scripts/blender/<id>.py` 中的语义 bpy 建模代码，由 Blender 5.3.1 无界面导出为 GLB。四张局部纹理、一张共享渐变色板、两张标题艺术字、三段音乐、四份 WOFF2 字体与 SIL OFL 许可原文都放在 `game/assets/duel_local/`，与 `.import` 设置一起提交。

```bash
just import
just check blender
just check unit
just preview
```

[模型清单](../game/assets/duel_assets.json)为每个模型登记 bpy 源、GLB 路径、Blender 版本、许可、来源、SHA-256 和部件契约。`just check blender` 只用 Python 标准库复核清单和 GLB，无需安装 Blender。修改模型时编辑 bpy 源，运行 `just assets blender <id>` 导出，流程见[3D 模型建模](../workflows/blender-models.md)。`items` 启动时[核对随仓资源与十三件模型的导入结果](../game/playtests/items_audit.gd)，包括艺术字、音乐、字体与许可、模型清单登记和 SHA-256、部件与材质、UV 与法线以及包围盒。缺文件、缺引用、缺材质、尺寸或中心超差时，场景输出具体路径或物品 ID 并以非零状态退出。若文件存在但未导入，重跑 `just import`。

## 低模玩具的建模与渲染

[试样记录与复现步骤](toy-art-study.md)列出两轮实现和同机位视频。[Kenney Food Kit 技法拆解](kenney-food-kit.md)说明色板取样与法线比较的依据。

以小猪存钱罐、企鹅不倒翁和橡胶球为样品。建模时先读[物品的碰撞规格](../game/entities/items/duel_items.gd)，锁定底面、最大外廓与中心。先看选物尺寸能否认出物品，再给近景能看见的转角增加截面。耳廓、鳍、蹄和鼻口用几何表现厚度，孔洞和接缝采用局部暗色。朝上、侧放和翻转后都要能找到选手的识别特征。

| 样品 | 观察位置 | 材质与运动线索 |
| --- | --- | --- |
| 小猪 | 正面与斜上方 | 鼻孔、耳内侧、投币口由深浅色块分开，陶瓷高光最集中，四蹄能落在台面上 |
| 企鹅 | 深色背景与侧倾瞬间 | 腹部留出大块亮面，深色鳍与身体分离，塑料底座随摇摆转向 |
| 橡胶球 | 贴地跟拍与双轨远景 | 宽而弱的高光与偏心双色带共同表现旋转，远处细边淡出，主带保留 |

小猪用宽腮、较平的正脸和短削角分开鼻口与侧腹。企鹅用收窄的上身和金色扣圈区分身体与底座。球体从正八面体细分，每条棱分四段，六个极点保持原直径。[玩具着色器](../game/systems/presentation/duel_toy.gdshader)对躯干、腹部和球体混入少量径向法线，保留外轮廓、鼻口、鳍和扣圈的转折。球带随刚体转动，主光和补光采用世界方向。

### 渐变色板

[色板](../game/assets/duel_local/textures/toy_palette.png)是项目自绘的 96×128 PNG。参考 [Kenney Food Kit](https://kenney.nl/assets/food-kit) 中面包和杯子的竖向取色方式。每条色带宽 8 像素，从上到下绘制亮部、主色、过渡色和暗部。小猪由蜜桃粉过渡到玫红，企鹅腹部从奶白过渡到暖杏，橡胶球从金橙过渡到朱红。阴影端同时调整色相和明度。

- [材质入口](../game/systems/presentation/duel_visuals.gd)的 `STRIPS` 按图片从左至右排列 GLB 材质名。新增一列时保持等宽并同步更新顺序，眼睛高光等未登记的部件保留纯色。其余物品继续使用原有分档明暗与局部纹理。
- 顶点着色器将 U 固定到列中心，按部件局部包围盒把顶部映射到 V=0、底部映射到 V=1。企鹅的喙与扣圈共用颜色，分别用足整条色带。取色跟随物品翻转，使用线性过滤并禁用重复。GLB 自身 UV 保留给离线工具。
- 摄影棚内用 `M` 切换「渐变色带」「原材质」「纯色柔光」。比较渐变与纯色时保持造型、光照与法线一致。原材质使用四档明暗，像素化由 `P` 独立控制。观察球体翻滚时，确认色带、外轮廓和地面影子能分别说明旋转、形状和离地高度。

[接触影](../game/systems/presentation/duel_contact_shadow.gdshader)贴合桌面或赛道，随离地高度缩小。正式对局的 [3D 视口](../game/systems/presentation/duel_pixel_viewport.gd)默认每个逻辑像素采样一次，分屏前向上补齐偶数行。降低分辨率时按整数步长放大，HUD、触摸射线和测距投影沿用同一比例换算。

运行 `just preview` 后打开 `?case=toy_studio`，对照单件、合照、选物尺寸和试滑。再打开 `?case=duel_main&opening=debug`，按数字键 2、3、4、5、7 查看热身、提起、俯冲前、双轨和读尺，空格暂停，左右键逐帧，Tab 隐藏调镜信息。按[离线预演工作流](../workflows/blender-preview.md)核对形体，材质和运动以 Web 实机为准。切换新旧几何时分别加载对应版本的 GLB，保持镜头、采样时间和画幅相同。

## 来源与分发

本项目最初以 Three.js 立项（`nantas/slide-duel`，同属本项目自有仓库），转向 Godot 引擎后，全部美术、字体与音乐已迁入本仓随工程维护。物品规格源自 `nantas/slide-duel` 提交 `3973f50ede0c45dc0dcf444151996e0b8c0b59ae` 的 `assets/catalog.json`、`src/physics/items.ts` 和 `docs/slide-duel/原型GDD.md` §4、§9、§11。

| 内容 | 来源与处理 | 分发边界 |
| --- | --- | --- |
| 十六个 3D 模型 | 十三件基础物品原创作于本项目 Three.js 原型阶段，已迁移至 `scripts/blender/` 下的语义 bpy 建模代码。小猪、企鹅和橡胶球在原有包围盒内重塑了外形与部件。热狗、双截棍和原型占位块同样由 bpy 源生成。Blender 5.3.1 导出到 `game/assets/duel_local/models/` 与 `game/shared/models/` | 项目自有资产，随工程提交。Blender 仅在开发时离线运行，游戏不链接该工具 |
| 玩具渐变色板 | 项目自绘的十二列色带，使用部件局部高度取色 | 项目自有资产，随工程提交 |
| 四张局部纹理 | 原创作于本项目 Three.js 原型阶段（`sponge-pores.png`、`mic-grille.png`、`plunger-wood.png`、`poop-plush.png`），已迁入 `game/assets/duel_local/textures/` 随模型维护 | 项目自有资产，随工程提交 |
| 两张标题艺术字 | 项目作者原创，`game/assets/duel_local/ui/title_zh.webp` 与 `goal_title_zh.webp` | 项目自有资产，随工程提交 |
| 字体 | `public/fonts/` 的 Fredoka 和 Rubik，各有 Latin 与 Latin Extended 两份 WOFF2。Copyright 2016 The Fredoka Project Authors 和 Copyright 2015 The Rubik Project Authors | SIL OFL 1.1，四份 WOFF2 与许可原文 `game/assets/duel_local/fonts/ofl.txt` 随工程提交 |
| 头像表情 | [Lisa Wischofsky 的 Adventurer Neutral](https://www.figma.com/community/file/1184595184137881796)，取自公开的 [DiceBear Styles 11.2.0](https://www.npmjs.com/package/@dicebear/styles/v/11.2.0)。选取两组眉眼和八种口型，缩放、分层、加色环和汗滴或星芒 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)，[改编图集](../game/assets/ui/adventurer_neutral.svg)保留署名。无需运行 DiceBear |
| 控件和音色 | [图标](../game/assets/ui/duel_controls.svg)由路径绘制。[试听器](../game/systems/audio/duel_sounds.gd)在 Godot 合成十五件物品的撞击和滑行音色，试听页另提供七个流程提示音 | 随工程提供。Kenney 的 CC0 素材仅作风格参考 |
| 三段音乐 | 项目作者原创，`game/assets/duel_local/audio/` 的 `champion_now.mp3`、`victory_lap.mp3` 和 `game_over.mp3` | 项目自有资产，随工程提交 |

模型、音频、贴图、字体和艺术字的 `.import` 设置随工程提交。WOFF2 使用 Godot 的 Keep File，在主线程通过 `FontFile.data` 读取并检查字形。这样能避开 Godot 并行导入字体时观察到的崩溃。界面中文使用随工程提供的 Noto Sans SC 子集，缺文件时才回退到苹方、思源黑体或微软雅黑。

## 模型与姿态

`DuelItems.get_item(id)` 返回物品规格。长度以米计，质量以千克计，`1u` 对应 0.25 m。bpy 建模坐标 `(x, y, z)`（Z 朝上）映射到 Godot 的 `(x, z, -y)`，局部 `+Y` 朝上。所有计分锚点都在局部原点。杯柄朝 `+X`，订书机前端朝 `+Z`。杯子和纸团的包围盒中心偏离原点，切勿按视觉中心重新定位计分点。

| ID | 物品与外观 | 规格 `X×Y×Z`（mm） | 材质 ID | 碰撞描述 |
| --- | --- | --- | --- | --- |
| `sponge` | 亮黄海绵，外挂孔洞贴图 | 220×90×150 | `foam` | 圆角盒 |
| `stapler` | 深灰订书机，金属压片 | 90×110×280 | `metal_plastic` | 两个偏移圆角盒 |
| `balloon` | 粉色气球，下端扎口 | 330×360×330 | `latex_balloon` | 球 |
| `mug` | 米白马克杯，侧把手 | 245×189×171 | `ceramic` | 直立圆柱和三个把手盒 |
| `soap` | 薄荷绿肥皂，顶面下凹 | 187×70.4×127.6 | `soap_wax` | 圆角盒 |
| `rubber_ball` | 橙色实心橡胶球，偏心环带 | 163.2×163.2×163.2 | `solid_rubber` | 球 |
| `paper_ball` | 白色折面纸团 | 174.8×165.6×170.2 | `crumpled_paper` | 两个盒，其中一个按 XYZ 欧拉角旋转 |
| `book` | 蓝色硬壳书，黄星和红书签 | 240×48×336 | `paperback` | 圆角盒 |
| `microphone` | 动圈麦克风，金属网罩 | 96×310×96 | `mic_metal` | 球头、两段圆柱柄和尾球 |
| `plunger` | 马桶搋子，木柄与砖红吸盘 | 190×420×190 | `rubber_cup` | 三个圆柱和柄端球，配重集中在吸盘 |
| `penguin_tumbler` | 企鹅不倒翁，蓝色底座 | 220×240×185 | `smooth_toy_plastic` | 底部两个重球、上部轻球和两个旋转鳍盒 |
| `piggy_bank` | 小猪存钱罐，立耳、蹄尖和卷尾 | 236×196×248 | `piggy_ceramic` | 四个球、横向猪鼻圆柱、四个蹄柱和两个旋转耳盒 |
| `poop_plush` | 粉色便便毛绒玩具，蓝色笑脸 | 236×215×220 | `plush_fabric` | 五个底垫球、两层圆柱和尖顶球 |

十三件物品的 bpy 源用布尔切割消除部件重叠，相连的同材质部件合并，左右分离的闭壳拆成独立部件（企鹅眼睛与高光、小猪耳褶与面部细节、毛绒玩具五官），并为各部件展开 UV。拆分后的首件取 `-X` 侧并保留原名，后续部件从 `_2` 起编号。导出时把变换烘焙进顶点，展示场景由[模型审计](../game/playtests/items_audit.gd)逐件核对清单登记、累计变换为单位阵、UV 与法线完整、材质与贴图匹配以及包围盒精度。模型各轴相对规格允许偏差 4 mm，视觉中心相对各子碰撞包围盒并集中心允许偏差 6 mm。

四张局部纹理都采用局部三平面投影和最近邻过滤。海绵整件铺贴，格宽 0.14 m。其余按 GLB 材质名绑定，麦克风网罩 `grille`、搋子木柄 `handle`、毛绒本体 `plush_pink` 的格宽分别为 0.045 m、0.14 m 和 0.11 m。其他表面保留原有配色。

`Collider.mass_weight` 是子碰撞体的正权重，默认值为 1。`Item.collider_mass(part)` 按各权重占比分配总质量。`Collider.local_transform()` 按 XYZ 欧拉角旋转后叠加局部偏移，角度以弧度计。`Item.center_of_mass` 是质心相对计分点的独立偏移。

| 目录字段 | 用途 | 当前范围 |
| --- | --- | --- |
| `DISPLAY_IDS` | 逐件展示和比例对照 | 十三件 |
| `SIMULATION_IDS` | 通过 `simulation_fixture_ids()` 枚举模拟用姿态 | 十三件 |
| `PLAYABLE_IDS` | `validated_fixture_ids()` 提供基础单体姿态 | 十三件 |
| `match_fixture_ids()` | 正式对局另按多体签核及实时物理指纹扩展中档 | 基础十三件，加符合条件的热狗和双截棍 |
| `PHYSICS_CONFIRMED_IDS` | 已在 Godot 完成物理人验 | 空 |

两种姿态目录都返回独立的 `Dictionary[String, PackedStringArray]`。每件含 `<id>_gp_1` 至 `<id>_gp_16`。`gameplay_fixture(id, fixture_id)` 还原纵向、横向和抬升比例、XYZ 旋转对应的四元数和初始角速度（rad/s）。未知、跨物品或裸放 ID 返回 `null`。仅 `baseline_fixture(id)` 提供校准用裸放。`validated` 只表示姿态输入通过范围检查。Godot 赛道上的安全投放、无穿模及动态碰撞仍需实机验证。

## 查看和取证

运行 `just preview`，打开 `?case=items` 查看 360×640 视口，或打开 `?case=items_tall` 查看 390×844。点底部箭头或按左右方向键翻页。点「看物品」打开同一比例的十三件对照页。十三件均已进入正式池，当前没有黄字标记的未入池物品。点任一模型进入特写，点「比例对照」返回。十个画面各自展示固定样例，比分和事件相互独立。亮牌的百分比取自原型 `balloon__mug` 样例。展示不推进正式对局，也不计算胜率。

| 画面 | 核对重点 |
| --- | --- |
| 主菜单、对阵 | 标题、静音、开始按钮、对手在上、玩家在下、目标艺术字与三条规则 |
| 桌面、确认 | 左蓝右橙、局数与静音、公开气泡、已出场物品和本场距挡板成绩、待选旋转盘与并排确认键 |
| 亮牌、准备 | 对手物品、胜率说明、倒计时与就绪旋转盘 |
| 滑行、小局 | 滑行顶栏同排显示小头像、比分、领先量、双方距终点读数与静音。横轨上方为对手，下方为玩家，向右接近黄色挡板。小局显示距挡板一位小数、撞板紫与爆冷红 |
| 同格、终局 | 中缝只列两位小数的最终位置、胜方、五轮战绩及重赛和菜单按钮 |

在特写页拖动模型查看各面。点「结构」查看蓝色碰撞轮廓、黄色计分点、红色质心和毫米偏移，圆角盒按外接盒画线。点「姿态」依次查看基准裸放和 16 个实战方向，页内显示姿态 ID 与角速度。十三件都可点「撞击」「摩擦」试听材质音色。正式对局由[音频导演](../game/systems/audio/duel_audio_director.gd)按接触与速度变化播放。音画页可核对八态头像、七个提示音和三段音乐。菜单和桌面至同格的各页均可点按扬声器切换静音，也可按 `M`。物品拖转只接收原生触屏或实体鼠标的位移，模拟点击仍可操作按钮。

展示只验证两种竖屏尺寸的固定排版。桌面以两件历史记录和「先点选物品」展示待选状态，准备页展示「按住旋转」。[正式入口](duel-round.md)支持历史横向滚动、教学提示、选中标记、拖选与双指旋转，需实机检查热区和遮挡。滑行与普通结算按同一比例画出终点前 16 格，物品放大展示，计分点按剩余距离定位。窄屏复用时还需结合跟拍转场、变化中的数字和同格双机位测距检查遮挡。自动取证检查每件物品的滑行音色是否启动。连续滑行的速度调制、设备听感和物理手感仍需人验，当前 `PHYSICS_CONFIRMED_IDS` 为空。

```bash
just preview
```

浏览器分别打开 `?case=items` 和 `?case=items_tall`。人工查看十个 HUD 画面、比例对照、十三件各自的特写、结构和实战姿态 4，以及音画页，并核对静音键、文字宽度和按钮热区。模型比例、中文字体、长昵称、按钮与模型遮挡，以及目标设备上的听感，仍须验收人确认。
