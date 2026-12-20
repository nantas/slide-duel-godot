# 物品图鉴与音效板

物品图鉴与音效板让用户在标准竖屏（360×640 逻辑视口）和全面屏竖屏（390×844 逻辑视口）下逐页检视全部物品 3D 模型、质心碰撞盒参数与碰撞合成音效，并通过 GPU 自动巡检校验全部 25 页无文字越界与资产缺漏。

## Sub-features

- `items-web-standard` 在浏览器打开 `?case=items` 渲染标准竖屏物品图鉴与音效板。
- `items-web-tall` 在浏览器打开 `?case=items_tall` 渲染全面屏长屏版物品图鉴。
- `items-auto-capture-360` 自动翻遍全部 25 页（含物品页与音效板页），校验 66 项锁定文件、13 件正式模型、字形不越界并导出 51 张截图与 `godot_run.json`（`viewport: [360, 640]`）。
- `items-auto-capture-390` 以 `--tall` 模式自动巡检并校验 `godot_run.json`（`viewport: [390, 844]`）。

## How to get to it (user POV)

- 在浏览器打开 `http://127.0.0.1:18088/?case=items` 或 `http://127.0.0.1:18088/?case=items_tall`，点击翻页、姿态切换或音效试听按钮。
- 在终端运行自动翻页截图巡检命令。

## Driving it with verify_ctl.py and ego-browser

Preconditions:

- 隔离预览服务在 `18088` 端口健康运行，`doctor` 返回 `"healthy": true` 且无并发 Godot 进程。

- **核对浏览器双尺寸入口渲染。** 用 `ego-browser` 依次打开 `http://127.0.0.1:18088/?case=items` 与 `http://127.0.0.1:18088/?case=items_tall`，确认 `location.search` 保留对应参数、`document.querySelector("main") === null` 且 3D 物品舞台与图鉴面板渲染正常，分别保存截图 `items-standard.png` 与 `items-tall.png`。
- **运行 360×640 全页自动巡检。** 运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py capture --run-id <run_id> items`，确认退出码为 `0`，`capture-items/godot_run.json` 中 `status` 为 `passed`、`viewport` 为 `[360, 640]` 且生成 51 张分页截图哈希。
- **运行 390×844 长屏全页自动巡检。** 运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py capture --run-id <run_id> items-tall`，确认退出码为 `0`，`capture-items-tall/godot_run.json` 中 `status` 为 `passed` 且 `viewport` 为 `[390, 844]`。

## Gotchas

- Web 导出中外层 HTML `canvas#canvas` 始终铺满浏览器窗口像素，`360×640` 与 `390×844` 是 `PreviewShell` 设置的 Godot `window.content_scale_size` 逻辑缩放尺寸，精确逻辑视口应从 `godot_run.json` 的 `viewport` 字段与画布内容比例核对，而非直接将 DOM `canvas.width` 当作 `360`。
- `items_playtest.tscn -- --auto` 必须传入 `--capture-dir <dir>` 且运行在真实 GPU 窗口下（`verify_ctl.py capture` 已自动封装）；若误加 `--headless` 或省略 `--capture-dir`，首个截图帧就会返回失败并以退出码 `1` 退出。
- `--auto` 与 `--tall` 是场景自身的用户参数（跟在 `--` 之后传给 `just play`），禁止传给 `just check unit`。
