# 双轨回合与投放记录

运行 `just play` 进入 360×640 的竖屏对局。先按[物品与素材说明](duel-assets.md)恢复本地模型。公开检出缺少受限素材时，入口按碰撞规格显示几何占位物，物理和计分仍可运行。

## 操作

1. 点「开始对决」。双方各拿到同一阵容的六件物品，弱、中、强各两件。AI 在桌面开放前选定物品，气泡和试拿动作只作演出。
2. 按住物品拖到底部确认区，松手后点「确认出战」。在桌面其他位置松手只会放下。确认前点「再想想」可改选。拿起时可用另一根手指转动旋转盘，内圈翻转，外圈绕竖轴旋转。鼠标可先点选，再转盘、拖选。
3. 双方就绪后亮牌。准备阶段继承确认朝向，可拖动物品调整位置，并继续转盘。首轮倒计时 8 秒，其余轮 5 秒，最后 9 个物理步内的甩转可带入初始自旋。归零时双轨同步释放。滑行画面下方是玩家，上方是对手。
4. 双方停稳后按距黄板的剩余距离 `35 - s` 计分，越小越好。碰板后仍按最终落点比较。若双方 `floor(s)` 相同且距离有别，双机位显示两位小数的前进距离，按未取整值决胜。完全同距时原轮重投，双方不消耗物品，不计分、不写入战绩。
5. 每个有效轮双方各消耗所选物品。普通结算可点「下一轮」或等待自动推进。先得 3 分即获胜，决胜同格先展示测距，再进总分。点「再来一场」更换昵称和至少一件物品，保留 AI 性格，也可返回菜单。

扬声器按钮或 `M` 可切换静音，对阵和终局画面除外。正式入口没有有效胜率表时，不显示胜率、爆冷徽章，也不播放爆冷提示。有效胜率换算成整数百分比后，胜方至多 30% 才算爆冷。

## 场景与物理

[入口](../game/scenes/main.gd)用[目录](../game/entities/items/duel_items.gd)提供的实战姿态资格和种子创建 [DuelMatch](../game/systems/duel/duel_match.gd)。桌面展示 `snapshot().player_remaining`，对手提示只用公开状态。亮牌后读取 `placement()`，继承玩家确认的朝向，并按对手物品和姿态 ID 还原三轴位置比例、四元数和初角速度。

[场景](../game/levels/duel/duel_arena.gd)在同一个 `World3D` 中管理双轨。[赛道](../game/systems/physics/duel_track.gd)以米为单位，每轨宽 1.25 m，中心相距 1.5 m，侧墙高 1.2 m。`frame()` 沿坡面定位，`distance_at()` 把水平坐标还原为坡面距离。半径 3.05 m、起始角 84° 的圆弧在水平投影约 12.13 u 处接入直道。每格按水平投影 0.25 m 绘制，挡板前沿位于 8.75 m。滑面和侧墙使用首尾封闭的三角网格。圆弧碰撞分 36 段，最大弦高误差小于 0.64 mm。台面内缩 6 mm 放置实心承托层，圆弧各段向相邻段延伸 0.1 m，防止订书机底座和书角卡入薄壳。直道上游端只延伸 0.02 m，减少接缝对滚动物品的阻挡。可见圆弧单独分为 84 段。

高速翻转时，细柄和长底座可能在一个物理步内进入滑面。模拟按实际碰撞弦面检查偏置球、圆角盒的八个支撑点和圆柱端面边缘。只沿法线移出超过 2 mm 的交叠量，保留接触余量。速度和接触冲量由 Jolt 求解。该修正不参与侧墙和终点的碰撞判定。

[刚体装配](../game/systems/physics/duel_body.gd)把单件建成一个刚体，零个关节。子形状按规格的 XYZ 欧拉角和偏移装配。每个子形状的质量按 `mass_weight` 分摊，缺省为 1，惯量按旋转后的三轴分量和平行轴定理累计。Jolt 使用原生摩擦、弹性和圆角边距。[乳胶软膜](../game/systems/physics/duel_membrane.gd)按材质启用二次下落阻力，离地后首次撞击坡面时按入射速度分配回弹，收尾时停用。展示网格只负责渲染。投放前，水平盒按当前旋转后的视觉包络和子形状并集给出各轴可用范围。

[双轨模拟](../game/systems/physics/duel_race.gd)为每轨保留一个常驻刚体。重投时清除旧形状、模型、速度和接触状态，保留物理体注册顺序。`release()` 锁住初态，下一物理步同时解冻。每秒 60 步，线速低于 0.12 m/s 且角速低于 0.5 rad/s 连续 27 步才冻结该轨。第 480 步起加速衰减水平速度和角速度。`telemetry()` 返回独立的位姿、锚点水平投影、速度、接触数和碰板标记。只有与终点实体挡板的接触冲量才会锁存碰板。每个刚体每步最多报告 128 个接触点。投放验证遇到触点数达到上限时会失败，避免侧墙和承托层的接触挤掉挡板记录。双轨均冻结后只发一次 `finished`，入口将双方最终投影和碰板标记交给对局结算。

## 投放记录

[DuelGame](../game/scenes/main.gd) 的 `session_records` 按结算顺序保留本次运行的全部尝试，包括完全同距的重投。`records` 只读取当前场次，进入重赛或返回菜单后为空。两者都是内存记录。以下取证命令另将记录写入本地文件。

| 字段 | 含义 |
| --- | --- |
| `seed`、`match_id`、`round_number`、`attempt` | 对局种子、场次、轮次、尝试序号。尝试序号跨场递增，完全同距后轮次不变 |
| `engine_version`、`physics_hz` | Godot 版本字符串和物理步频，正式入口要求 60 Hz |
| `confirmed_orientation`、`pose_source` | 玩家确认时的四元数和来源。正式对局为 `tabletop`，目录投放试验为 `fixture`。准备阶段调整后的姿态另见初态 |
| `initial[lane]` | 玩家为 0，对手为 1。包含 `item`、`fixture`、`transform`、`velocity`、`spin` 和 `ratios`，比例按横向、抬升、纵向排列 |
| `wall_hit_steps`、`wrapped_up`、`stop_steps` | 按轨记录首次碰板步号（从 1 开始，0 表示未碰板）、是否进入 8 秒收尾、停稳步数 |
| `final[lane]` | 终态位姿、速度和自旋、世界坐标计分锚点 `anchor_world`、投影 `s`、碰板标记 `hit_wall` 和接触数 `contacts` |

## 取证与复跑

从仓库根目录执行。截图取证前先暂存本次改动，或在干净的检出中运行。`--fixed-fps 60` 让无窗口验证以固定帧率推进。将命令中的 `<run_id>` 替换为对应命令输出的目录名。

```bash
just check unit
just lab capture duel --seed 17
just lab verify game/reports/playtests/duel/<run_id>
just lab playtest duel --headless --fixed-fps 60 -- --seed 17 --matches
just lab playtest duel --headless --fixed-fps 60 -- --seed 17 --acceptance
```

[对局取证](../game/playtests/duel_playtest.gd)的截图模式保存菜单、桌面、选中、准备、滑行、判分和下一轮七张图，附本次投放的 `round.bin`。`--matches` 从菜单连打两场，检查重赛换员、AI 决策、比分与库存、历史回流、镜头、教学和声音，再返回菜单。`--acceptance` 接着开补充对局，优先拖选尚未覆盖的物品。每件都通过双指旋转、确认、摆放检查、倒计时释放、滑行音色与计分。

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
| 需真人实机试玩 | 确认拖选和双指手感、镜头遮挡、同格读数、碰板反弹与收尾观感、AI 提示和设备听感。自动取证保留 `human_review=pending` |

截图、录音和二进制记录只保留在本地。
