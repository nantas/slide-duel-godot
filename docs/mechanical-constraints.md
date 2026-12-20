# 多刚体与机械约束

本工程在不修改官方 Godot 4.8 与 Jolt 3D 二进制的前提下，由第 1 层混合约束模块统一驱动对标 Roblox 的 13 类机械约束与多刚体装配。架构决策见 [ADR 0005](adr/0005-hybrid-mechanical-constraint-engine.md)。

## 入口与模块职责

- **共享目录与门禁真源**。[物理目录 Schema](../game/entities/items/physics_catalog.schema.json) 定义 `schema_version` 2 的物品约束字段、双附件帧、执行器与可视参数白名单，同时保留 `supported_schema_versions: [1, 2]`。[DuelPhysicsCatalog](../game/systems/physics/duel_physics_catalog.gd)、[调参固化工具](../scripts/physics_solidify.py) 和 [五维架构门禁](../scripts/check_architecture.py) 共用该契约校验目录与草稿。
- **第 1 层混合约束核心**。
  - [DuelConstraintSpec](../game/systems/physics/duel_constraint_spec.gd) 解析 13 类约束规格、右手正交双附件帧、无界 `INF` 力与扭矩上限、五桶可组合性矩阵及确定性指纹元组。
  - [DuelJointBridge](../game/systems/physics/duel_joint_bridge.gd) 是全仓唯一允许调用 `*Joint3D.new(` 的适配器，封装 Jolt 原生 `PinJoint3D`、`ConeTwistJoint3D`、`HingeJoint3D` 与 `Generic6DOFJoint3D` 的轴向、限位符号、速度马达及 `set_angular_target_rotation` 位置伺服。
  - [DuelConstraintSolver](../game/systems/physics/duel_constraint_solver.gd) 在 60 Hz 固定步长执行 Catto 软约束累积冲量、确定性 PGS 冲量求解、绞盘状态机、分层限位反弹、球窝摩擦与残差停稳监控。
  - [DuelConstraintEngine](../game/systems/physics/duel_constraint_engine.gd) 管理每条赛道的约束生命周期、`set_enabled` 动态启停、部件对免碰撞引用计数台账与约束事件队列。
- **装配、竞速与零容差回放**。[DuelAssembly](../game/systems/physics/duel_assembly.gd) 将目录部件与约束编译为 `AssemblySpec`。[DuelRace](../game/systems/physics/duel_race.gd) 在独立 `World3D` 中按固定步推进多刚体与约束求解、采样遥测并执行部件计分策略。[DuelReplay](../game/systems/physics/duel_replay.gd) 按部件 ID 与约束 ID 做两阶段零容差轨迹比对，同时兼容历史 `round.bin` 单体记录和早期无 `constraints` 字段的多体记录。
- **第 3 层表现、音频与资产管线**。[DuelJointVisual](../game/levels/duel/duel_joint_visual.gd) 按右手正交基渲染链环、连杆、螺旋弹簧、扭转弹簧和锚点标记。[DuelModelRig](../game/levels/duel/duel_model_rig.gd) 挂载分部件网格与关节可视件，并提供 `inspect_parts_binding` 核对模型节点与物理部件的一致性。[DuelAudioDirector](../game/systems/audio/duel_audio_director.gd) 按赛道与约束 ID 隔离节流绳索拉直与撞限位音效。[Blender 导出校验](../scripts/blender_export.py) 支持约束部件对间隙豁免 `constraint_clearance_exemptions` 和附件锚点右手正交检查 `validate_attachments`。
- **原型与交互验证入口**。[DuelConstraintPrototypes](../game/systems/physics/duel_constraint_prototypes.gd) 提供全部 13 类约束的独立双体原型，挂入 [物理实验室](../game/playtests/physics_lab_playtest.gd) 的单物体验证下拉菜单与 [Web 预览壳](../game/scenes/preview_shell.gd)，不进入正式对局物品池。

## 13 类机械约束对照

| 约束类型（`kind`） | 对标 Roblox 约束 | 执行路径 | 自由度与作用方式 | 常用参数 |
| --- | --- | --- | --- | --- |
| `ball_socket` | `BallSocketConstraint` | `PinJoint3D` 或 `ConeTwistJoint3D` + PGS 摩擦与反弹 | 锁 3 个平动自由度，保留球面旋转、锥角限位与扭转上下限 | `limits_enabled`、`upper_angle`、`twist_limits_enabled`、`twist_lower_angle`、`twist_upper_angle`、`max_friction_torque`、`restitution` |
| `hinge` | `HingeConstraint` | `HingeJoint3D` 或 `Generic6DOF` + 反弹 | 单轴旋转，支持角度上下限、角速度马达与角度位置伺服 | `limits_enabled`、`lower_angle`、`upper_angle`、`angular_actuator`、`restitution` |
| `prismatic` | `PrismaticConstraint` | `Generic6DOF` + 反弹 | 沿主轴单轴滑动并锁定相对旋转，支持行程限位、线性马达与位置伺服 | `limits_enabled`、`lower_limit`、`upper_limit`、`linear_actuator`、`restitution` |
| `cylindrical` | `CylindricalConstraint` | 正交走 `Generic6DOF`，斜轴走 PGS + 角向 `Generic6DOF` | 允许滑动轴与旋转轴按 `inclination_angle` 斜交，平动与旋转可独立驱动 | `inclination_angle`、`limits_enabled`、`lower_limit`、`upper_limit`、`linear_actuator`、`angular_actuator`、`restitution` |
| `spring` | `SpringConstraint` | Catto 累积冲量 PGS | 沿双锚点连线按胡克定律与阻尼施加拉压弹力，支持最短与最长硬限位 | `free_length`、`stiffness`、`damping`、`max_force`、`limits_enabled`、`min_length`、`max_length` |
| `torsion_spring` | `TorsionSpringConstraint` | Catto 累积冲量 PGS | 仅施加使两附件坐标系恢复对齐的三维轴角恢复力矩与阻尼，不锁平动，常与 `hinge` 或 `ball_socket` 组合 | `stiffness`、`damping`、`max_torque`（兼容别名 `max_force`，二者互斥）、`limits_enabled`、`max_angle`、`restitution` |
| `universal` | `UniversalConstraint` | 锚点锁平动 + Cardan PGS | 锁定双锚点重合，维持 `frame_a` 的 Y 轴与 `frame_b` 的 Z 轴正交（`asin(dot(ya, zb)) == 0`）并支持最大折角 | `limits_enabled`、`max_angle`、`restitution` |
| `rope` | `RopeConstraint` | 单侧 PGS + 绞盘状态机 | 间距小于绳长时零拉力，拉直时施加单侧冲量并触发 `rope_taut`，启用绞盘时按目标绳长与力上限收放（力上限堵转触发 `winch_stall`） | `length`、`restitution`、`winch_enabled`、`winch_target`、`winch_speed`、`winch_force`、`winch_responsiveness` |
| `rod` | `RodConstraint` | 双侧定距 + 双端锥角 PGS | 刚性保持双锚点定长拉压不变，可选限制连杆相对两端主轴的最大摆角 | `length`、`limits_enabled`、`limit_angle0`、`limit_angle1` |
| `plane` | `PlaneConstraint` | `Generic6DOF` | 锁定 `frame_a` 主轴（法向 X）位移，放开切平面 YZ 二维自由滑移与全旋转 | `align_on_mount`、`frame_a`、`frame_b` |
| `weld` | `WeldConstraint` | `Generic6DOF` | 忽略附件帧旋转偏置，按挂载或重启用时刻两刚体当前的相对位置和朝向原地锁死 6 个自由度 | `exclude_collision`、`visual` |
| `rigid` | `RigidConstraint` | `Generic6DOF` | 强制 `frame_b` 与 `frame_a` 的原点和三轴完全重合对齐并锁死 6 个自由度；`align_on_mount` 为 `true` 时挂载即对齐，为 `false` 时保留初态由物理求解拉回对齐 | `align_on_mount`、`frame_a`、`frame_b` |
| `no_collision` | `NoCollisionConstraint` | 免碰撞台账 | 不施加任何力或冲量，仅登记两部件间的碰撞豁免引用计数 | `part_a`、`part_b`、`enabled` |

## 双附件帧与可组合性规则

每条约束通过 `frame_a` 和 `frame_b` 描述在 `part_a` 与 `part_b` 局部空间中的附件坐标系。两个附件帧均须为右手正交基（行列式 `det == +1`），支持以下四类输入：

1. `origin` 加默认单位基。
2. `origin` 加主轴 `axis` 与次轴 `secondary_axis`（引擎校验非零且不共线后施密特正交化，第三轴取 `cross(x, y)`）。
3. `origin` 加显式 `basis` 三列矩阵。
4. `origin` 加单位四元数 `quaternion`。

同一对无序部件 `{part_a, part_b}` 上挂载多条约束时，`DuelConstraintSpec.validate_constraints` 按五个功能桶做同桶冲突校验，不同桶之间允许叠加（如 `ball_socket` + `torsion_spring`、`hinge` + `rope`、`plane` + `spring`、`no_collision` + `spring`），校验失败时整组原子拒绝挂载：

- `K`（运动学几何硬约束 `K_BUCKET`）：`ball_socket`、`hinge`、`prismatic`、`cylindrical`、`universal`、`rod`、`plane`、`weld`、`rigid`。同一部件对至多允许 1 条 `K` 桶约束，唯一例外是 `plane` 与 `rod` 允许同对组合。
- `F_lin`（线弹力）：`spring`，同一部件对至多允许 1 条。
- `F_ang`（角弹力）：`torsion_spring`，同一部件对至多允许 1 条。
- `U`（单侧距离约束 `U_BUCKET`）：`rope`，同一部件对至多允许 1 条。
- `C`（纯免碰撞声明 `C_BUCKET`）：`no_collision`，同一部件对至多允许 1 条。

所有声明 `exclude_collision: true` 的约束与独立的 `no_collision` 约束共享同一个 `_CollisionPairLedger`。动态调用 `DuelConstraintEngine.set_enabled(id, enabled)` 切换启停时，台账按 `2 → 1 → 0` 引用计数增减，并在每次原生 `Joint3D` 创建或释放后调用 `reassert_all()` 重新写入 `add_collision_exception_with`，防止引擎底层清空关节对的碰撞豁免。

## 60 Hz 混合求解、判停与指纹

每步固定物理帧 `dt = 1.0 / 60.0` 按固定顺序推进：

1. **积分前预步（`pre_step`）**。推进马达速度斜坡、伺服目标与绞盘绳长，采集 PGS 前相对速度（供 `rope` 与斜轴 `cylindrical` 限位反弹使用），执行带 Baumgarte 位置偏置的 PGS 迭代与 Catto `gamma/beta` 软约束冲量，再采集 Jolt 前入射速度并把伺服与马达目标同步到 `DuelJointBridge`。
2. **Jolt 原生步进**。求解刚体接触流形与原生 `PinJoint3D`、`ConeTwistJoint3D`、`HingeJoint3D`、`Generic6DOFJoint3D` 约束。
3. **积分后校正（`post_step`）**。执行纯速度级投影（Baumgarte 偏置设为 `0.0`，不向静止刚体注入伪速度）、限位恢复系数 `restitution` 反弹（触发 `limit_hit`）、球窝三维库仑摩擦以及视图与残差刷新。

赛道判停同时检查刚体速度与约束残差。线拉伸残差 `_max_stretch` 须 `<= 5e-3` 米（覆盖 `rope`、`rod`、斜轴 `cylindrical`、`plane`、`weld`、`rigid`），角残差 `_max_angular_error` 须 `<= 2.5e-2` 弧度（覆盖 `weld`、`rigid`、`rod` 双端锥角超限、`torsion_spring` 最大角超限及 `universal` 正交十字轴 Cardan 残差）。含连续速度马达的物品默认采用 `motor_settle_policy = "coast_on_wrap"`，进入 `WRAP_STEP` 收尾阶段后自动归零马达驱动以便平顺停稳；声明 `"hold_on_wrap"` 时在收尾期继续维持驱动。

多刚体计分默认采用 `scoring_policy = "leading_part"`（取未出界部件的最大前进距离 `s`），也可在物品目录设置 `scoring_policy = "part"` 与 `scoring_part_id` 指定计分部件。当三个策略字段均为默认值且未声明 `constraints` 时，`DuelPhysicsCatalog.item_fingerprint` 与既有 15 件物品的 v1 指纹及 [物理校准签核记录](physics-signoff.md) 逐字节一致；任一策略偏离默认值或新增约束时，指纹自动混入新配置使旧回放与签核按影响面精确失效。

## 验证入口

- **单元测试**。运行 `just check unit game/tests/unit/duel_constraints_test.gd` 验证 Schema v2 校验、五桶组合矩阵、全部 13 类约束物理行为、动态启停引用计数、双独立 `World3D` 零容差回放、15 件基线指纹兼容以及 13 类单物体验证原型停稳。
- **架构与脚本门禁**。运行 `just check architecture`、`just check scripts` 和 `just check solidify status` 核对唯一 `*Joint3D` 工厂边界、Schema v2 同步、约束 diff 归因与签核状态。
- **Web 预览单物体验证**。运行 `just preview` 后在浏览器打开 `http://127.0.0.1:8088/?case=hub` 或直达 `http://127.0.0.1:8088/?case=physics_lab&mode=single&item=proto_spring`，在顶部「单物体验证」模式与物品下拉菜单中切换 13 类约束原型、四档投放姿态及正交或跟拍镜头，实时查看锚点间距、夹角、峰值超长和关节可视件表现。
