# 重力对决

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Product Purpose

《重力对决》是一款本地单人双轨 3D 物理对战游戏。玩家与本机 AI 从同一套六件日常物品阵容中各自暗选一件，同时亮牌并在倒计时内微调摆放与甩转，随后在两条平行坡道上同步释放，依据真实滑行与反弹后的最终停点决出胜负。先得 3 分者获胜。

产品以「短局节奏、直观物理博弈、明快玩具综艺观感」为核心体验：

- **对称起手与不对称博弈**：双方共享相同的弱、中、强各两件初始阵容，库存独立消耗，每轮需要结合剩余物品与已出场记录权衡出牌。
- **物理与手感耦合**：所有滑行、碰撞、反弹与停稳判定均由 Godot 4.8 的 Jolt 3D 物理引擎在 60 Hz 固定步长下实时解算，摆放朝向与释放前的甩转动作直接影响落点。
- **信息透明边界**：对手选物在亮牌前严格保密，桌面试拿动作与气泡演出不泄露实际选择，确保每轮博弈围绕公开信息展开。

## Users

主要用户为在通勤或碎片休息时间使用手机竖屏游玩的休闲对战玩家，同时兼顾桌面浏览器与本地窗口体验：

- **首次接触**：需要不读长篇教程即可看懂桌面可拿物品、底部拖选区与旋转盘用法。界面通过 4 条轮播教学提示、底部发光选区与物品标签引导首次操作。
- **熟悉进阶**：会结合本场已出场横条、基础胜率参考与对手性格倾向规划库存分配，并利用准备阶段微调位置与甩转角速度争取更佳落点或制造爆冷。

## Operating Context

工程基于 Godot 4.8、`gl_compatibility` 渲染后端与 Jolt 3D 物理构建，入口配置见 [project.godot](game/project.godot) 与 [main.tscn](game/scenes/main.tscn)。

- **竖屏主视口与屏幕适配**：正式对局逻辑基准为 360×640（9:16）。竖屏设备按实际宽度在 360–430 逻辑像素区间自适应高度，铺满长屏且避免信箱黑边；横屏桌面窗口则将 9:16 对局画面居中显示。
- **Web 与移动端支持**：Web 导出通过 [web_shell.html](game/scenes/web_shell.html) 提供中文加载页、WebGL 2 检测、`touch-action: none` 防手势冲突以及安全区（safe area）内边距注入；移动端读取系统安全区。Web 端自动监听 `prefers-reduced-motion` 并遵循浏览器首次用户手势解锁音频的限制。
- **操作方式对齐**：触屏支持单指拖选与双指配合旋转盘；桌面端用鼠标分步完成点选、转盘与拖放，并辅以键盘快捷键。
- **正式入口与内部工具隔离**：应用启动经由 [PreviewShell](game/scenes/preview_shell.gd) 默认直达正式对局 `duel_main`。开发用的物理实验室、物品展示页与自动化脚本各有独立入口，体验验收以正式对局为准。

## Gameplay & Features

### 十阶段对局流程

对局由 [DuelMatch](game/systems/duel/duel_match.gd) 维护状态机，并由 [DuelStageHud](game/systems/presentation/duel_stage_hud.gd) 渲染对应的十个阶段。主流程控制位于 [main.gd](game/scenes/main.gd)。

| 阶段 | 标识 | 核心展示与交互 | 流转条件 |
| --- | --- | --- | --- |
| 主菜单 | `MENU` | 标题艺术字（缺图时回退文字）、15 秒循环实机物理巡礼背景、「开始对决」主按钮、右上角静音键与音频唤醒提示 | 点击「开始对决」进入 `VS` |
| 对阵开场 | `VS` | 随机抽取 6 件对称阵容与 AI 性格，播放对手头像老虎机、随机昵称、赛制卡与三条目标规则 | 时序演出结束自动进入 `TABLETOP` |
| 桌面选物 | `TABLETOP` | 顶栏记分板、已出场横条、4 条新手提示（每 11 秒自动切换，可手动翻页）、桌面 6 槽物理陈列、底部拖选区与旋转盘 | 拖入底部选区并松手进入 `CONFIRM` |
| 出场确认 | `CONFIRM` | 自动避让选中物品投影的确认卡，提供「再想想」与「确认出场」按钮；锁定后等待对手就绪 | 双方均就绪后进入 `REVEAL` |
| 双方亮牌 | `REVEAL` | 公开双方物品与对手姿态，若基础胜率表有效则展开胜率条及口径说明 | 停留 1.1 秒自动进入 `PREPARE` |
| 准备微调 | `PREPARE` | 继承确认朝向，保留窄版胜率参考；可拖动物品调整落位并继续转盘，支持末段甩转 | 首轮 8 秒、其余轮 5 秒归零同步释放进入 `RACING` |
| 双轨滑行 | `RACING` | 上轨对手、下轨玩家实时滑行，顶栏展示领先量（小于 0.15u 显示「并驾齐驱」）、双方距终点读数与撞板状态 | 双方全部件停稳后结算；若读数异常则弹重试卡 |
| 小局结算 | `ROUND_RESULT` | 胜负横幅、比分更新、距板距离（1 位小数）及「撞板反弹」「爆冷翻盘」事件徽章；完全同距时不扣库存不计分 | 停留 2.5 秒自动进入下一轮、重投或决胜终局 |
| 同格测距 | `SAME_CELL` | 当双方前进格数 `floor(s)` 相同且距离有别时，开启上下双机位分屏与 2 位小数测距线 | 停留 3.2 秒进入下一轮或 `MATCH_RESULT` |
| 全场终局 | `MATCH_RESULT` | 展示总胜负、逐轮战绩滚动列表（轮次、物品对、精确距离、胜负与徽章），提供「再来一场」与「返回主菜单」 | 重赛换昵称与至少 1 件物品并保留 AI 性格 |

关键异常处理与记录规则：

- **异常滑行重投**：赛道出现封壳越界、非有限读数或遥测异常时，拒绝结算并显示重试卡。点击「重新投放」回到 `PREPARE`，保留同一轮已亮物品、玩家朝向与对手姿态，仅递增尝试序号。
- **完全同距重投**：双方最终未取整前进距离完全相等时，不消耗双方库存、不计分、不写入战绩，下一拍回到本轮桌面重新选物。
- **跨场内存记录**：[main.gd](game/scenes/main.gd) 在内存中持续保存本次运行全部已结算尝试（`session_records`）及当前场次切片（`records`），重赛或返回菜单均不清空本次会话记录，详见[双轨回合与投放记录](docs/duel-round.md)。

### 物品目录、物理架构与准入机制

全部可模拟物品共 15 件，由 [DuelItems](game/entities/items/duel_items.gd)、[DuelPool](game/systems/duel/duel_pool.gd)、[DuelAssembly](game/systems/physics/duel_assembly.gd) 与三层单一物理目录 [physics_catalog.json](game/entities/items/physics_catalog.json) 统一定义。

| 物品 ID | 中文名 | 档位 | 结构与共享材质 | 正式池准入状态 |
| --- | --- | --- | --- | --- |
| `sponge` | 海绵 | 弱 | 单刚体 / `foam_plush` | 正式基础池（13 件之一） |
| `stapler` | 订书机 | 弱 | 单刚体 / `metal_hard` | 正式基础池（13 件之一） |
| `paper_ball` | 纸团 | 弱 | 单刚体 / `paper` | 正式基础池（13 件之一） |
| `plunger` | 马桶搋子 | 弱 | 单刚体 / `rubber_grip` | 正式基础池（13 件之一） |
| `poop_plush` | 粉色便便毛绒玩具 | 弱 | 单刚体 / `foam_plush` | 正式基础池（13 件之一） |
| `balloon` | 气球 | 中 | 单刚体 / `rubber_bouncy` + 软膜模型 | 正式基础池（13 件之一） |
| `mug` | 马克杯 | 中 | 单刚体 / `ceramic` | 正式基础池（13 件之一） |
| `book` | 书本 | 中 | 单刚体 / `paper` | 正式基础池（13 件之一） |
| `penguin_tumbler` | 企鹅不倒翁 | 中 | 单刚体 / `hard_plastic` | 正式基础池（13 件之一） |
| `soap` | 肥皂 | 强 | 单刚体 / `soap_wax` | 正式基础池（13 件之一） |
| `rubber_ball` | 实心橡胶球 | 强 | 单刚体 / `rubber_bouncy` | 正式基础池（13 件之一） |
| `microphone` | 动圈麦克风 | 强 | 单刚体 / `metal_hard` | 正式基础池（13 件之一） |
| `piggy_bank` | 小猪存钱罐 | 强 | 单刚体 / `ceramic` | 正式基础池（13 件之一） |
| `hotdog` | 热狗 | 中（候选） | 双部件无关节：面包 `foam_plush` + 香肠 `rubber_grip` | 已登记人工签核（[sample_signoffs.json](game/entities/items/sample_signoffs.json)），运行时指纹匹配即加入中档 |
| `nunchaku` | 双截棍 | 中（候选） | 双 `wood` 棍身 + 0.156 m 绳索关节（`rope`） | 尚未人工签核，当前不进入正式池 |

物理与准入机制要点：

- **三层物理目录与指纹**：[DuelPhysicsCatalog](game/systems/physics/duel_physics_catalog.gd) 将参数拆分为赛道表面、9 类共享材质与逐件部件参数三层，并计算环境指纹与逐件物品指纹，支持在不改写固化文件的前提下加载调参草稿。
- **特殊物理行为**：[DuelMembrane](game/systems/physics/duel_membrane.gd) 为气球等带膜配置提供下落空气阻力与离地撞坡回弹；双截棍通过约束关节与 [DuelJointVisual](game/levels/duel/duel_joint_visual.gd) 呈现绳段连接。
- **多体候选准入**：13 件基础单体均配齐 16 个实战姿态（`<id>_gp_1` 至 `<id>_gp_16`）并直接进入正式池。多体候选（`SAMPLE_IDS`）须满足 [sample_signoffs.json](game/entities/items/sample_signoffs.json) 人工签核为 `confirmed`、物品与环境指纹和当前运行环境一致、且全部具名姿态零异常停稳，方可加入中档抽池。

### 赛道、计分与基础胜率

- **双轨赛道几何**：[DuelTrack](game/systems/physics/duel_track.gd) 定义每格 `1u = 0.25 m`，单轨宽 5u（1.25 m），双轨中心间距 1.5 m，终点黄板位于 `z = 35u`（8.75 m）。起跑区由半径 12.2u（3.05 m）、圆心角 84° 的弧面过渡至平直滑道，侧墙高 1.2 m。
- **停稳与计分**：[DuelRace](game/systems/physics/duel_race.gd) 以 60 Hz 步进，全部部件线速度低于 0.12 m/s 且角速度低于 0.5 rad/s 持续 27 步（或到达 480 步收尾上限）后结束。每轨取所有有效部件中前进距离 `s = clamp(anchor.z / 0.25, 0, 35)` 最大者的前导锚点计算距板值 `35 - s`，越小越好。撞击终点黄板仅打结果标记，仍按最终停点决胜。
- **同格判胜**：双方 `floor(s)` 相等且未取整值不同时进入 `SAME_CELL`，展示 2 位小数的前进距离，并按浮点原值分出胜负。
- **基础胜率表**：[winrates.json](game/systems/duel/winrates.json) 由 [generate_winrates.gd](game/tools/generate_winrates.gd) 在 60 Hz Jolt 环境下按固定配置 `jolt-baseline-v1` 采集 15 件物品各 2000 次基准姿态微扰单轨样本，经排序交叉计算 120 组配对（每组 4,000,000 对距离比较，平局各计半胜）。镜像对阵固定为 50% 对 50%。
- **胜率门禁与爆冷**：[DuelWinrates](game/systems/duel/duel_winrates.gd) 在启动时校验数据结构、镜像一致性、环境指纹、逐件物理与基准姿态哈希及总配置哈希。任一项失配时整表作废，正式入口自动隐藏胜率条与爆冷反馈。有效胜率下，胜方取整百分比 ≤ 30% 时触发「爆冷翻盘」徽章与提示音。

### 本机 AI 与公开信息边界

- **六种对手性格**：[DuelAi](game/systems/ai/duel_ai.gd) 实现 `CONSERVATIVE`（偏弱）、`AGGRESSIVE`（偏强）、`BALANCED`（均衡）、`TILT_AGGRESSIVE`（初始偏弱，落后加强强档）、`INERTIA`（预判玩家沿用上轮档位）与 `REVERSE`（预判玩家反转强弱）六种性格。AI 按剩余库存、公开比分、赛点与 7 件易波动物品动态调整权重，2:2 决胜局对弱 / 中 / 强档应用 1 / 1.3 / 1.6 权重倾斜。
- **严格暗选与信息隔离**：[DuelMatch](game/systems/duel/duel_match.gd) 在桌面开放前仅凭 AI 剩余库存、公开比分与历史记录确定本轮选物，绝不读取玩家当前拿取、待确认物品、朝向或手势。AI 的实战姿态在双方就绪亮牌时由独立随机流选定。
- **独立表演与情绪反馈**：[DuelPresentation](game/systems/presentation/duel_presentation.gd) 使用独立随机流生成对手昵称、程序化五官头像与桌面试拿动作（25% 不试拿，其余随机试拿 1–2 件，每段 0.7 秒），试拿目标与真实暗选完全无关。对手头像支持 8 种公开情绪（`calm`、`thinking`、`sweating`、`smug`、`confused`、`shocked`、`victory`、`defeat`），漫画气泡仅基于公开阶段、试拿演出与有效胜率生成文案。

### 交互操作、镜头与音频呈现

- **输入与防重**：[DuelPointerDedup](game/systems/input/duel_pointer_dedup.gd) 过滤模拟点击事件并隔离单指拖拽与辅助触控。桌面由 [DuelTabletopController](game/systems/input/duel_tabletop_controller.gd) 负责抓取与物理放置，[DuelDropZone](game/systems/input/duel_drop_zone.gd) 在纵向比例达 0.60 时点亮提示、达 0.80 时进入确认态。
- **旋转盘与准备甩转**：[DuelTrackball](game/systems/input/duel_trackball.gd) 提供 96 px 触控盘，内圈拖动执行相机相对翻转，外圈圆周拖动执行绕世界竖轴偏航，桌面端也支持方向键与 `Q` / `E` 步进旋转。准备阶段由 [DuelPrepController](game/systems/input/duel_prep_controller.gd) 负责落位平移，倒计时归零前最后 9 个物理步内的旋转手势会按上限 7.0 rad/s 转化为初始自旋角速度。键盘 `M` 切换静音（`VS` 与 `MATCH_RESULT` 除外），`F1` 在正式对局中显隐开发导航栏。
- **多机位镜头与像素化视口**：[DuelCameraRig](game/systems/presentation/duel_camera_rig.gd) 驱动四类镜头，包括由 [DuelMenuMontage](game/systems/presentation/duel_menu_montage.gd) 在独立物理空间预录的 15 秒 4 段菜单巡礼、0.95 秒桌面到发射区的弧线转场、具备 0.075 秒速度前视与领先侧倾并主动避让顶部 144 px HUD 的双轨跟拍，以及同格比较时的上下双 `SubViewport` 等比测距分屏。[DuelPixelViewport](game/systems/presentation/duel_pixel_viewport.gd) 以按设备像素比缩放的低分辨率离屏缓冲配合最近邻放大呈现复古玩具像素质感。
- **程序化音效与材质音色**：[DuelSounds](game/systems/audio/duel_sounds.gd) 与 [DuelAudioDirector](game/systems/audio/duel_audio_director.gd) 采用 22050 Hz 程序化合成全部 20 类交互提示音及 15 件物品的撞击与连续滑行材质音色，按接触速度变化实时调制并在停稳时淡出。背景音乐包含菜单与对阵循环（`champion_now`）、胜局（`victory_lap`）与败局（`game_over`）三首本地 MP3，缺失时自动回退合成提示音。静音为运行期内存状态，结算期间静音后解除静音不会补播过期结算乐。

## Design

[共同设计文档](DESIGN.md)沿用 Three.js 版的 Toy Arena Tactile 视觉体系，以 3D 场地与日常物品为视觉中心，用实体厚底区分可交互控件与扁平纯信息层。设计源文件来自 `nantas/slide-duel` 的 `eceabcda3d5e0512a2367f8a704bc647da2994a6`，更新时须同步核对 [DESIGN.md](DESIGN.md)、[完整规范](.impeccable/design-full.md)与[组件数据](.impeccable/design.json)。规范文档中的 CSS 与 TypeScript 路径属于 Web 源仓，Godot 工程按如下映射落地：

| 设计体系要素 | DESIGN.md / design.json 定义 | Godot 实现位置与方式 |
| --- | --- | --- |
| 18 色语义色板 | 主行动黄、赛场钴蓝、玩家天蓝、对手橙、胜绿、爆冷红、撞板紫、同格琥珀、深靛底与浅象牙面等 18 色 | [DuelVisuals](game/systems/presentation/duel_visuals.gd) 定义逐一对应的 18 组颜色常量，严格分离玩家天蓝与撞板亮紫 |
| 实体厚底与扁平信息 | 可点击按钮与决策卡带底部阴影厚边；信息栏、读数与事件胶囊保持扁平 | [DuelHudSkin](game/systems/presentation/duel_hud_skin.gd) 用 `depth()` / `button()` 绘制厚底按压层次，信息栏与徽章使用无厚底平面样式 |
| 字体与数字对齐 | Display / Headline 使用 Fredoka，Title / Body / Label / Caption 使用 Rubik，启用等宽数字 `tnum` | [DuelVisuals](game/systems/presentation/duel_visuals.gd) 加载 `game/assets/fonts/` 下的 `fredoka` 与 `rubik` 字体并配置 `tnum` 与中文子集回退；[DuelStageHud](game/systems/presentation/duel_stage_hud.gd) 按字号分层选字 |
| 界面组件与十阶段排版 | 记分顶栏、主次按钮、决策弹窗、事件胶囊与纯白漫画气泡 | [DuelHudSkin](game/systems/presentation/duel_hud_skin.gd) 提供 `ScoreRibbon`、`ComicBubble` 与手绘表情图标；[DuelStageHud](game/systems/presentation/duel_stage_hud.gd) 与 [DuelHud](game/levels/duel/duel_hud.gd) 组织十个阶段布局 |
| 头像与图标资产 | 8 态情绪表达、对手差异化外观与静音开关图标 | `adventurer_neutral.svg` 情绪图集配合程序化 `OpponentFace`（4 种肤色、15 种眉形、26 种眼形与眼镜组合）与 `duel_controls.svg` 控件图标 |
| 3D 卡通着色与占位回退 | 明快玩具质感与资产缺失回退 | [DuelVisuals](game/systems/presentation/duel_visuals.gd) 提供 4 档色阶 `toon_material()`；全部模型、贴图、艺术字、字体与音乐随工程提供，[duel_assets.json](game/assets/duel_assets.json) 登记 16 个 Blender 模型的 bpy 源与 GLB 契约，缺模时仍保留按碰撞体几何与渐变材质占位渲染的兜底能力 |

## Tooling & Verification Boundary

为支持物理调优、资产核对与回归验收，仓库内置统一预览壳与无头工具链。这些能力面向研发与验收，不构成面向玩家的正式玩法功能：

| 入口或工具 | 访问方式 | 用途与定位 |
| --- | --- | --- |
| 正式对局 | `duel_main`（默认） | 面向玩家的唯一正式产品入口（[main.tscn](game/scenes/main.tscn)） |
| 物理实验室 | `?case=physics_lab` | 1280×720 内部调参工作台，支持三层调参、9 个测试预设、基线与草稿 A/B 双轨对照、轨迹叠加与审阅队列（[physics_lab_playtest.gd](game/playtests/physics_lab_playtest.gd)） |
| 物品图鉴与音效板 | `?case=items` / `?case=items_tall` | 360×640 与 390×844 双竖屏对照页，集中查看十阶段静态 HUD 样例、13 件基础物品比例与碰撞结构、基准及 16 个实战姿态与材质音效（[items_playtest.gd](game/playtests/items_playtest.gd)） |
| 样例快测与冒烟 | `?case=duel_showcase` / `?case=smoke` | 固定种子对局演练（含热狗样品快测入口）与 2D 预览壳烟雾验证 |
| 本地 Web 预览服务 | `just preview` | 端口 8088 静态托管 Web 导出，并提供仅限本机同源的 `/api/tuning-draft` 草稿读写接口（[web_preview.py](scripts/web_preview.py)） |
| 无头校准、复跑与固化 | `just check replay` / `calibration` / `solidify` | 60 Hz 零容差投放复跑（[DuelReplay](game/systems/physics/duel_replay.gd)）、设计规范 §9 物理指标采集（[physics_calibration_report.gd](game/tools/physics_calibration_report.gd)）、胜率重算（[generate_winrates.gd](game/tools/generate_winrates.gd)）及调参固化签核闭环（[physics_solidify.py](scripts/physics_solidify.py)） |

## Constraints

- **纯本地无联网依赖**：正式对局、物理仿真、AI 决策、胜率校验与音效合成均在本地运行，不依赖远端服务器。
- **物理权威与展示解耦**：Jolt 60 Hz 模拟结果是比赛胜负与基础胜率统计的唯一权威；HUD 与镜头仅消费公开状态快照，不反向改写物理结果。
- **无障碍与减少动效**：支持 `prefers-reduced-motion`，在关闭脉动与转场淡入动效时保留全部交互能力、状态分辨（选中、锁定、即将释放）与结果信息。可见文字遵循 11 px 下限与 44×44 px 最小触控热区原则。
- **资产自包含与优雅降级**：16 个 Blender 模型、配套贴图、标题艺术字、字体与 BGM 均随本仓提供，检出后无需恢复外部资源；资源缺失时仍通过碰撞体几何占位与合成提示音保证完整可玩与物理计分一致，详见[物品与素材说明](docs/duel-assets.md)。
- **当前运行态与校准边界**：静音开关与跨场投放记录目前仅存内存，不落盘持久化；13 件基础物品已全部入池，[物理校准签核记录](docs/physics-signoff.md)中已完成 3 件正式品与 `hotdog` 样例的人工签核，但 [DuelItems](game/entities/items/duel_items.gd) 的 `PHYSICS_CONFIRMED_IDS` 常量当前仍为空，尚未作为基础池入场门槛。详细操作、记录字段与复跑方法见[双轨回合与投放记录](docs/duel-round.md)。
