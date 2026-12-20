# ADR 0005 混合机械约束引擎

## 状态

已接受。

## 决策

机械约束统一按物理目录 Schema v2 的 `items.<item_id>.constraints` 数组声明，以稳定 ID、约束类型、双附件帧和两端部件标识描述。门禁固定允许 13 种机械约束类型，并要求每条约束的两端存在且不形成自环。

运行时在第 1 层 `game/systems/physics/` 采用混合约束引擎：`DuelJointBridge` 作为全仓唯一允许实例化 `*Joint3D` 的内部适配器封装 Jolt 原生关节，`DuelConstraintSolver` 以 60 Hz 耦合杠杆臂 PGS 冲量承担 3D 距离弹簧、扭簧、单侧绳索与绞盘、双侧定长杆与倾角限位、斜角圆柱投影、万向节正交以及限位恢复反弹与球窝摩擦，`DuelConstraintEngine` 以稳定部件索引维护碰撞例外引用计数台账。

## 依据

统一目录契约让无头回放、调参固化和五维架构门禁共享同一套字段定义。`supported_schema_versions: [1, 2]` 使未声明 `constraints` 的既有 v1 单体物品目录和签核指纹逐字节保持不变，同时让新增多部件约束的变化以 `constraint:<id>` 精确归因到受影响端点部件。混合求解既保留 Jolt 原生刚性关节的流形稳定性，也补齐 Jolt 节点层未暴露的机械约束语义且不触发 Jolt 不支持参数告警。

## 影响

`physics_catalog.schema.json` 升级为 Schema v2 并兼容 `schema_version` 1 与 2：纯单体条目保持既有指纹不变，声明 `constraints` 的条目遵循 13 类约束字段白名单。任何在 `duel_joint_bridge.gd` 之外实例化 `*Joint3D` 的脚本（含 `duel_race.gd`）均由架构门禁拦截。新增或调整约束类型须同步更新目录 Schema、门禁与本 ADR；调参固化把新增、修改或删除的约束记录在 `constraints` diff 中，并仅将 `constraint:<id>` 传播到该约束连接的端点部件。
