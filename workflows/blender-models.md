# 3D 模型建模

新增或修改 3D 模型时，按此流程编写 bpy 源、用 Blender 5.3.1 导出 glTF 并接入 Godot 场景。目录、清单、坐标系和门禁见[资产规范](../specs/assets.md#3d-模型blender-bpy)。

已有 GLB 时，可按[预演工作流](blender-preview.md)运行 `just assets preview <id>` 审校外形或用镜头清单拍摄组合场景。预演不改动正式导出结果。

1. **准备 Blender**。安装 Blender 5.3.1。`blender --version` 不是该版本时，设置 `BLENDER_BIN` 指向 5.3.1 的可执行文件，例如 macOS 上 `Blender.app/Contents/MacOS/Blender`。
2. **编写 bpy 源**。在 `scripts/blender/<id>.py` 用 `_export_lib.py` 的语义构件描述造型，在 `build(parts)` 中用 `solid_part(名称, 实体, material(...))` 登记每个部件，文件末尾调用 `export(build)`。尺寸、截面和位置写成具名常量，坐标为米制 Z-up。已有独立 worktree 时直接编辑正式路径并在工作区用 `git diff` 核对增量，不在临时目录重复维护试样后再搬回正式路径。
3. **登记清单**。在 [模型清单](../game/assets/duel_assets.json) 的 `blender_models` 中登记模型 ID、`kind`、源与目标路径、Blender 版本、许可、来源、整件尺寸与中心和部件契约。修改现有模型时保持部件名称、材质、尺寸与中心契约，除非需求明确变更。
4. **导出**。运行 `just assets blender <id>`。导出先通过 Blender 端的部件门禁，再由标准库校验器核对 GLB，全部通过后才替换目标文件。结构校验通过而只有 SHA-256 不符时，确认差异来自本次改动后再把输出的实测值写入清单并重新导出。需要全量复现时运行 `just assets blender-all`。
5. **导入工程**。运行 `just import`，为新的 `.glb` 生成 `.glb.import`。把 bpy 源、清单、`.glb` 和 `.glb.import` 一起提交。
6. **挂载到场景**。在实体场景中实例化 `.glb`，按 `Blender (x, y, z) → Godot (x, z, -y)` 核对尺寸和朝向。`.glb` 不含碰撞形状，在实体场景中单独添加 Jolt 使用的 `CollisionShape3D`。
7. **验证**。按[快速人审与交付门禁分档](checks.md#快速人审与交付门禁分档)选择验证范围。迭代交人看造型或材质时，导出并运行 `just import` 后，按需跑相关定向单测（例如 `just check unit tests/unit/duel_items_test.gd`），再由 Agent 运行一次 `just preview` 更新预览并提供 `?case=items` 或对应展示场景的浏览器链接。准备推送或提 PR 前，暂存改动后运行一次 `just check affected`；需要全仓基线核对时，先用 `just check affected --dry-run` 核对路径闭合，再运行一次 `just check all`，不在同一棵树上重复执行两遍覆盖范围完全相同的全量检查。其中 `just check blender` 无需 Blender 即可复核全部 GLB，`just check unit` 运行模型加载的单测。对局物品另在 `items` 展示场景核对导入结果。

模型校验失败时，用 `just check blender <id>` 单独复核，按诊断中的部件名修改 bpy 源后重新导出。
