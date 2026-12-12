# 对决物品与竖屏展示

[物品目录](../game/entities/items/duel_items.gd)提供八件物品的米制规格、碰撞描述和投放姿态。[模型加载器](../game/entities/items/duel_item_model.gd)按同一 ID 实例化受检 GLB。[DuelVisuals](../game/shared/duel_visuals.gd)提供标题、字体、头像和语义色。[展示场景](../game/playtests/items_playtest.tscn)用真实模型和声音展示十个 HUD 画面，独立于游戏入口。

## 恢复与复验

公开检出可以直接运行 `just import` 和 `just check all`。无素材时，单测仍会核对八件规格、128 个实战姿态、加载器、缺引用、错位与音色。`just check sculta` 只检查本地存在的源文件。完整展示还需要有权读取原型仓库 `nantas/slide-duel` 的本地检出及 Sculta 0.4.6。

```bash
export GODOT_ASSETS_DIR=/path/to/slide-duel
python3 -B scripts/restore_duel.py sync
python3 -B scripts/restore_duel.py verify
just import
just check sculta
just check unit
just lab playtest items
```

[恢复脚本](../scripts/restore_duel.py)复用 [Git 提取和写入保护](../scripts/assets.py)。原型的文件分布在 `assets/`、`public/` 和 `src/`，没有 `dist/<版本>` 交付包，因此使用[独立清单](../game/assets/duel_assets.json)。脚本按完整提交读取 Git 对象，不切换上游分支。它在临时目录核对 27 项原件，适配八份源文件，再调用与 `just assets sculta` 相同的严格编译入口。16 项派生文件也必须匹配清单中的 SHA-256。全部核对通过后才写入 `game/assets/duel_local/`。重复恢复保留匹配的文件，遇到本地差异时停止。先查明差异并保留本地改动，再重试。

`sync` 和 `verify` 都先检查清单中的仓库标识为 `nantas/slide-duel`，并核对每件原始模型和源文件的来源，以及原始 Sculta → 同名适配源 → 同名 GLB 的依赖。校验不访问网络或 Git 远端。恢复后，`verify` 应核对 43 项，`just check sculta` 应包含 `duel_local/models/` 下的八件模型。`items` 启动时再次比对文件哈希并[检查实际导入结果](../game/playtests/items_audit.gd)。缺原件、缺引用、缺材质、尺寸或中心超差时，场景输出具体路径或物品 ID 并以非零状态退出。若文件哈希正确但未导入，重跑 `just import`。

## 来源与分发

清单锁定 `9fdbc3038c9379163694734bdc62ceec24108315`，这批模型、源文件、字体、贴图和艺术字与八件原型 `65a772de6c031c6e01b5996477d879297ded1256` 一致，另含三段音乐。规格依据后者的 `src/physics/items.ts`、`docs/slide-duel/原型GDD.md` §8、§9、§11 和同目录的资产与 HUD 规范。`evidence/step2-refs/02` 至 `09` 的归档图用于逐件对照造型。

| 内容 | 来源与处理 | 分发边界 |
| --- | --- | --- |
| 八件模型 | `assets/sculta/` 和 `public/models/` 原件保存在 `originals/` 下，扩展名加 `.raw`。`models/` 包含适配后的源和重新编译的 GLB | 原件和派生物缺公开分发授权，仅本地使用。Sculta 按 GPL-3.0-or-later 离线运行，游戏不链接该工具 |
| 海绵和两张艺术字 | `public/textures/sponge-pores.png`、`src/assets/ui/` 的 `title-zh.webp` 和 `goal-title-zh.webp` | 原型未附公开分发许可，仅本地使用 |
| 字体 | `public/fonts/` 的 Fredoka 和 Rubik，各有 Latin 与 Latin Extended 两份 WOFF2。Copyright 2016 The Fredoka Project Authors 和 Copyright 2015 The Rubik Project Authors | SIL OFL 1.1，原文随 `fonts/ofl.txt` 恢复。四份 WOFF2 和许可保留在本地 |
| 头像表情 | [Lisa Wischofsky 的 Adventurer Neutral](https://www.figma.com/community/file/1184595184137881796)，取自公开的 [DiceBear Styles 11.2.0](https://www.npmjs.com/package/@dicebear/styles/v/11.2.0)。选取两组眉眼和八种口型，缩放、分层、加色环和汗滴或星芒 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)，[改编图集](../game/assets/ui/adventurer_neutral.svg)保留署名。无需运行 DiceBear |
| 控件和音色 | [图标](../game/assets/ui/duel_controls.svg)由路径绘制。[试听器](../game/shared/duel_sounds.gd)在 Godot 合成八种撞击、八种摩擦和七个流程提示音 | 随工程提供。Kenney 的 CC0 素材仅作风格参考 |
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

书本、马克杯和订书机的原始零件有体积交叠。离线适配保留零件位置，从被遮挡件减去重叠体积，再为所有物品补上 `unwrap()`。海绵用 0.14 m 的局部三平面投影和最近邻过滤保留像素孔洞。核对时遍历层级、累计变换并测量每个表面的实际顶点。原始 GLB 与导入模型的包围盒两端偏差各不超过 0.1 mm，零件名称与数量相同。模型各轴相对规格允许偏差 4 mm，视觉中心相对各子碰撞包围盒并集中心允许偏差 6 mm。

`DuelItems.validated_fixture_ids()` 返回独立的 `Dictionary[String, PackedStringArray]`。每件含 `<id>_gp_1` 至 `<id>_gp_16`。`gameplay_fixture(id, fixture_id)` 按两项字符串还原纵向、横向和抬升比例、XYZ 旋转对应的四元数和初始角速度（rad/s）。未知、跨物品或裸放 ID 返回 `null`。仅 `baseline_fixture(id)` 提供校准用裸放。`validated` 表示原型目录资格和输入范围检查。Godot 赛道上的安全投放、无穿模及动态碰撞仍需实机验证。

## 查看和取证

运行 `just lab playtest items` 打开 360×640 视口，或用 `just lab playtest items -- --tall` 查看 390×844。点底部箭头或按左右方向键翻页。底部中键依次跳到物品、音画和菜单。十个画面各自展示固定样例，比分和事件相互独立。亮牌的百分比取自原型 `balloon__mug` 样例。展示不推进正式对局，也不计算胜率。

| 画面 | 核对重点 |
| --- | --- |
| 主菜单、对阵 | 标题、静音、开始按钮、对手在上、玩家在下、目标艺术字与三条规则 |
| 桌面、确认 | 左蓝右橙、局数与静音、公开气泡、已出场物品和本场距挡板成绩、待选旋转盘与并排确认键 |
| 亮牌、准备 | 对手物品、胜率说明、倒计时与就绪旋转盘 |
| 滑行、小局 | 滑行顶栏同排显示小头像、比分、领先量、双方距终点读数与静音。横轨上方为对手，下方为玩家，向右接近黄色挡板。小局显示距挡板一位小数、撞板紫与爆冷红 |
| 同格、终局 | 中缝只列两位小数的最终位置、胜方、五轮战绩及重赛和菜单按钮 |

在物品页拖动模型查看各面。点「结构」查看蓝色碰撞轮廓、黄色计分点和红色质心，圆角盒按外接盒画线。点「姿态」循环切换方向并显示姿态 ID 和角速度。点「撞击」「摩擦」试听材质音色。音画页可核对八态头像、七个提示音和三段音乐。菜单和桌面至同格的各页均可点按扬声器切换静音，也可按 `M`。物品拖转只接收原生触屏或实体鼠标的位移，模拟点击仍可操作按钮。

展示只验证两种竖屏尺寸的固定排版。桌面以两件历史记录和「先点选物品」展示待选状态，准备页展示「按住旋转」。正式接入时还需验证四件历史横向滚动、教学提示、选中标记、拖选与双指旋转的热区。滑行与普通结算按同一比例画出终点前 16 格，物品放大展示，计分点按剩余距离定位。窄屏复用时还需结合跟拍转场、变化中的数字和同格双机位测距检查遮挡。连续滑行的速度调制和设备听感另需联调或人验。

```bash
just lab capture items --seed 42
just lab capture items --seed 42 -- --tall
```

对两个输出目录分别运行 `just lab verify <证据目录>`。每次采集 27 张截图，检查静音键是否齐全、文字是否超宽，以及实际按钮热区至少 44×44 像素、互不重叠且不越界。人工验收还要查看模型比例、中文字体、长昵称、按钮与模型遮挡，并在目标设备试听。自动检查保留 `human_review=pending`。
