# verify-slide-duel 特性地图

本目录是验证重力对决（Slide Duel）用户可见行为的维护真源。驱动应用前先读本索引与 [`../SKILL.md`](../SKILL.md)，再按对应特性文件逐步取证。

## Baseline preconditions

- 生成本轮唯一 `<run_id>`，证据目录固定为 `/tmp/slide-duel-verify-artifacts/<run_id>/`。
- 运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py launch --run-id <run_id> --port 18088 --build-if-needed`，通过 `/tmp/slide-duel-verify-<run_id>/` 软链接与独立端口隔离预览服务和草稿状态，不触碰默认 `8088` 局域网服务。
- 运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py doctor --run-id <run_id> --port 18088`，确认退出码为 `0`、`/healthz` 的 `meta.git_sha` 等于当前 `HEAD` 且无并发 Godot 进程。
- 在 macOS 上先运行 `ego-browser skill`，再用独立 TaskSpace `verify-slide-duel-<run_id>` 访问 `http://127.0.0.1:18088/`。
- 禁止驱动非本轮启动的服务实例，任何步骤异常后必须先重新运行 `doctor`。

## Driving conventions

- 所有 Web 配方均从 `PreviewCatalog.CASES` 暴露的真实 URL 查询参数或画布内可见控件开始驱动。
- HTML 外层 DOM 仅承载 `canvas#canvas` 与加载期 `<main role="status">`（引擎就绪后从 DOM 移除，以 `document.querySelector("main") === null` 判定就绪），Godot 内部按钮和 HUD 绘制在 WebGL2 画布内，浏览器侧结合 URL、`<main>` 移除状态、按键事件和画布截图取证。
- 依赖 GPU 视口截图的自动巡检走 `verify_ctl.py capture`，无头 Jolt 物理回放与校准走 `verify_ctl.py headless`，两者在 macOS 上均须单实例串行运行。
- 本轮结束前执行 `verify_ctl.py cleanup` 与 `ego-browser` TaskSpace `finish({ keep: [] })`，确认运行态清理完毕且证据目录完整保留。

## Proof and skip reporting

- 每项证明同时记录触发动作与结果状态，不只截最终静态页。
- Web 证明包含浏览器截图、实际 URL、`document.title`、`canvas#canvas` 尺寸、`<main>` 加载层移除状态与 `/healthz` 元数据。
- 接口写操作证明包含写后第二次独立 GET 读取结果及跨源 `403` 拒绝记录。
- 终端与物理证明包含完整命令、退出码、`godot_run.json` 或回放校准摘要。
- 若某路径因前置条件缺失无法到达，如实报告尝试命令与缺失前提，不得用其他入口代替宣称已验证。

## Feature entry contract

每个特性文件以 H1 标题和一段用户可见行为概述开头，随后按固定顺序使用以下四个 H2 小节。

1. `Sub-features` 列出短 ID 与单行行为说明。
2. `How to get to it (user POV)` 列出用户真实入口。
3. `Driving it with verify_ctl.py and ego-browser` 以 `Preconditions:` 开头，逐条配对动作、命令与可观测结果。
4. `Gotchas` 列出容易导致误判或污染共享状态的陷阱。

## Features

- [预览壳与路由导航](./preview-shell-navigation.md) 覆盖统一 Web 预览壳、6 个 `case` 路由、未知路由回退目录、`duel_main` 的 `F1` 导航切换与 2D 冒烟自动截图。
- [正式对局流程](./duel-main-flow.md) 覆盖 `?case=duel_main` 竖屏对局加载、玩家选物与 AI 阵容生成、两场无头对局及 `0.0` 容差双端回放。
- [物理实验室与调参草稿](./physics-lab-and-tuning-draft.md) 覆盖 `?case=physics_lab` 与 9 个物理预设、单物体验证模式与 13 类机械约束原型下拉菜单、同源 `/api/tuning-draft` 读写清理、跨源 `403` 拦截、草稿横幅与裸环境物理校准。
- [物品图鉴与音效板](./items-showcase-and-audio.md) 覆盖 `items`（360×640 逻辑视口）、`items_tall`（390×844 逻辑视口）以及 25 页 GPU 自动翻页截图与字形排版巡检。
