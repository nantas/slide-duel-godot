# 预览壳与路由导航

统一预览壳让用户通过同一个 Web 地址或目录页进入正式对局与全部体验测试场景，随时重置当前场景或返回目录切换入口。

## Sub-features

- `shell-default` 无查询参数访问根路径时默认加载 `duel_main` 并将地址栏同步为 `?case=duel_main`。
- `shell-routes` 通过 `?case=<id>` 逐一切换 `duel_main`、`physics_lab`、`items`、`items_tall`、`duel_showcase`、`smoke` 共 6 个入口。
- `shell-hub-fallback` 访问未知 `?case=unknown` 时自动规范化为 `?case=hub` 并进入预览壳目录列表页。
- `shell-f1-nav` 在 `duel_main` 中按 `F1` 切换顶部导航条显隐。
- `smoke-auto-capture` 运行 2D 冒烟场景自动步进并导出校验截图与 `godot_run.json`。

## How to get to it (user POV)

- 在浏览器打开 `http://127.0.0.1:18088/` 或 `http://127.0.0.1:18088/?case=<id>`。
- 在浏览器打开未知入口（如 `http://127.0.0.1:18088/?case=unknown`）查看全部入口目录卡片。
- 在 `duel_main` 画面按键盘 `F1` 呼出或收起预览壳顶部导航栏，或在其他入口使用顶部常驻「入口」「重置用例」控件。
- 在终端运行 2D 冒烟场景自动巡检。

## Driving it with verify_ctl.py and ego-browser

Preconditions:

- 已运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py launch --run-id <run_id> --port 18088 --build-if-needed`。
- 已运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py doctor --run-id <run_id> --port 18088` 且返回 `"healthy": true`。
- 已运行 `ego-browser skill` 并创建 TaskSpace `verify-slide-duel-<run_id>`。

- **核对默认路由与 WebGL2 画布。** 用 `ego-browser` 打开 `http://127.0.0.1:18088/`，等待 `<main>` 加载层从 DOM 移除（`document.querySelector("main") === null`）且 `window.location.search` 变为 `?case=duel_main`。读取 `document.title`（应为 `重力对决`）、`#canvas` 非零宽高与 `/healthz` 的 `meta.git_sha`，保存截图 `shell-default.png`。
- **核对 `duel_main` 的 `F1` 导航切换。** 在 `?case=duel_main` 页面点击画布聚焦后发送 `keyboard.press("F1")`，保存截图 `shell-f1-open.png`，确认画布左上角展开「入口」「正式对局」「返回入口」「重置用例」菜单；再次发送 `keyboard.press("F1")` 收起菜单。
- **核对未知路由目录回退与全部 6 个入口。** 依次导航至 `?case=unknown`（确认 `location.search` 变为 `?case=hub`、测试入口目录页渲染并截图 `shell-hub.png`）以及 `?case=physics_lab`、`?case=items`、`?case=items_tall`、`?case=duel_showcase`、`?case=smoke`，确认每次导航后 `location.search` 保持对应查询串、`document.querySelector("main") === null` 且画布正常渲染。
- **核对 2D 冒烟自动巡检。** 运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py capture --run-id <run_id> smoke`，确认退出码为 `0`，`capture-smoke/godot_run.json` 中 `status` 为 `passed`、`step_count` 为 `2` 且 `screenshot_01.png` 哈希非空。

## Gotchas

- HTML 外层 DOM（`game/scenes/web_shell.html`）只有 `canvas#canvas` 与加载期 `<main role="status"><span id="message">...</span><progress></progress></main>`（引擎启动完成后 `<main>` 被 `remove()`），「入口」「返回入口」「重置用例」「清除草稿」都是 Godot 画布内控件，不能用 DOM 按钮选择器查找。
- `F1` 快捷键仅在当前入口为 `duel_main` 时切换顶部导航栏显隐，其余 5 个测试入口导航栏默认常驻，按 `F1` 不会收起。
- 点击「重置用例」是在 Godot `PreviewShell` 内释放并重新实例化子场景，外层 HTML `canvas#canvas` 节点不会重建。
- `smoke_playtest.tscn -- --auto` 需要真实视口纹理保存 PNG，不能加 `--headless`（Dummy 渲染驱动下纹理为空会退出 `1`），应使用 `verify_ctl.py capture --run-id <run_id> smoke`。
