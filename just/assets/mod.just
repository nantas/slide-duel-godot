set shell := ["bash", "-eu", "-c"]
set positional-arguments
set working-directory := "../.."
set no-exit-message

[default]
[private]
default:
    @exec just help assets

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
