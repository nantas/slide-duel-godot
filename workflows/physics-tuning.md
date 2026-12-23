# 物品物理调优与固化

需要调整单体或多刚体物品的物理手感、收敛或扩展共享材质预设、调整赛道静态表面并登记逐件人工确认时，按此流程执行。单测与跨入口复跑见[检查与单测](checks.md)，实机录屏与截图取证见[录制验收证据](recording.md)。

1. **核对共享真源**。全部运行参数由[物理目录](../game/entities/items/physics_catalog.json)统一驱动。`game/entities/items/physics_catalog.schema.json` 是 GDScript 与 Python 共享字段、13 类机械约束白名单及必需赛道面的真源（兼容 `schema_version` 1 与 2）。目录由 `DuelPhysicsCatalog` 及其 `CatalogStore` 读取、校验并提供给物理系统，无头校准与回放工具通过 `DuelToolSupport` 解析参数并聚合分布指标。`materials` 承载跨物品共享材质，`items.<id>.parts.<part>` 承载单物品或多刚体各部件，`items.<id>.constraints` 及物品级策略字段（`scoring_policy`、`scoring_part_id`、`motor_settle_policy`）承载多刚体机械约束与计分收尾策略，`track_surfaces` 承载 `deck`、`wall` 和 `stop` 的赛道面。[多刚体与机械约束](../docs/mechanical-constraints.md)
2. **启动预览并调试草稿**。运行 `just preview` 启动本机预览服务，打开 `http://127.0.0.1:8088/?case=physics_lab`。验证技能可用隔离端口和 `SLIDE_DUEL_WEB_PREVIEW_ROOT` 启动同源服务。服务提供 `/healthz`、`/api/tuning-catalog`、`/api/tuning-baseline` 和 `/api/tuning-draft`。默认使用同品双轨 A/B 模式，蓝轨运行已固化基线，橙轨运行当前草稿，并叠加前后 3D 轨迹；也可切换顶部「单物体验证」模式或打开 `?case=physics_lab&mode=single&item=proto_spring` 在单轨下拉菜单中逐一核验 13 类机械约束原型。按部件调整参数，用 `Space` 同初态重放、`←` 与 `→` 切换姿态、`Z` 撤销、`C` 切换镜头。满意后保存草稿。
3. **扫描影响面并固化参数**。先运行 `just check solidify impact` 只读查看变动字段与受影响的物品及部件清单（新增、修改或删除约束会记录在 `constraints` 差异中，并以 `constraint:<id>` 精确归因到该约束连接的两端部件 `part_a` 与 `part_b`）。确认无误后运行 `just check solidify solidify`。工具会先校验字段与约束白名单，再用临时候选目录对受影响物品运行无头 §9 前后指标对比。全部通过后才原子提交物理目录、留存改前快照、写入审阅摘要并清空已固化草稿。校验或无头校准失败时原配置与草稿保持不变。
4. **按审阅队列逐件回归确认**。打开固化输出中的本机链接或局域网审阅队列链接 `review_lan_url`（`http://<lan-ip>:8088/?case=physics_lab&review=<受影响物品>&compare=baseline`）。交人工审阅时，按[UI Hub 呈现与外链规范](../specs/reporting.md#ui-hub-呈现与外链规范)发布 `physics-signoff-<batch>` 决策卡，在顶层 `links` 中提供 `review_lan_url` 并附受影响物品的 §9 指标对比表。预览服务读取磁盘最新配置与改前快照，无需重新导出 Web 包。蓝轨运行固化前版本，橙轨运行本次固化版本。修改共享材质时逐件核对全部引用该材质的物品与多刚体部件，修改赛道静态面时核对全部受影响表现。
5. **登记签核与刷新失效状态**。收到人工在 UI Hub 卡片或当面给出的确认、待验或退回结论后，对各物品运行 `just check solidify signoff <item_id> --decision <confirmed|pending|rejected> --note "<结论>"`，自动写入签核记录，不手抄指纹。运行 `just check solidify status` 按环境指纹和逐物品指纹刷新状态。
6. **验证并按授权交付**。固化后运行 `just check affected` 核对物理单测、脚本测试、架构和标点检查。需要全量 §9 分布表时运行 `just check calibration`。修改 GDScript 后运行 `just preview` 刷新离线 Web 包。提交、推送或更新工单前按[授权规范](../specs/authorization.md#须经授权的操作)取得授权。

如果页面保存草稿返回错误，先检查 `/healthz` 与 `/api/tuning-draft`。验证技能会在隔离运行目录中保存并清理草稿，不会修改默认 `8088` 服务的状态。
