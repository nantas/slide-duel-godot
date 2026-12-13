# 对决物品与竖屏展示

[物品目录](../game/entities/items/duel_items.gd)提供十三件物品的米制规格、碰撞描述和投放姿态。[模型加载器](../game/entities/items/duel_item_model.gd)按同一 ID 实例化受检 GLB。[DuelVisuals](../game/shared/duel_visuals.gd)提供标题、字体、头像和语义色。[展示场景](../game/playtests/items_playtest.tscn)用真实模型和声音展示十个 HUD 画面，独立于游戏入口。

## 恢复与复验

公开检出可以直接运行 `just import` 和 `just check all`。无素材时，单测仍会核对十三件规格、13 个基准姿态、208 个实战姿态、正式开局资格、加载器、缺引用、错位与音色。`just check sculta` 只检查本地存在的源文件。完整展示还需要有权读取原型仓库 `nantas/slide-duel` 的本地检出及 Sculta 0.4.6。

```bash
export GODOT_ASSETS_DIR=/path/to/slide-duel
python3 -B scripts/restore_duel.py sync
python3 -B scripts/restore_duel.py verify
just import
just check sculta
just check unit
just lab playtest items
```

[恢复脚本](../scripts/restore_duel.py)复用 [Git 提取和写入保护](../scripts/assets.py)。原型的文件分布在 `assets/`、`public/` 和 `src/`，没有 `dist/<版本>` 交付包，因此使用[独立清单](../game/assets/duel_assets.json)。脚本按完整提交读取 Git 对象，不切换上游分支。它在临时目录核对 40 项原件，适配十三份源文件，再调用与 `just assets sculta` 相同的严格编译入口。26 项派生文件也必须匹配清单中的 SHA-256。全部核对通过后才写入 `game/assets/duel_local/`。重复恢复保留匹配的文件，遇到本地差异时停止。先查明差异并保留本地改动，再重试。

`sync` 和 `verify` 都先检查仓库标识、提交、Sculta 版本和每项资源的来源路径，包括原始 Sculta → 同名适配源 → 同名 GLB 的依赖。校验不访问网络或 Git 远端。恢复后，`verify` 应核对 66 项，`just check sculta` 应包含 `duel_local/models/` 下的十三件模型。`items` 启动时再次比对文件哈希并[检查实际导入结果](../game/playtests/items_audit.gd)。缺原件、缺引用、缺材质、尺寸或中心超差时，场景输出具体路径或物品 ID 并以非零状态退出。若文件哈希正确但未导入，重跑 `just import`。

## 来源与分发

清单锁定 `nantas/slide-duel` 的 `3973f50ede0c45dc0dcf444151996e0b8c0b59ae`。物品规格取自该提交的 `assets/catalog.json`、`src/physics/items.ts` 和 `docs/slide-duel/原型GDD.md` §4、§9、§11。原八件清单锁定 `9fdbc3038c9379163694734bdc62ceec24108315`，其中 43 项文件的路径与哈希均保留。恢复脚本仍可读取旧清单，当前展示场景需要完整的十三件清单。

| 内容 | 来源与处理 | 分发边界 |
| --- | --- | --- |
| 十三件模型 | `assets/sculta/` 和 `public/models/` 原件保存在 `originals/` 下，扩展名加 `.raw`。`models/` 包含适配后的源和重新编译的 GLB | 原件和派生物缺公开分发授权，仅本地使用。Sculta 按 GPL-3.0-or-later 离线运行，游戏不链接该工具 |
| 四张贴图和两张艺术字 | `public/textures/` 下的 `sponge-pores.png`、`mic-grille.png`、`plunger-wood.png`、`poop-plush.png`，以及 `src/assets/ui/` 的 `title-zh.webp` 和 `goal-title-zh.webp` | 原型未附公开分发许可，仅本地使用 |
| 字体 | `public/fonts/` 的 Fredoka 和 Rubik，各有 Latin 与 Latin Extended 两份 WOFF2。Copyright 2016 The Fredoka Project Authors 和 Copyright 2015 The Rubik Project Authors | SIL OFL 1.1，原文随 `fonts/ofl.txt` 恢复。四份 WOFF2 和许可保留在本地 |
| 头像表情 | [Lisa Wischofsky 的 Adventurer Neutral](https://www.figma.com/community/file/1184595184137881796)，取自公开的 [DiceBear Styles 11.2.0](https://www.npmjs.com/package/@dicebear/styles/v/11.2.0)。选取两组眉眼和八种口型，缩放、分层、加色环和汗滴或星芒 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)，[改编图集](../game/assets/ui/adventurer_neutral.svg)保留署名。无需运行 DiceBear |
| 控件和音色 | [图标](../game/assets/ui/duel_controls.svg)由路径绘制。[试听器](../game/shared/duel_sounds.gd)在 Godot 合成十三件物品的撞击和滑行音色，试听页另提供七个流程提示音 | 随工程提供。Kenney 的 CC0 素材仅作风格参考 |
| 三段音乐 | `public/audio/` 的 `champion-now.mp3`、`victory-lap.mp3` 和 `game-over.mp3` | 缺曲目作者和分发许可记录。仅供有权使用者本地试听 |

模型、音频、贴图、字体和艺术字的 `.import` 设置随工程提交。WOFF2 使用 Godot 的 Keep File，在主线程通过 `FontFile.data` 读取并检查字形。这样能避开本次在 Godot 4.7.1 并行导入字体时观察到的崩溃。中文依赖设备上的苹方、思源黑体或微软雅黑，缺少中文字形的设备仍需补齐字体。受限原件、派生物及包含它们的截图或录音留在本地，公开记录可引用命令、退出码和检查摘要。

## 模型与姿态

`DuelItems.get_item(id)` 返回物品规格。长度以米计，质量以千克计，`1u` 对应 0.25 m。Sculta 的 `(x, y, z)` 映射到 Godot 的 `(x, z, -y)`，局部 `+Y` 朝上。所有计分锚点都在局部原点。杯柄朝 `+X`，订书机前端朝 `+Z`。杯子和纸团的包围盒中心偏离原点，切勿按视觉中心重新定位计分点。

| ID | 物品与外观 | 规格 `X×Y×Z`（mm） | 材质 ID | 碰撞描述 |
| --- | --- | --- | --- | --- |
| `sponge` | 亮黄海绵，外挂孔洞贴图 | 220×90×150 | `foam` | 圆角盒 |
| `stapler` | 深灰订书机，金属压片 | 90×110×280 | `metal_plastic` | 两个偏移圆角盒 |
| `balloon` | 粉色气球，下端扎口 | 330×360×330 | `latex_balloon` | 球 |
| `mug` | 米白马克杯，侧把手 | 245×189×171 | `ceramic` | 直立圆柱和三个把手盒 |
| `soap` | 薄荷绿肥皂，顶面下凹 | 187×70.4×127.6 | `soap_wax` | 圆角盒 |
| `rubber_ball` | 橙色实心橡胶球 | 163.2×163.2×163.2 | `solid_rubber` | 球 |
| `paper_ball` | 白色折面纸团 | 174.8×165.6×170.2 | `crumpled_paper` | 两个盒，其中一个按 XYZ 欧拉角旋转 |
| `book` | 蓝色硬壳书，黄星和红书签 | 240×48×336 | `paperback` | 圆角盒 |
| `microphone` | 动圈麦克风，金属网罩 | 96×310×96 | `mic_metal` | 球头、两段圆柱柄和尾球 |
| `plunger` | 马桶搋子，木柄与砖红吸盘 | 190×420×190 | `rubber_cup` | 三个圆柱和柄端球，配重集中在吸盘 |
| `penguin_tumbler` | 企鹅不倒翁，蓝色底座 | 220×240×185 | `smooth_toy_plastic` | 底部两个重球、上部轻球和两个旋转鳍盒 |
| `piggy_bank` | 小猪存钱罐，折耳和卷尾 | 236×196×248 | `piggy_ceramic` | 四个球、横向猪鼻圆柱、四个蹄柱和两个旋转耳盒 |
| `poop_plush` | 粉色便便毛绒玩具，蓝色笑脸 | 236×215×220 | `plush_fabric` | 五个底垫球、两层圆柱和尖顶球 |

书本和气球等原八件的资产处理方式不变。离线适配从被遮挡件减去重叠体积，合并企鹅同材质的双鳍与躯干，按独立闭壳拆分企鹅的眼睛和高光、小猪的耳褶和面部细节、毛绒玩具的五官，再为各零件展开 UV。拆分后的首件保留原名，后续零件从 `_2` 起编号。展示场景按[拆分和合并关系](../game/playtests/items_audit.gd)核对名称、数量和材质。重新编译的模型把变换烘焙进顶点，导入后逐件核对累计变换和实际顶点。原始 GLB 与导入模型的包围盒两端偏差各不超过 0.1 mm。模型各轴相对规格允许偏差 4 mm，视觉中心相对各子碰撞包围盒并集中心允许偏差 6 mm。

四张贴图都采用局部三平面投影和最近邻过滤。海绵整件铺贴，格宽 0.14 m。其余按 GLB 材质名绑定，麦克风网罩 `grille`、搋子木柄 `handle`、毛绒本体 `plush_pink` 的格宽分别为 0.045 m、0.14 m 和 0.11 m。其他表面保留原有配色。

`Collider.mass_weight` 是子碰撞体的正权重，默认值为 1。`Item.collider_mass(part)` 按各权重占比分配总质量。`Collider.local_transform()` 按 XYZ 欧拉角旋转后叠加局部偏移，角度以弧度计。`Item.center_of_mass` 是质心相对计分点的独立偏移。

| 目录字段 | 用途 | 当前范围 |
| --- | --- | --- |
| `DISPLAY_IDS` | 逐件展示和比例对照 | 十三件 |
| `SIMULATION_IDS` | 通过 `simulation_fixture_ids()` 枚举模拟用姿态 | 十三件 |
| `PLAYABLE_IDS` | 通过 `validated_fixture_ids()` 提供给 `DuelPool.accepts_fixtures()` | 十三件 |
| `PHYSICS_CONFIRMED_IDS` | 已在 Godot 完成物理人验 | 空 |

两种姿态目录都返回独立的 `Dictionary[String, PackedStringArray]`。每件含 `<id>_gp_1` 至 `<id>_gp_16`。`gameplay_fixture(id, fixture_id)` 还原纵向、横向和抬升比例、XYZ 旋转对应的四元数和初始角速度（rad/s）。未知、跨物品或裸放 ID 返回 `null`。仅 `baseline_fixture(id)` 提供校准用裸放。`validated` 只表示姿态输入通过范围检查。Godot 赛道上的安全投放、无穿模及动态碰撞仍需实机验证。

## 查看和取证

运行 `just lab playtest items` 打开 360×640 视口，或用 `just lab playtest items -- --tall` 查看 390×844。点底部箭头或按左右方向键翻页。点「看物品」打开同一比例的十三件对照页。十三件均已进入正式池，当前没有黄字标记的未入池物品。点任一模型进入特写，点「比例对照」返回。十个画面各自展示固定样例，比分和事件相互独立。亮牌的百分比取自原型 `balloon__mug` 样例。展示不推进正式对局，也不计算胜率。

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
just lab capture items --seed 42
just lab capture items --seed 42 -- --tall
```

对两个输出目录分别运行 `just lab verify <证据目录>`。每次采集 51 张截图，包含十个 HUD 画面、比例对照、十三件各自的特写、结构和实战姿态 4，以及音画页。自动检查静音键是否齐全、文字是否超宽，以及实际按钮热区至少 44×44 像素、互不重叠且不越界。人工验收还要查看模型比例、中文字体、长昵称、按钮与模型遮挡，并在目标设备试听。自动检查保留 `human_review=pending`。
