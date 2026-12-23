# 3D 模型建模

新增或修改 3D 模型与贴图时，按此流程选派角色、编写 bpy 源、用 Blender 5.3.1 导出 glTF、审校五视图并接入 Godot 场景。目录、清单、坐标系和门禁见[资产规范](../specs/assets.md#3d-模型blender-bpy)，角色、模型和思考档位见 [3D 建模与贴图派发路由](../specs/subagents.md#3d-建模与贴图派发路由)。

已有 GLB 时，可按[预演工作流](blender-preview.md)运行 `just assets preview <id>` 审校外形或用镜头清单拍摄组合场景。预演不改动正式导出结果。

1. **选型与派发**。由主 Agent 按 [3D 建模与贴图派发路由](../specs/subagents.md#3d-建模与贴图派发路由)的对应任务项显式指定 HC 角色、`model` 和 `thinking`。同风格批量制作按路由约定在单个独立 worktree 内由简入繁串行推进；独立的大批次按 [Worktree 流程](worktree.md)拆开并行。派发简报附参考图路径、本流程与[资产规范](../specs/assets.md#3d-模型blender-bpy)。
2. **准备 Blender**。安装 Blender 5.3.1。`blender --version` 不是该版本时，设置 `BLENDER_BIN` 指向 5.3.1 的可执行文件，例如 macOS 上 `Blender.app/Contents/MacOS/Blender`。
3. **编写 bpy 源与贴图资源**。在 `scripts/blender/<id>.py` 用 `_export_lib.py` 的语义构件描述造型，在 `build(parts)` 中用 `solid_part(名称, 实体, material(...))` 登记每个部件，文件末尾调用 `export(build)`。尺寸、截面和位置写成具名常量，坐标为米制 Z-up。已有独立 worktree 时直接编辑正式路径并在工作区用 `git diff` 核对增量，不在临时目录重复维护试样后再搬回正式路径。需要自定义贴图时，同步准备 `game/assets/duel_local/textures/<name>.png` 及对应 `.import`，不在 `.glb` 中内嵌位图。
4. **登记清单**。在 [模型清单](../game/assets/duel_assets.json) 的 `blender_models` 中登记模型 ID、`kind`、源与目标路径、Blender 版本、许可、来源、整件尺寸与中心和部件契约。修改现有模型时保持部件名称、材质、尺寸与中心契约，除非需求明确变更。
5. **导出与五视图自检**。运行 `just assets blender <id>`。导出先通过 Blender 端的部件门禁，再由标准库校验器核对 GLB，全部通过后才替换目标文件。结构校验通过而只有 SHA-256 不符时，确认差异来自本次改动后再把输出的实测值写入清单并重新导出。需要全量复现时运行 `just assets blender-all`。导出通过后，按[预演工作流](blender-preview.md)运行 `just assets preview <id> --out /tmp/slide-duel-preview/<id>`，并在同一会话直接读取生成的五视图 `storyboard.jpg`，核对轮廓、朝向与表面细节后再回报，不得仅凭 `just check blender` 通过即宣称完成。
6. **分层审校与热修**。
   - **纯 3D 几何模型**：按路由中的「纯 3D 几何单轮视觉冷审」派发独立冷审会话，核对参考图、`storyboard.jpg` 与 `scripts/blender/<id>.py`，输出按优先级排序的修改清单。主 Agent 将意见回传原常驻建模 worker 做 1 轮热修并重跑导出与预演；若主轮廓结构失真，按路由中的单轮止损规则重塑主轮廓或转人工裁定。
   - **贴图提取与材质调优**：按路由中的「贴图观感与引擎实机验收」跳过 AI 视觉打分，直接进入步骤 7 和步骤 8 获取引擎实机截图并转人工快速审校；初稿未达标件改派路由中的「贴图提取、2D 包装与难件精修」执行精修。
7. **导入工程与接入场景**。运行 `just import`，为新的 `.glb` 生成 `.glb.import`。在实体场景中实例化 `.glb`，按 `Blender (x, y, z) → Godot (x, z, -y)` 核对尺寸和朝向。`.glb` 不含碰撞形状，在实体场景中单独添加 Jolt 使用的 `CollisionShape3D`。涉及外部贴图或新增对局物品时，按路由中的「引擎接入与机械门禁」更新 `game/entities/items/duel_items.gd`（如 `texture_path`、`texture_material`、`tile_meters`）及 `game/tests/unit/duel_items_test.gd`，由 `game/entities/items/duel_item_model.gd` 按三平面映射与赛璐璐着色加载。把 bpy 源、清单、`.glb`、`.glb.import` 及贴图资源一起提交。
8. **验证与验收**。按[快速人审与交付门禁分档](checks.md#快速人审与交付门禁分档)选择验证范围。迭代交人看造型或材质时，导出并运行 `just import` 后，按需跑相关定向单测（例如 `just check unit tests/unit/duel_items_test.gd`）。含贴图或对局物品另运行 `.agents/skills/verify-slide-duel/scripts/verify_ctl.py capture --run-id <run_id> items` 留存实机 GPU 截图。随后由 Agent 运行一次 `just preview` 更新预览，并用 `just preview stage` 托管五视图与实机截图，按[UI Hub 呈现与外链规范](../specs/reporting.md#ui-hub-呈现与外链规范)发布 `model-<item_id>` 决策卡（内嵌缩略图，顶部 `links` 附 `?case=items` / `?case=toy_studio` 与 `/review/<bundle_id>/` 局域网链接）回收审校或多方案对比结论。准备推送或提 PR 前，暂存改动后运行一次 `just check affected`；需要全仓基线核对时，先用 `just check affected --dry-run` 核对路径闭合，再运行一次 `just check all`，不在同一棵树上重复执行两遍覆盖范围完全相同的全量检查。其中 `just check blender` 无需 Blender 即可复核全部 GLB，`just check unit` 运行模型加载的单测。对局物品另在 `items` 展示场景核对导入结果。

模型校验失败时，用 `just check blender <id>` 单独复核，按诊断中的部件名修改 bpy 源后重新导出。
