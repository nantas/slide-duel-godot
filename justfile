set shell := ["bash", "-eu", "-c"]
set positional-arguments
set dotenv-load

# GDScript 检查、标点、工具回归、单测和按变更选查。
mod check 'just/check'
# 用 Blender 5.3.1 从 bpy 真源导出 3D 模型。
mod assets 'just/assets'
# 导出 Web 预览，并在本机与局域网提供访问。
mod preview 'just/preview'
# 创建、查询和验证 Git worktree。
mod wt 'just/wt'

[default]
[private]
default:
    @python3 -B just/help.py

[doc("显示命令总览或单条命令的用法。")]
[metadata("usage", "[CMD [SUBCMD]]")]
[metadata("argument", "[CMD]", "顶层命令或分组，省略时显示总览。")]
[metadata("argument", "[SUBCMD]", "分组中的命令，例如 assets 下的 blender。")]
[no-exit-message]
help *COMMAND:
    @python3 -B just/help.py "$@"

# 检查开发工具并启用仓库 Git hooks。
init ARG="":
    @case "${1:-}" in -h|--help) exec just help init ;; '') exec bash scripts/init.sh ;; *) echo 'Usage: just init' >&2; exit 2 ;; esac

# 建立 Godot 资源和脚本类缓存。
import ARG="":
    @case "${1:-}" in -h|--help) exec just help import ;; '') exec bash scripts/run-godot.sh --headless --path game --import ;; *) echo 'Usage: just import' >&2; exit 2 ;; esac

# 启动项目。可把 Godot 参数放在命令末尾。
[metadata("usage", "[ARGV]...")]
[metadata("argument", "[ARGV]...", "转发给 Godot 的参数。")]
play *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help play ;; esac; \
      exec bash scripts/run-godot.sh --path game "$@"

# 格式化项目 GDScript。
fmt ARG="":
    @case "${1:-}" in -h|--help) exec just help fmt ;; '') ;; *) echo 'Usage: just fmt' >&2; exit 2 ;; esac; \
      exec gdscript-formatter --reorder-code --exclude game/addons --exclude game/.godot --exclude game/reports game
