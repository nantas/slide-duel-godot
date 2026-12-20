set shell := ["bash", "-eu", "-c"]
set positional-arguments
set working-directory := "../.."

[default]
[private]
default:
    @exec just help check

[doc("校验五层单向依赖、子进程超时、检查半径闭合、物理目录 Schema 与 ADR 基线。")]
architecture *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help check architecture ;; esac; \
      exec python3 -B scripts/check_architecture.py --strict "$@"

# 检查项目 GDScript 格式。
fmt ARG="":
    @case "${1:-}" in -h|--help) exec just help check fmt ;; '') ;; *) echo 'Usage: just check fmt' >&2; exit 2 ;; esac; \
      exec gdscript-formatter --reorder-code --check --exclude game/addons --exclude game/.godot --exclude game/reports game

# 检查项目 GDScript 风格。
lint ARG="":
    @case "${1:-}" in -h|--help) exec just help check lint ;; '') ;; *) echo 'Usage: just check lint' >&2; exit 2 ;; esac; \
      exec gdscript-formatter lint --exclude game/addons --exclude game/.godot --exclude game/reports game

[doc("以无窗口模式运行 gdUnit4。")]
[metadata("usage", "[SUITE [ARGV]...]")]
[metadata("argument", "[SUITE]", "单测目录或文件，默认 tests/unit/。也接受 game/ 或 res:// 前缀。")]
[metadata("argument", "[ARGV]", "其余参数转发给 gdUnit4。")]
unit SUITE='tests/unit/' *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help check unit ;; esac; \
      exec bash scripts/run-gdunit.sh headless "$@"

[doc("以 60 Hz 复跑单条投放或整份清单，导出轨迹并定位首个偏离步。")]
[metadata("usage", "<record>")]
[metadata("argument", "<record>", "投放 .bin 或 manifest.json，支持 game/、res:// 和绝对路径。")]
[metadata("option", "--official", "加载正式对局场景并按记录释放。")]
[metadata("option", "--out <dir>", "新建轨迹目录，默认位于 game/reports/physics_replay/。")]
[metadata("option", "--compare <dir>", "逐步对比指定目录中的同名轨迹。")]
[metadata("example", "just check replay game/reports/duel_acceptance/<run_id>/manifest.json")]
replay *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help check replay ;; esac; \
      exec bash scripts/run-godot.sh --path game --headless --fixed-fps 60 -s res://tools/physics_replay.gd -- "$@"

[doc("比较 Godot 单测的候选与基线，输出文件状态和补丁以供审核。")]
[metadata("option", "--base <revision>", "直接使用指定基准。省略时取 main 与候选的共同祖先。")]
[metadata("option", "--head <revision>", "候选提交，默认 HEAD。")]
[metadata("option", "--staged", "以当前暂存树为候选，与 --head 互斥。")]
[metadata("example", "just check unit-review --base main --staged")]
unit-review *ARGS:
    @case "${1:-}" in -h|--help) exec just help check unit-review ;; esac; \
      exec python3 -B scripts/unit_test_review.py "$@"

[doc("按 Git 变更运行受影响的检查。")]
[metadata("option", "--dry-run", "显示所选检查及触发路径。")]
affected *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help check affected ;; esac; \
      exec python3 -B just/check/run-affected-checks.py "$@"

# 检查 Git 跟踪的 Markdown 正文标点。
punctuation ARG="":
    @case "${1:-}" in -h|--help) exec just help check punctuation ;; '') ;; *) echo 'Usage: just check punctuation' >&2; exit 2 ;; esac; \
      exec python3 -B scripts/check_punctuation.py

# 运行 Python 开发工具的回归测试。
scripts ARG="":
    @case "${1:-}" in -h|--help) exec just help check scripts ;; '') ;; *) echo 'Usage: just check scripts' >&2; exit 2 ;; esac; \
      python3 -B -c 'import os, subprocess, sys; env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}; raise SystemExit(subprocess.call([sys.executable, "-B", "-m", "unittest", "discover", "-s", "scripts/tests", "-p", "*_test.py"], env=env))'

# 按暂存区选查格式、lint、标点和工具测试。完整验证使用 check affected。
pre-commit ARG="":
    @case "${1:-}" in -h|--help) exec just help check pre-commit ;; '') ;; *) echo 'Usage: just check pre-commit' >&2; exit 2 ;; esac; \
      exec python3 -B just/check/run-affected-checks.py --pre-commit

# 校验已落地的锁定素材。
assets ARG="":
    @case "${1:-}" in -h|--help) exec just help check assets ;; '') ;; *) printf '未知参数：%s。\n请查看 `just help check assets`。\n' "$1" >&2; exit 2 ;; esac; \
      if [[ -e game/assets/assets.lock.json || -L game/assets/assets.lock.json ]]; then exec just assets verify; fi; \
      echo "No asset lock. Skipping asset verification."

[doc("只读校验 .sculta 原型模型。省略路径时扫描 game/ 下的全部源文件。")]
[metadata("usage", "[PATHS...]")]
[metadata("argument", "[PATHS...]", ".sculta 文件或目录，默认扫描 game/ 下除 addons、.godot 和 reports 外的全部源文件。")]
[metadata("example", "just check sculta game/shared/models")]
sculta *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help check sculta ;; esac; \
      exec python3 -B scripts/sculta.py check "$@"

[doc("只读核对 Blender 模型源、清单、GLB 与初始装配间隙，无需安装 Blender。")]
[metadata("usage", "[ID]")]
[metadata("argument", "[ID]", "模型 ID，省略时检查所有登记的 Blender 模型。")]
[metadata("example", "just check blender hotdog")]
blender *ARGS:
    @case "${1:-}" in -h|--help) exec just help check blender ;; esac; \
      exec python3 -B scripts/blender_export.py check "$@"

[doc("无头采集物品 §9 物理分布指标并打印汇总表。")]
[metadata("usage", "[--items <id1,id2>] [--mode all|baseline|gameplay] [--out <json>]")]
[metadata("example", "just check calibration --items mug,piggy_bank,hotdog")]
calibration *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help check calibration ;; esac; \
      exec python3 -B scripts/physics_solidify.py report "$@"

[doc("分析或固化物理实验室草稿，产出受影响物品清单、§9 前后对比与审阅链接。")]
[metadata("usage", "<impact|solidify> [ARGS...]")]
[metadata("example", "just check solidify impact")]
solidify *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help check solidify ;; esac; \
      exec python3 -B scripts/physics_solidify.py "$@"

# 运行全部素材、Sculta、Blender、格式、lint、标点、工具测试和单测。
all ARG="":
    @case "${1:-}" in -h|--help) exec just help check all ;; '') ;; *) echo 'Usage: just check all' >&2; exit 2 ;; esac; \
      just check assets && just check sculta && just check blender && just check fmt && just check lint && just check punctuation && just check architecture && just check scripts && exec just check unit
