# 汇报规范

## 通用写法

首句写结论。标明结论来自实测、源码或记录核对，推断写明适用条件。引用 GitHub 对象时写明类型并附完整 `https://` 链接。需要人类审阅的媒体与交互入口统一转为局域网可访问 Web 链接或内嵌轻量缩略图，不在面向人类的正文里留裸本机路径（如 `/tmp/...`、`game/reports/...`）；原始命令、提交 SHA 与机器日志收进证据折叠区或原始记录链接。

## UI Hub 呈现与外链规范

多步骤任务、长耗时协作、交付汇报与需要人类裁定的事项，统一以 Pi UI Hub（`ui_task` + `present_ui`）作为人类审阅主界面，终端（TUI）只留简短结论与卡片链接。

### 所有权与分工

- **Lead 单一所有权**：仅主会话（Lead）调用 `ui_task` 与 `present_ui`。子 Agent 不直接发布卡片或写路线图，仅通过 `hc_report_submit` 上报结构化结论与产物路径，避免短生命周期子终端关闭后丢失决策回发或碎片化侧栏。
- **`ui_task`（实时路线图）**：开工时 `set` 人类可读的目标、阶段步骤与持久约束（不含文件路径、命令日志与内部调度 ID）；里程碑变更或出现依赖时静默 `update`（`needYou` 写明一句待办，恢复后清空）；目标达成后 `complete` 归档已处理消息。
- **`present_ui`（自洽审阅与决策卡）**：每张卡片以 `.ui-prose` + `.ui-lede` 开篇，补全上下文背景、改动要点、依据与后果，使审阅者无需翻查终端历史即可独立完成审阅；波次 ID、测试计数、提交 SHA 与验证命令收入底部 `<details class="ui-evidence">`。

### 外链与图片双轨策略

- **顶层 `links` 与正文可点链接**：所有可展开对象（本仓 `?case=` 游戏预览与工作台、`/review/<bundle_id>/` 原图与视频图廊、GitHub PR、Issue、Commit 与文档文件）统一使用完整 `http://` 或 `https://` URL。主要入口通过 `present_ui` 的 `links` 参数（`{ label, url, group?, note? }`）由宿主渲染在 iframe 上方；正文行内链接一律使用绝对 URL 并带 `target="_blank" rel="noopener noreferrer"`。本仓局域网入口按实际监听端口生成 `http://<lan-ip>:<port>/...`（默认端口 `8088`），不向跨设备审阅发 `127.0.0.1`。
- **动静双轨媒体交付**：因 UI Hub iframe 维持离线 CSP（`img-src data: blob:`）且单卡请求体限 `1 MiB`，静态关键帧或对比缩略图先经 `just preview stage` 压为 `<= 100 KB` JPEG `data:` URI 直接内嵌卡片（保证离线归档后永不失效，单卡内联总计控在 `450 KB` 以内），无损原图、五视图与 MP4/WebM 录屏统一经 `just preview stage` 托管在 `http://<lan-ip>:<port>/review/<bundle_id>/` 并通过顶层 `links` 直达。

### 标准卡片类型与稳定 `card_id`

| 场景类别 | 对应门禁或流程 | `kind` 与稳定 `card_id` | 必含链接与视觉载体 | 回收后动作 |
| --- | --- | --- | --- | --- |
| 快速人审与手感体验 | [快速人审](../workflows/checks.md#快速人审与交付门禁分档) | `decision` · `review-<topic>` | 关键帧缩略图、`?case=` 局域网链接、`/review/<id>/` 媒体页 | 按结论热修或进入交付门禁 |
| 3D 模型与贴图审校 | [3D 模型建模](../workflows/blender-models.md)、[预演工作流](../workflows/blender-preview.md) | `decision` · `model-<item_id>` | 五视图或实机缩略图、`/review/<id>/` 原图与视频、`?case=toy_studio` / `?case=items` | 回收候选与修改点，贴图观感不跑 AI 视觉打分 |
| 物理调参与固化签核 | [物理调优与固化](../workflows/physics-tuning.md) | `decision` · `physics-signoff-<batch>` | 受影响物品 §9 指标对比表、`review_lan_url` 审阅队列链接 | 按逐件结论执行 `just check solidify signoff` |
| 范围、设计与越界裁定 | G2、G3、G4、G5、G9 | `decision` · `gate-<code_slug>` | 选项与后果对照、原型或录屏链接、关联 Issue/PR URL | 更新 `ui_task` 约束与后续计划 |
| 交付验收与高危确认 | G6、发版 G7、E 类操作 | `decision` · `deliver-pr-<N>` / `confirm-e-<slug>` | 40 位候选 SHA、四维风险表、GitHub PR/Issue 与 `?case=` 链接 | G6 通过后立即登记记录、将草稿 PR 转为 Ready 并交用户自行合并（不发起代合并确认）；高危或发版项按获批范围执行 |
| 调研、里程碑与结案 | [调查问题](../workflows/investigate.md)、G8、「我回来了」 | `brief` · `brief-<topic>`（同主题原地更新） | 结论首段、已交付 PR/Issue 链接、待决卡链接与折叠证据 | 静默已读，结案时同步 `ui_task complete` |

仅需单句澄清且无选项对比、或 `present_ui` 不可用时，才直接在终端提问。

## 请求决定

写清目标、当前卡点、应由用户决定的事项、选项及后果。给出有依据的推荐，附相关版本和证据。优先按[UI Hub 呈现与外链规范](#ui-hub-呈现与外链规范)发布 `decision` 卡片并回显链接。请求人工体验或视觉、手感验收时，由 Agent 先运行 `just preview` 更新预览服务，离线截图或录屏经 `just preview stage` 托管后，在 `links` 中提供含对应 `?case=<场景名>` 与 `/review/<bundle_id>/` 的局域网浏览器地址、候选版本和观察点；非浏览器验收项另附运行步骤。[版本绑定](authorization.md#版本绑定)

## 交付与进度

写明交付位置及版本、实际验证命令及结果、评审和人工体验结论。说明影响结果的取舍及待验收项。阶段里程碑与最终交付优先同步 `ui_task` 并原地更新对应 `brief` 或 `deliver-pr-<N>` 卡片，PR、Issue、Commit 与局域网预览均以可点击 Web 链接呈现。

## 受阻与失败

写明停点、观察到的现象、尝试与结果、受影响的工作及恢复条件。能继续的独立工作列明进度。存在人工阻塞时同步更新 `ui_task` 的 `needYou` 与受阻步骤状态，并按需发布对应 `decision` 或 `brief` 卡片。

## 「我回来了」汇总

列出托管期间的交付、已记录的结论、待决定事项和恢复条件。按当前版本核对旧证据，并在 UI Hub 中原地更新一张 `brief` 汇总卡串联全部产出链接与待决卡片。[版本绑定](authorization.md#版本绑定)
