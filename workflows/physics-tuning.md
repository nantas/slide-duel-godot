# 物品物理调优与固化

需要调整单体或多刚体物品的物理手感、收敛或扩展共享材质预设、调整赛道静态表面并登记逐件人工确认时，按此流程执行。单测与跨入口复跑见[检查与单测](checks.md)，实机录屏与截图取证见[录制验收证据](recording.md)。

1. **核对三层属性归属**。全部运行参数由[物理目录](../game/entities/items/physics_catalog.json)统一驱动，由[目录管理器](../game/systems/physics/duel_physics_catalog.gd)加载并计算分层指纹。`materials` 仅承载跨物品共享的摩擦、弹性、旋转阻尼和滚停阻力；`items.<id>.parts.<part>` 承载单物品或多刚体各部件的材质引用、质量、重力系数、水平与竖直空阻及可选软膜浮空参数；`track_surfaces` 仅承载 `deck`、`wall` 和 `stop` 的摩擦与弹性。
2. **启动预览并调试草稿**。运行 `just preview` 启动本机预览服务，打开 `http://127.0.0.1:8088/?case=physics_lab`。默认使用同品双轨 A/B 模式，蓝轨运行已固化基线、橙轨运行当前草稿，并叠加前后 3D 轨迹。按部件独立选材或调整参数，用 `Space` 同初态重放、`←` 与 `→` 切换姿态、`Z` 撤销、`C` 切换镜头；切到「赛道」页签时仅显示摩擦与弹性。满意后点击「保存草稿」，将草稿持久化到 `game/reports/physics_tuning/draft.json`（仅接受本机同源 `application/json` 写入，局域网只读会话可导出补丁 JSON）。
3. **扫描影响面并固化参数**。先运行 `just check solidify impact` 只读查看变动字段与受影响的物品及部件清单。确认无误后运行 `just check solidify solidify`。工具会先校验三层字段白名单，再用临时候选目录对全部受影响物品运行无头 §9 前后指标对比；全部通过后才原子提交 `game/entities/items/physics_catalog.json`、留存改前快照 `game/reports/physics_tuning/review_baseline.json`、写入 `review_summary.json` 并清空已固化草稿。校验或无头校准失败时原配置与草稿保持不变。
4. **按审阅队列逐件回归确认**。打开固化输出中的审阅队列链接 `http://127.0.0.1:8088/?case=physics_lab&review=<受影响物品>&compare=baseline`。预览服务通过 `/api/tuning-catalog` 和 `/api/tuning-baseline` 直接读取磁盘最新配置与改前快照，无需重新导出 Web 包。蓝轨运行固化前版本、橙轨运行本次固化版本。修改共享材质时逐件核对全部引用该材质的物品与多刚体部件，修改赛道静态面时核对全部受影响表现。
5. **登记签核与刷新失效状态**。对人工确认通过、待验或退回的物品运行 `just check solidify signoff <item_id> --decision <confirmed|pending|rejected> --note "<结论>"`，自动写入 `docs/physics-signoff.json` 并生成[物理校准签核记录](../docs/physics-signoff.md)，不手抄指纹。运行 `just check solidify status` 按环境指纹和逐物品指纹刷新状态：仅改动单物品不影响其他已确认项，改动共享材质或赛道静态面时自动标出已失效项。
6. **验证并按授权交付**。固化后运行 `just check affected` 核对物理单测、脚本测试与标点检查；需要全量 §9 分布表时运行 `just check calibration`。修改 GDScript 后运行 `just preview` 刷新离线 Web 包，提交、推送或更新工单前按[授权规范](../specs/authorization.md#须经授权的操作)取得授权。

如果页面保存草稿返回错误，检查 `just preview status`；更新 `scripts/web_preview.py` 后直接运行 `just preview`，服务会按 `/healthz` 中的 `server_hash` 自动重启旧进程。
