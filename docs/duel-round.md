# 双轨回合与投放记录

运行 `just play` 进入对局菜单。横屏窗口将 360×640 的对局居中，长屏按实际宽高比排版。按 F1 可显示或隐藏开发导航。全部模型、贴图、背景音乐、艺术字与字体随工程提供，见[物品与素材说明](duel-assets.md)。资源缺失时入口按碰撞规格显示几何占位物，物理和计分仍可运行。

## 操作

1. 点「开始对决」。双方各拿到同一阵容的六件物品，弱、中、强各两件。AI 在桌面开放前选定物品，气泡和试拿动作只作演出。
2. 轻点物品，再点「朝向」选一种摆法。想试滑时，把物品拖过白线，等坡面亮起再松手。试滑不消耗物品。也可以直接把物品拖到底部黄色选区，松手后点「确认出场」锁定，或点「再想想」退回原槽。
3. 双方就绪后亮牌。准备阶段保留确认时的朝向，可以重新选姿态或拖动物品调整位置。首轮倒计时 8 秒，其余轮 5 秒。想给物品加自旋，在倒计时归零前快速划动物品。只有最后 9 个物理步（0.15 秒）内的甩动才会生效。归零时双轨同步释放，画面下方是玩家，上方是对手。
4. 双方停稳后按距黄板的剩余距离 `35 - s` 计分，越小越好。碰板后仍按最终落点比较。若双方 `floor(s)` 相同且距离有别，双机位显示两位小数的前进距离，按未取整值决胜。完全同距时原轮重投，双方不消耗物品，不计分、不写入战绩。
5. 每个有效轮双方各消耗所选物品。普通结算停留 2.5 秒后自动推进，同格比较停留 3.2 秒。先得 3 分即获胜，决胜同格先展示测距，再进总分。点「再来一场」更换昵称和至少一件物品，保留 AI 性格，也可返回菜单。

如果赛道出现穿壳或无效读数，本次投放不记分，也不写入战绩。点「重新投放」回到准备区，保留同一轮的物品、亮牌朝向和对手姿态，尝试序号加一。

扬声器按钮或 `M` 可切换静音，对阵和终局画面除外。正式入口没有有效胜率表时，不显示胜率、爆冷徽章，也不播放爆冷提示。有效胜率换算成整数百分比后，胜方至多 30% 才算爆冷。

### 朝向与试滑

点「朝向」展开五个按钮，从左到右依次是左、前、原样、后、右。选完后菜单保持展开，可以连续试摆。点空白处收起菜单，物品保留最后的摆法。直接拖动物品也会收起菜单，同一次拖动可以试滑或出场。

每次选择都从物品的标准姿态计算。连续点两次「左倒」只会侧倒一次，点「原样」可以复位。切换朝向不会给物品加自旋。从选物桌转到准备区时，镜头转过 180°。物品保持世界朝向，方向标记按当前画面更新。

| 摆法 | 适用物品 | 怎么试 |
| --- | --- | --- |
| 朝左、朝前、原样、朝后、朝右 | 麦克风、马桶搋子、小猪存钱罐、双截棍 | 横放或顺放，观察粗端或头部朝向对滚动的影响 |
| 左倒、前倾、原样、后倾、右倒 | 气球、马克杯、企鹅不倒翁、书本、海绵、纸团、便便毛绒玩具、热狗 | 左右各侧倒 90°，前后各倾 60°。试着把气球扎口换到另一侧，或让杯柄先接触坡面 |
| 左斜、前倾、原样、后倾、右斜 | 肥皂、订书机 | 左右各斜放 45° 时保持底面朝下，前后各倾 60° 时观察哪端先落地 |

只有实心橡胶球隐藏「朝向」，仍可拖动和甩转。桌面试滑坡为 25°，正式赛道从 84° 的弧顶起步。同一个起姿在两处可能有不同表现。

## 胜率与物品准入

[基础胜率](../game/systems/duel/winrates.json)描述两件物品从基准姿态自然投放的相对成绩。亮牌时展开，准备阶段收窄保留。镜像对阵固定显示双方各 50%。玩家的实际摆放、甩动、对手性格和本轮成绩都不会改变这张表。

[生成器](../game/tools/generate_winrates.gd)采用 Web 版的日常统计口径，用 Godot 4.8 的 Jolt 引擎对 15 件物品各采集 2,000 次固定种子的微扰投放，再按排序后的终点距离计算 120 组配对。每组比较 4,000,000 对距离，完全同距各计半胜。模拟总量为 30,000 次单轨投放。这里的比较次数不能视作独立的双轨实战次数。

```bash
just play --headless --fixed-fps 60 -s res://tools/generate_winrates.gd
just play --headless --fixed-fps 60 -s res://tools/generate_winrates.gd -- --probe hotdog 264
```

第一条命令复用 `game/reports/winrates/` 中指纹一致的缓存，重采缺失或失效的物品，并生成和读回胜率表。第二条单独观察一个慢判停样本，不改写统计。修改赛道、物理参数或基准姿态后重新运行第一条命令。缺项、异常、物理配置过期时，正式入口隐藏胜率及相关的爆冷反馈。

基础池包含 13 件单体。热狗和双截棍加入中档的条件是[人工签核](physics-signoff.md)通过、物品与环境指纹仍然匹配，并且各自的具名姿态全部无异常判停。运行 `just check solidify status` 会同步刷新[游戏内的签核依据](../game/entities/items/sample_signoffs.json)。未获准入的物品仍可在 `?case=duel_showcase` 试玩双截棍，或在 `?case=duel_showcase&sample_mode=hotdog` 试玩热狗。演示局不会写入签核。

## 场景与物理

[入口](../game/scenes/main.gd)用[目录](../game/entities/items/duel_items.gd)提供的实战姿态资格和种子创建 [DuelMatch](../game/systems/duel/duel_match.gd)。桌面展示 `snapshot().player_remaining`，对手提示只用公开状态。亮牌后读取 `placement()`，继承玩家确认的朝向，并按对手物品和姿态 ID 还原三轴位置比例、四元数和初角速度。

[场景](../game/levels/duel/duel_arena.gd)在同一个 `World3D` 中管理双轨。[赛道](../game/systems/physics/duel_track.gd)以米为单位，每轨宽 1.25 m，中心相距 1.5 m，侧墙高 1.2 m。`frame()` 沿坡面定位，`distance_at()` 把水平坐标还原为坡面距离。半径 3.05 m、起始角 84° 的圆弧在水平投影约 12.13 u 处接入直道。每格按水平投影 0.25 m 绘制，挡板前沿位于 8.75 m。圆弧分 36 段，物品由沿切线放置的实心盒承托。承托面内缩 2 mm，与穿透恢复的接触余量一致。相邻端沿切线各延伸 0.5 m，直道上游端也一样，让端棱埋在坡面下。封底三角网格的上表面在弧段内缩 40 mm，接近直道时保持直道标高。这样薄底物品不易撞上承托盒的端面或弧段网格的内边。侧墙仍为闭合网格。可见圆弧单独分为 84 段。

起点后墙、挡板上延、水平顶盖和侧墙上方的补面仅参与碰撞。顶盖位于起点以上 1.2 m。只有可见黄板对应的实体挡板产生碰板标记。空气墙排在双轨常驻刚体之后注册，保持 Jolt 原有求解顺序。试验初速在一步内能跨越墙厚时，发射端启用连续碰撞检测。

高速翻转时，细柄和长底座可能在一个物理步内进入滑面。模拟按实际碰撞弦面检查偏置球、圆角盒的八个支撑点和圆柱端面边缘。只沿法线移出超过 2 mm 的交叠量，保留接触余量。速度和接触冲量由 Jolt 求解。该修正不参与侧墙和终点的碰撞判定。

[组合体规格](../game/systems/physics/duel_assembly.gd)将 13 件基础物品各映射为一个部件。热狗由面包和香肠组成。面包用窄底和两侧抬高的支撑面近似[拱形截面](toy-art-study.md#热狗和双截棍的分体运动)，红肠使用横向胶囊。双截棍的两根棍身以绳索关节连接。[刚体装配](../game/systems/physics/duel_body.gd)供桌面、菜单录制、正式对局和复跑共用。几何缓存按质心与子形状值复用包围盒、体积、表面积、配重总和与单位惯量。体积和表面积按子形状求和，重叠处重复计入。每种材质以目录中第一件对应物品为参照，未指定质量时按体积比换算，显式质量保留原值。线阻力和角阻尼按单位质量表面积相对参照物的比例缩放。桌面使用原生线阻尼，赛道关闭原生线阻尼并分轴处理空阻，两处都替换世界阻尼。子形状按规格的 XYZ 欧拉角和偏移装配。每个子形状的质量按 `mass_weight` 分摊，缺省为 1，惯量按旋转后的三轴分量和平行轴定理累计。Jolt 使用原生摩擦、弹性和圆角边距。[乳胶软膜](../game/systems/physics/duel_membrane.gd)按材质启用二次下落阻力，离地后首次撞击坡面时按入射速度分配回弹，收尾时停用。展示网格只负责渲染。投放前，水平盒按当前旋转后的视觉包络和子形状并集给出各轴可用范围。

[双轨模拟](../game/systems/physics/duel_race.gd)为每轨保留一个常驻刚体。重投时清除旧形状、模型、速度和接触状态，保留物理体注册顺序。`release()` 锁住初态，下一物理步同时解冻。每秒 60 步，线速低于 0.12 m/s 且角速低于 0.5 rad/s 连续 27 步才冻结该轨。第 480 步起加速衰减水平速度和角速度。`sampled(step, lanes)` 在第 0 步记录刚释放的初态。此后每个物理步先同步采集两轨的位姿、世界质心、锚点水平投影、线速、角速、接触、碰板和停稳计数，再冻结停稳轨并施加下一步阻力。`telemetry()` 可随时读取当前状态。只有与终点实体挡板的接触冲量才会锁存碰板。每个刚体每步最多报告 128 个接触点。投放验证遇到触点数达到上限时会失败，避免侧墙和承托层的接触挤掉挡板记录。双轨均冻结后只发一次 `finished`，入口将双方最终投影和碰板标记交给对局结算。

## 投放记录

[DuelGame](../game/scenes/main.gd) 的 `session_records` 按结算顺序保留本次运行的全部尝试，包括完全同距的重投。`records` 只读取当前场次，进入重赛或返回菜单后为空。两者都是内存记录。以下取证命令另将记录写入本地文件。

| 字段 | 含义 |
| --- | --- |
| `seed`、`match_id`、`round_number`、`attempt` | 对局种子、场次、轮次、尝试序号。尝试序号跨场递增，完全同距后轮次不变 |
| `engine_version`、`physics_hz`、`fingerprint` | Godot 版本、60 Hz 物理步频和 SHA-256 指纹。指纹覆盖引擎构建、物理后端、重力、赛道、判停、材质、软膜和组合体规格 |
| `confirmed_orientation`、`pose_source` | 玩家确认时的四元数和来源。正式对局为 `tabletop`，目录实战姿态试验为 `fixture`。双侧裸放为 `baseline_fixture`，单轨为 `single`。准备阶段调整后的姿态另见初态 |
| `initial[lane]` | 玩家为 0，对手为 1。包含 `item`、`fixture`、`transform`、`velocity`、`spin` 和 `ratios`，比例按横向、抬升、纵向排列 |
| `wall_hit_steps`、`wrapped_up`、`stop_steps` | 按轨记录首次碰板步号（从 1 开始，0 表示未碰板）、是否进入 8 秒收尾、停稳步数 |
| `final[lane]` | 终态位姿、速度和自旋、世界质心 `center_world`、世界计分锚点 `anchor_world`、投影 `s`、碰板 `hit_wall`、接触数 `contacts`、空气墙接触数 `air_contacts`、撞击速度 `impact_speed`、停稳计数 `quiet`、停稳与收尾标记 |

## 物理实验室与逐步对比

运行 `just preview`，打开 `?case=physics_lab` 进入[物理实验室](../game/playtests/physics_lab_playtest.gd)。预设可写成 `?case=physics_lab&preset=nunchaku`。分别选择蓝轨、橙轨的物品，选择 `baseline` 双侧裸放或一组 `gameplay` 实战姿态，点「按选择投放」。点「同初态复跑」会还原上次的两侧位姿、线速和角速。「加载投放记录」可读单条投放或导出的轨迹。正式对局仍只接受已验证的 AI 实战姿态。程序内用 `DuelRace.prepare_single(id, pose)` 准备单轨，再调用同一个 `release()`。

以下命令以同一批投放对比三个入口。把 `<run_id>` 替换为整场取证生成的目录名，也可以把清单路径换成一条投放的 `.bin` 路径。输出目录须为新目录。省略 `--out` 时自动在 `game/reports/physics_replay/` 下新建目录。

```bash
records=game/reports/duel_acceptance/<run_id>/manifest.json
out=game/reports/physics_replay/<run_id>
just check replay "$records" --out "$out/headless"
just check replay "$records" --official --out "$out/official" --compare "$out/headless"
just play --headless --fixed-fps 60 res://playtests/physics_lab_playtest.tscn -- --replay "$records" --out "$out/lab" --compare "$out/headless"
```

[无窗口入口](../game/tools/physics_replay.gd)只创建赛道和模拟所需节点。`--official` 挂载正式场景和模型，实验室走同一套场景装配。三者均从已锁定的初态运行，不抽牌、不重选姿态。复跑调用 `DuelMatch.measure()` 判定单轮结果，实战由 `DuelMatch.settle()` 调用它并更新库存、比分和历史。

每条 `*.trace.bin` 通过 Godot 的 `FileAccess.get_var()` 读取，包含 `fingerprint`、从第 0 步起连续的 `samples`、终态记录 `record` 和单轮结果 `result`。`report.json` 汇总指纹、容差、每轮判停和结果，以及模拟步数和吞吐量。计时从装配到停稳，包含逐步采样，排除进程启动、文件读写和对比。

[对比器](../game/systems/physics/duel_replay.gd)限定同平台、同构建、同指纹。固定步模拟和原生二进制无需十进制舍入，数值容差为 0。缺少轨迹、步样本或指纹不符会以非零状态退出。首个差异包含步号、轨号、字段、期望值和实测值，轨号 `-1` 表示整步或整局。旧投放没有逐步轨迹或指纹时，复跑仍核对原有的全部字段。逐步对比需从相同初态重新导出两份轨迹。

## 取证与复跑

从仓库根目录执行。截图取证前先暂存本次改动，或在干净的检出中运行。`--fixed-fps 60` 让无窗口验证以固定帧率推进。将命令中的 `<run_id>` 替换为对应命令输出的目录名。

```bash
just check unit
just preview
just play --headless --fixed-fps 60 res://playtests/duel_playtest.tscn -- --seed 17 --matches
just play --headless --fixed-fps 60 res://playtests/duel_playtest.tscn -- --seed 17 --acceptance
```

[对局取证](../game/playtests/duel_playtest.gd)的截图模式保存菜单、桌面、选中、准备、滑行、判分和下一轮七张图，附本次投放的 `round.bin`。`--matches` 从菜单连打两场，检查重赛换员、AI 决策、比分与库存、历史回流、镜头、教学和声音，再返回菜单。`--acceptance` 接着开补充对局，优先拖选尚未覆盖的物品。逐件检查朝向入口、确认、摆放、倒计时释放、滑行音色与计分。

两个整场模式都输出到 `game/reports/duel_acceptance/<run_id>/`。`manifest.json` 的 `matches` 保存每场阵容、比分和战绩，`attempts` 逐次列出结果和记录文件，`items` 用玩家物品 ID 索引首次投放。文件名包含物品 ID、场次、轮次和尝试序号。

[投放验证](../game/playtests/duel_trials.gd)可批量检查实战姿态或读取单条记录。批量试验检查首帧接触、越界、穿透和判停，只报告碰板次数。每件的第一组姿态还会原地复跑。记录写入 `game/reports/duel_trials/`，不涉及场次或轮次。单条复跑从两侧初态重新模拟，逐项核对原记录，旧版 `round.bin` 只比较当时已有的字段。复跑需保持代码、物品配置、Godot 构建和刚体注册顺序一致。跨平台和跨版本的一致性尚未验证。

```bash
just play --headless --fixed-fps 60 -s res://playtests/duel_trials.gd
just play --headless --fixed-fps 60 -s res://playtests/duel_trials.gd -- --replay res://reports/playtests/duel/<run_id>/round.bin
for f in game/reports/duel_acceptance/<run_id>/*.bin; do
  just play --headless --fixed-fps 60 -s res://playtests/duel_trials.gd -- --replay "res://${f#game/}" || exit 1
done
```

| 证据类型 | 可判断的行为 |
| --- | --- |
| 自动回放 | 查看 `attempts` 中的 `rebound` 和 `wrapped_up`，分别定位碰板后反向运动、持续滚动进入收尾的记录。AI 隔离需重跑整场模式，按种子和公开战绩独立核对选择。[桌面测试](../game/tests/unit/duel_tabletop_test.gd)另比较不同私有操作下的 AI 选物和姿态 |
| 手工输入结算 | 整场模式另向 `DuelMatch.settle()` 输入同格、决胜同格和完全同距的距离，检查比分、阶段、库存与历史。结果标在 `manual_settlement`，这三种输入不生成物理记录 |
| 需真人实机试玩 | 确认单指点选、拖放和甩转手感、镜头遮挡、同格读数、碰板反弹与收尾观感、AI 提示和设备听感。自动取证保留 `human_review=pending` |

截图、录音和二进制记录只保留在本地。
