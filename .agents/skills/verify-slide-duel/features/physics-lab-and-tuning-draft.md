# 物理实验室与调参草稿

物理实验室让用户在 1280×720 横屏工作台中切换 9 个双轨预设或单物体验证模式下的 13 类机械约束原型观察投放表现，通过本机同源接口保存或清除候选调参草稿并在预览壳看到生效提示，同时支持裸环境全目录物理校准。

## Sub-features

- `lab-route-and-presets` 打开 `?case=physics_lab` 及 `nunchaku`、`hotdog`、`rope_limit`、`joint_dof`、`jointed`、`overtake`、`wall_rebound`、`same_cell`、`catalog` 预设参数路由。
- `single-constraint-prototypes` 打开 `?case=physics_lab&mode=single&item=proto_spring`（或从 `?case=hub` 点击「单物体验证」与 13 类约束按钮），验证单轨投放、实时约束读数及包含全部 13 类 `proto_*` 原型的 28 项单物体验证下拉菜单。
- `draft-api-roundtrip` 通过带同源 `Origin` 头的请求读取目录与基线，写入、复读并清除 `/api/tuning-draft`。
- `draft-origin-guard` 拦截跨源 `Origin: http://evil.example` 的 POST 与 DELETE 请求并返回 `403`。
- `draft-shell-banner` 存在活跃草稿时刷新页面，右侧调参面板底部显示「已载入调参草稿」（展开左上角「入口」菜单可见「候选调参草稿生效中」与「清除草稿」），清除草稿并刷新后恢复为「已载入固化目录」。
- `bare-calibration` 在剥离 `PYTHONPATH` 的裸环境下运行物理分布校准，确认停稳率 `100%` 且零异常。

## How to get to it (user POV)

- 在浏览器打开 `http://127.0.0.1:18088/?case=physics_lab`、`http://127.0.0.1:18088/?case=physics_lab&preset=nunchaku` 或 `http://127.0.0.1:18088/?case=physics_lab&mode=single&item=proto_spring`。
- 在物理实验室顶部模式框选择「单物体验证」，打开第二行单物品下拉菜单切换 13 类机械约束原型与 4 档姿态。
- 在物理实验室面板修改参数保存草稿，观察顶部导航栏「候选调参草稿生效中」提示及「清除草稿」按钮。
- 在终端运行 `just check calibration` 采集物理分布指标。

## Driving it with verify_ctl.py and ego-browser

Preconditions:

- 已通过 `verify_ctl.py launch --run-id <run_id> --port 18088 --build-if-needed` 启动带 `SLIDE_DUEL_WEB_PREVIEW_ROOT` 隔离目录的服务，且 `doctor` 返回 `"healthy": true`。

- **核对目录与跨源保护。** 运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py draft --run-id <run_id> --port 18088 get` 与 `check-origin-guard`，确认目录与基线返回 `200`，跨源 POST 与 DELETE 均返回 `403`。
- **核对单物体验证模式与 13 类机械约束原型下拉菜单。** 用 `ego-browser` 打开 `http://127.0.0.1:18088/?case=physics_lab&mode=single&item=proto_spring`，等待 `document.querySelector("main") === null` 后保存截图 `lab-single-proto.png`，确认顶部模式框显示「单物体验证」、仅显示单物品下拉框「原型 · 螺旋弹簧」、左下角输出单轨约束间距与角度读数，且右侧面板「本物」页签显示「约束原型」徽标并将部件材质下拉、新建材质按钮与部件数值滑块锁为只读（共享「材质」与「赛道」页签仍可检视与调试）；点击第二行单物品下拉框展开列表并保存截图 `lab-single-dropdown.png`，确认 13 类 `原型 · *` 机械约束条目可见。
- **写入同源草稿并在浏览器核对状态。** 运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py draft --run-id <run_id> --port 18088 set-sample`（确认 POST `200` 且再读 `exists: true`）。用 `ego-browser` 打开 `http://127.0.0.1:18088/?case=physics_lab&preset=nunchaku`，等待 `document.querySelector("main") === null` 后保存截图 `lab-draft-active.png`，确认双轨实验场正常渲染、右侧调参面板备注栏载入草稿说明且底部状态显示「已载入调参草稿」（点击左上角「入口」菜单可见「候选调参草稿生效中」与「清除草稿」按钮）。
- **清除草稿并核对恢复固化目录。** 运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py draft --run-id <run_id> --port 18088 clear`（确认 DELETE `200` 且再读 `exists: false`），在浏览器中执行 `window.localStorage.clear()` 后重新打开 `http://127.0.0.1:18088/?case=physics_lab&preset=hotdog`，保存截图 `lab-draft-cleared.png`，确认右侧面板底部恢复显示「已载入固化目录」。
- **运行裸环境物理校准。** 运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py headless --run-id <run_id> calibration --items balloon,hotdog,nunchaku`，确认退出码为 `0`，三类代表物品（带膜球体、可分离多部件、动态关节）收尾率均为 `100%` 且异常为 `0`。

## Gotchas

- 草稿磁盘隔离依赖 `verify_ctl.py launch` 注入的 `SLIDE_DUEL_WEB_PREVIEW_ROOT`，切勿对未设置该环境变量的服务端口直接运行 `set-sample`，否则会改写仓库真实 `game/reports/physics_tuning/draft.json`。
- 服务端允许本机无 `Origin` 头的脚本请求，但浏览器请求必带 `Origin` 头；`verify_ctl.py draft` 显式附带 `Origin: http://127.0.0.1:18088` 以覆盖真实浏览器同源校验分支。
- 浏览器端 `PhysicsLabIO` 会把草稿同步缓存到同源 `localStorage` 并按 `saved_at` 取新；通过服务端接口清除草稿后，在同源页面刷新前需同步移除页面 `localStorage` 中的草稿项或通过画布「清除草稿」按钮清理，横幅才会立即收起。
- 物理校准必须剥离 `PYTHONPATH` 以验证裸 CLI 入口真实可用。
