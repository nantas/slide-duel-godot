set shell := ["bash", "-eu", "-c"]
set positional-arguments
set working-directory := "../.."
set no-exit-message

[default]
[private]
default:
    @exec just help assets

[doc("从本地资产仓按当前锁恢复原件。")]
[metadata("option", "--dry-run", "验证交付及本地路径，只显示将写入的原件。")]
[metadata("example", "GODOT_ASSETS_DIR=/path/to/art just assets sync")]
sync *ARGS:
    @case "${1:-}" in -h|--help) exec just help assets sync ;; esac; \
      exec python3 -B scripts/assets.py sync "$@"

[doc("校验当前 worktree 中锁定原件的字节。")]
verify *ARGS:
    @case "${1:-}" in -h|--help) exec just help assets verify ;; esac; \
      exec python3 -B scripts/assets.py verify "$@"

[doc("校验已锁定的原件，再运行工程的 Godot 导入。")]
import *ARGS:
    @case "${1:-}" in -h|--help) exec just help assets import ;; esac; \
      exec python3 -B scripts/assets.py import "$@"

[doc("从本地资产仓验证候选交付并切换原件和资产锁。")]
[metadata("usage", "<LOCK>")]
[metadata("argument", "<LOCK>", "候选资产锁 JSON 文件。")]
[metadata("option", "--dry-run", "验证交付及本地路径，只显示切换计划。")]
[metadata("example", "just assets checkout /path/to/candidate.json --dry-run")]
checkout *ARGS:
    @case "${1:-}" in -h|--help) exec just help assets checkout ;; esac; \
      exec python3 -B scripts/assets.py checkout "$@"

[doc("把 Sculta 原型模型编译为 glTF。门禁通过后才写入 .glb，可选输出预览图。")]
[metadata("usage", "<SRC>")]
[metadata("argument", "<SRC>", "Sculta 源文件。")]
[metadata("option", "--out <GLB>", "输出路径，默认为源文件同目录同名的 .glb。")]
[metadata("option", "--preview <PNG>", "输出工作室预览图的路径。")]
[metadata("option", "--view <VIEW>", "预览视角：quad / front / back / right / left / top / iso，默认 quad。")]
[metadata("option", "--size <PX>", "预览图边长像素，默认 512。")]
[metadata("option", "--unit <UNIT>", "模型单位：m / cm / mm / um / in / ft，默认 m。")]
[metadata("example", "just assets sculta game/shared/models/prototype_block.sculta --preview /tmp/prototype_block.png")]
sculta *ARGS:
    @case "${1:-}" in -h|--help) exec just help assets sculta ;; esac; \
      exec python3 -B scripts/sculta.py build "$@"

[doc("用 Blender 5.3.1 无界面导出单件模型，校验通过后替换 GLB。可用 BLENDER_BIN 指定命令。")]
[metadata("usage", "<ID>")]
[metadata("argument", "<ID>", "duel_assets.json 中登记的 Blender 模型 ID。")]
[metadata("example", "just assets blender hotdog")]
blender *ARGS:
    @case "${1:-}" in -h|--help) exec just help assets blender ;; esac; \
      exec python3 -B scripts/blender_export.py build "$@"

[doc("用 Blender 5.3.1 无界面逐件导出并校验清单中的全部 Blender 模型。")]
blender-all *ARGS:
    @case "${1:-}" in -h|--help) exec just help assets blender-all ;; esac; \
      exec python3 -B scripts/blender_export.py build-all "$@"

[private]
alias upgrade := checkout
