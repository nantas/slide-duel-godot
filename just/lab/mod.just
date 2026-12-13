set shell := ["bash", "-eu", "-c"]
set positional-arguments
set working-directory := "../.."

[default]
[private]
default:
    @exec just help lab

[doc("启动指定的 Playtest 场景。")]
[metadata("usage", "<scene> [ARGV]...")]
[metadata("argument", "<scene>", "game/playtests/ 下的场景名，省略 _playtest.tscn。")]
[metadata("argument", "[ARGV]...", "其余参数转发给 Godot。")]
playtest SCENE *ARGS:
    #!/usr/bin/env bash
    set -eu
    case "$#:$1" in 1:-h|1:--help) exec just help lab playtest ;; esac
    scene="playtests/${1}_playtest.tscn"
    shift
    if [[ ! -f "game/$scene" ]]; then
        printf '找不到体验场景：%s\n' "$scene" >&2
        exit 1
    fi
    exec bash scripts/run-godot.sh --path game "res://$scene" "$@"

[doc("以 60 Hz 复跑单条投放或整份清单，导出轨迹并定位首个偏离步。")]
[metadata("usage", "<record>")]
[metadata("argument", "<record>", "投放 .bin 或 manifest.json，支持 game/、res:// 和绝对路径。")]
[metadata("option", "--official", "加载正式对局场景并按记录释放。")]
[metadata("option", "--out <dir>", "新建轨迹目录，默认位于 game/reports/physics_replay/。")]
[metadata("option", "--compare <dir>", "逐步对比指定目录中的同名轨迹。")]
[metadata("example", "just lab replay game/reports/duel_acceptance/<run_id>/manifest.json")]
replay *ARGS:
    #!/usr/bin/env bash
    set -eu
    case "$#:${1:-}" in 1:-h|1:--help) exec just help lab replay ;; esac
    exec bash scripts/run-godot.sh --path game --headless --fixed-fps 60 -s res://tools/physics_replay.gd -- "$@"

[doc("启动 Playtest 场景并在 game/reports/ 下采集隔离证据。")]
[metadata("usage", "<scene> [-- ARGV...]")]
[metadata("argument", "<scene>", "game/playtests/ 下的场景名，省略 _playtest.tscn。")]
[metadata("option", "--seed <int>", "确定性随机种子，默认 1。")]
[metadata("option", "--timeout <sec>", "进程超时秒数，默认 30。")]
[metadata("option", "--out-dir <path>", "自定义证据目录，默认写入 game/reports/playtests/。")]
[metadata("option", "--interactive", "以人工交互模式启动，等待关闭窗口后收尾。")]
[metadata("example", "just lab capture smoke --seed 42")]
capture *ARGS:
    #!/usr/bin/env bash
    set -eu
    case "$#:${1:-}" in 1:-h|1:--help) exec just help lab capture ;; esac
    exec python3 -B scripts/playtest_lab.py capture "$@"

[doc("校验 Playtest 证据目录的截图、日志、输入与候选版本绑定。")]
[metadata("usage", "<evidence_dir>")]
[metadata("argument", "<evidence_dir>", "待校验的证据目录路径。")]
[metadata("option", "--expected-head <sha>", "显式指定预期的 HEAD 提交 SHA。")]
[metadata("option", "--expected-tree <sha>", "显式指定预期的暂存树 SHA（git write-tree）。")]
[metadata("example", "just lab verify game/reports/playtests/smoke/<run_id>")]
verify *ARGS:
    #!/usr/bin/env bash
    set -eu
    case "$#:${1:-}" in 1:-h|1:--help) exec just help lab verify ;; esac
    exec python3 -B scripts/playtest_lab.py verify "$@"

[doc("将两段录像或两张截图合成左旧右新的 PR 对比媒体，文件不超过 10 MB。需要 FFmpeg 和 ffprobe。")]
[metadata("usage", "<old> <new>")]
[metadata("argument", "<old>", "左侧旧版录像（MP4，需 libx264 编码器）或截图（PNG、JPEG，需支持色彩和透明度转换的 FFmpeg，如 9）。")]
[metadata("argument", "<new>", "右侧新版录像或截图，须与旧版同属录像或截图。")]
[metadata("option", "-o, --output <path>", "新建的输出路径。录像输出 MP4，默认 comparison.mp4。截图输出 PNG，默认 comparison.png。")]
[metadata("option", "--old-label <text>", "左侧标签，默认「旧」。自定义文字需要 FFmpeg 的 drawtext。")]
[metadata("option", "--new-label <text>", "右侧标签，默认「新」。自定义文字需要 FFmpeg 的 drawtext。")]
[metadata("example", "just lab compare before.mp4 after.mp4 -o comparison.mp4")]
[metadata("example", "just lab compare before.png after.png -o comparison.png")]
compare *ARGS:
    #!/usr/bin/env bash
    set -eu
    case "$#:${1:-}" in 1:-h|1:--help) exec just help lab compare ;; esac
    python3 -B scripts/compose_comparison.py "$@" || {
        status=$?
        printf 'See `just help lab compare`.\n' >&2
        exit "$status"
    }

# 在有显示环境时运行 gdUnit4，参数同 just check unit。
[metadata("usage", "[SUITE [ARGV]...]")]
[metadata("argument", "[SUITE]", "单测目录或文件，默认 tests/unit/。")]
[metadata("argument", "[ARGV]...", "其余参数转发给 gdUnit4。")]
window SUITE='tests/unit/' *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help lab window ;; esac; \
      exec bash scripts/run-gdunit.sh window "$@"
