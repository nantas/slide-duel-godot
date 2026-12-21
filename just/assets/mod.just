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

[doc("用 Blender 5.3.1 和 FFmpeg 生成单件五视图或按镜头清单拍摄无声视频。")]
[metadata("usage", "<ID> | --shots <JSON>")]
[metadata("argument", "<ID>", "模型清单中的 ID，使用已导出的 GLB。")]
[metadata("option", "--shots <JSON>", "组合场景清单，与单件 ID 二选一。")]
[metadata("option", "--out <DIR>", "仓库外的新目录或空目录，省略时自动分配临时目录。")]
[metadata("example", "just assets preview mug")]
[metadata("example", "just assets preview --shots experimental/duel-opening/race.json --out ~/Movies/duel-race")]
preview *ARGS:
    @case "${1:-}" in -h|--help) exec just help assets preview ;; esac; \
      exec python3 -B scripts/blender_preview.py "$@"
