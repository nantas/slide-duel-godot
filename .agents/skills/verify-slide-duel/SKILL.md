---
name: verify-slide-duel
description: 驱动重力对决的统一 Web 预览、本机调参草稿接口、GPU 自动截图巡检与无头物理回放校准，验证用户可见行为并留存隔离证据。
---

# Verify Slide Duel

本技能用于从真实用户入口验证重力对决（Slide Duel）的统一 Web 预览壳、正式对局、物理实验室调参草稿接口、物品图鉴与音效板。详细特性配方见 [`features/README.md`](./features/README.md)。

## Launch

每次验证先生成唯一 `<run_id>`（例如 `v-$(date +%Y%m%d-%H%M%S)`）。运行态隔离在 `/tmp/slide-duel-verify-<run_id>/`，证据持久保存在 `/tmp/slide-duel-verify-artifacts/<run_id>/`。

本仓受两重共享状态约束，启动与驱动必须严格遵守。

1. **Web 预览端口与草稿目录隔离。** 默认 `8088` 端口与仓库内 `game/reports/physics_tuning/` 属于用户日常局域网预览，验证运行禁止抢占或停止 `8088`。`verify_ctl.py launch` 会在 `/tmp/slide-duel-verify-<run_id>/game/` 下建立独立的 `reports/physics_tuning` 目录并软链接仓库的 `game/web` 与 `game/entities`，再通过 `SLIDE_DUEL_WEB_PREVIEW_ROOT=/tmp/slide-duel-verify-<run_id>` 在 `127.0.0.1:18088` 启动独立后台预览服务。仅当 `game/web/index.html` 缺失或 `game/web/meta.json` 的 `git_sha` 不匹配当前 `HEAD` 且无并发 Godot 进程时，才传入 `--build-if-needed` 在真实仓库串行导出 Web 包。
2. **macOS 单实例 Godot 日志串行。** 所有启动 Godot 可执行文件的命令（`just preview build`、`just play`、`just check replay`、`just check calibration`、`just check unit`）在 macOS 上共享 `user://logs/godot.log`。每次启动前必须确认无其他 Godot 二进制进程运行，发现并发 Godot 进程时立即中止本轮等待，不得杀掉非本轮启动的进程。

标准启动命令如下。

```bash
.agents/skills/verify-slide-duel/scripts/verify_ctl.py launch --run-id <run_id> --port 18088 --build-if-needed
```

命令等待 `http://127.0.0.1:18088/healthz` 返回 `status: "ok"` 且 `meta.git_sha` 等于当前 `HEAD` 后输出 `launch.json`。

## Doctor

首次驱动前、每次异常失败后以及切换无头或截图子命令前，运行只读健康检查。

```bash
.agents/skills/verify-slide-duel/scripts/verify_ctl.py doctor --run-id <run_id> --port 18088
```

`doctor` 按进程可执行文件名（`ps -axo pid=,comm=`，避免误匹配含 `slide-duel-godot` 目录名的 Python 服务进程）核对当前无并发 Godot 实例，确认 `127.0.0.1:18088/healthz` 的 `meta.git_sha` 与 `HEAD` 一致，并核对 `/api/tuning-draft` 可正常读取。退出码为 `0` 且 `"healthy": true` 方可继续。

## Drive

按被验表面组合三类真实驱动路径，不用测试专用内部 setter 替代用户路径。

1. **统一 Web 预览（`ego-browser`）。** 在 macOS 上先运行 `ego-browser skill`，再通过 `ego-browser nodejs -e '...'` 创建独立 TaskSpace `verify-slide-duel-<run_id>`（注意 `task.newPage()` 不接受字符串参数）打开 `http://127.0.0.1:18088/?case=<id>`。HTML 外层 DOM（`game/scenes/web_shell.html`）仅有 `<title>重力对决</title>`、`canvas#canvas` 以及加载期间的 `<main role="status"><span id="message">...</span><progress></progress></main>`；引擎启动完成后 `loading.remove()` 会将 `<main>` 节点直接从 DOM 移除（就绪判据为 `document.querySelector("main") === null`），游戏画面与预览壳导航菜单（「入口」「返回入口」「重置用例」「清除草稿」）均由 Godot 在 `canvas#canvas` 的 WebGL2 上下文内绘制。通过浏览器校验页面 URL 查询串、`document.title`、`#canvas` 尺寸、`document.querySelector("main") === null`、键盘按键（如 `duel_main` 下按 `F1` 呼出左上角导航菜单、`physics_lab` 下按 `Space` / `C`）与真实页面截图。当主机 `ego-browser` 不可用时，按全局路由回退 `cua-driver` 并记录回退原因。
2. **本机同源调参草稿 HTTP 接口（`verify_ctl.py draft`）。** 驱动隔离端口的 `/api/tuning-catalog`、`/api/tuning-baseline` 与 `/api/tuning-draft`，验证带同源 `Origin: http://127.0.0.1:18088` 的草稿写入、读取、清除以及跨源 `Origin: http://evil.example` 的 `403` 拦截。
3. **GPU 自动截图巡检与无头物理取证（`verify_ctl.py capture` / `verify_ctl.py headless`）。**
   - `smoke_playtest.tscn` 与 `items_playtest.tscn` 的 `--auto` 模式依赖真实视口纹理截图（在 `--headless` Dummy 渲染驱动下纹理为空会退出 `1`），统一通过 `verify_ctl.py capture --run-id <run_id> <smoke|items|items-tall>` 以短生命周期 GPU 窗口自动翻页截图并校验 `godot_run.json` 中 `"status": "passed"` 与逻辑视口尺寸（`1280×720`、`360×640`、`390×844`）。
   - 正式对局确定性回放与物理校准在无头 Jolt 物理下运行，统一通过 `verify_ctl.py headless --run-id <run_id> duel-replay`（固定种子 17 跑完两场对局并以 `0.0` 容差比对普通与 `--official` 二进制回放）和 `verify_ctl.py headless --run-id <run_id> calibration [--items balloon,hotdog,nunchaku]`（裸环境剥离 `PYTHONPATH` 校验停稳率与零异常）。

## Evidence

所有取证文件写入 `/tmp/slide-duel-verify-artifacts/<run_id>/`，每次宣称通过必须同时具备动作输入与结果状态两面证据。

- **Web 预览证据。** 包含浏览器截图（`.png`）以及采集到的 URL、`document.title`、`canvas` 像素尺寸、WebGL2 状态与 `/healthz` 响应 JSON。
- **调参接口证据。** `draft-get.json`、`draft-set-sample.json`（POST `200` 且再读 `exists: true`）、`draft-check-origin-guard.json`（跨源 POST 与 DELETE 均返回 `403`）、`draft-clear.json`（DELETE `200` 且再读 `exists: false`），配合浏览器刷新 `?case=physics_lab` 前后的草稿横幅截图。
- **自动截图与无头物理证据。** `capture-smoke.json`、`capture-items.json`、`capture-items-tall.json` 及其子目录下的 PNG 截图与 `godot_run.json`（含各张 PNG 的 SHA-256）；`headless-duel-replay.json`（三步退出码全为 `0` 及双端回放轨迹目录）；`headless-calibration.json`（退出码 `0`、指纹与 `100%` 收尾率）。

## Pre-screen（默认预筛）

在产出多张 `capture` 截图、Web 预览抓图、游玩录屏，或需要做前后版本同机位视觉对比时，默认优先调用 `decide` 工具做 `advisory` 预筛，减少无效人工轮次并避免把大量原始截图直接塞入主会话上下文。

- **静态截图与录屏体检。** 静态截图或通用巡检使用仓库预设 `workflow: "slide-duel-capture-health@1"`（`.pi/decisions/slide-duel-capture-health.json`）；包含运动进程的录屏使用内置 `workflow: "game.video-health@1"`。单次请求内联媒体总上限为 `20 MiB`（单文件原始上限 `64 MiB`），瞬态动作或较长录屏可按需用 `slowMo` 精确时间窗裁剪，或降低 `resolution`。
- **同机位客观缺陷前后对比。** 使用 `op: "compare"` 与 `workflow: "game.ab-regression@1"`，工具会自动剥离媒体 `label` 与路径做双盲互换；判据须写成候选中立的可观测目标状态（如「边缘无灰边、HUD 无裁切」，勿写 `Before`/`After`），传入拼图时仍须用 `roi` 裁去画面内文字标题栏。
- **不可替代边界。** `decide` 仅作低成本预筛，遇 `reject` 或 `escalate` 须拉起人工或独立视觉核查；不得用其替代 `godot_run.json` 尺寸与退出码校验、`just check` 机械门禁、人工构图与手感验收，且贴图观感严格禁止 AI 视觉打分（见 `specs/subagents.md`）。子代理仅调用 `check`、`compare`、`rank`，不得自行调用 `op: "outcome"`。
- **交人审阅托管。** 需要将 `capture` 截图或录屏交人工审阅时，先运行 `just preview stage <bundle_id> <产物路径...>` 托管到局域网 `/review/<bundle_id>/` 并生成 `<= 100 KB` 缩略图，再按 `specs/reporting.md` 经 `present_ui` 交付，不在面向人类的卡片里留裸 `/tmp/...` 路径。

## Cleanup

无论本轮全部完成还是中途失败，结束前必须执行清理命令，且浏览器侧需调用 `task.finish({ keep: [] })` 关闭本次 `ego-browser` TaskSpace。

```bash
.agents/skills/verify-slide-duel/scripts/verify_ctl.py cleanup --run-id <run_id> --port 18088
```

`cleanup` 会清除本轮隔离端口上的临时草稿，调用 `SLIDE_DUEL_WEB_PREVIEW_ROOT` 停止本轮 `18088` 后台服务，解除软链接并移除 `/tmp/slide-duel-verify-<run_id>/` 运行态目录（绝不触碰软链接指向的真实 `game/web`、`game/entities` 或用户的 `8088` 服务），最后校验并列出 `/tmp/slide-duel-verify-artifacts/<run_id>/` 下完整保留的证据清单。

## Helpers

本技能自带可执行脚本 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py`（Python 3.9+ 标准库，全部子进程与 HTTP 请求均设正有限超时，每次 Godot 运行前快照已有未提交的 `.import` 改动且仅复位本轮新产生的 `.import` 时间戳抖动）。

```bash
.agents/skills/verify-slide-duel/scripts/verify_ctl.py --help
.agents/skills/verify-slide-duel/scripts/verify_ctl.py launch --run-id <run_id> --port 18088 --build-if-needed
.agents/skills/verify-slide-duel/scripts/verify_ctl.py doctor --run-id <run_id> --port 18088
.agents/skills/verify-slide-duel/scripts/verify_ctl.py draft --run-id <run_id> --port 18088 <get|set-sample|check-origin-guard|clear>
.agents/skills/verify-slide-duel/scripts/verify_ctl.py capture --run-id <run_id> <smoke|items|items-tall>
.agents/skills/verify-slide-duel/scripts/verify_ctl.py headless --run-id <run_id> duel-replay
.agents/skills/verify-slide-duel/scripts/verify_ctl.py headless --run-id <run_id> calibration --items balloon,hotdog,nunchaku
.agents/skills/verify-slide-duel/scripts/verify_ctl.py cleanup --run-id <run_id> --port 18088
```
