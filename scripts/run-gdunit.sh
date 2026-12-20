#!/usr/bin/env bash
set -eu

script_dir="$(cd "$(dirname "$0")" && pwd)"

mode="$1"
if [[ "$mode" != headless && "$mode" != window ]]; then
    printf '错误：gdUnit4 mode 只能是 headless 或 window。\n' >&2
    exit 2
fi
suite="${2#res://}"
suite="${suite#game/}"
shift 2

for arg in "$@"; do
    case "$arg" in
        --|++) break ;;
        -d|--debug)
            printf '错误：gdUnit4 无窗口运行传 -d 会在遇到运行时错误后因 LocalDebugger EOF 退出而崩溃（0x1d8）。无窗口单测请直接用 just check unit。\n' >&2
            exit 2 ;;
        --quit|--quit-after|--quit-after=*)
            printf '错误：--quit / --quit-after 会在 gdUnit4 协程收尾前强退，导致 0x1d8 崩溃。入口冒烟请用 just play --headless --quit-after 5。\n' >&2
            exit 2 ;;
    esac
done

if [[ "$mode" == headless ]]; then
    set -- --headless --ignoreHeadlessMode "$@"
fi

bash "$script_dir/run-godot.sh" --headless --quiet --path game --import

skip_summary_check=0
for arg in "$@"; do
    case "$arg" in
        -h|--help|--info)
            skip_summary_check=1
            break
            ;;
    esac
done

log_file="$(mktemp)"
trap 'rm -f "$log_file"' EXIT

set +e
bash "$script_dir/run-godot.sh" --path game -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd --add "res://$suite" "$@" 2>&1 | tee "$log_file"
pipe_status=("${PIPESTATUS[@]}")
set -e

rc_godot="${pipe_status[0]:-1}"
rc_tee="${pipe_status[1]:-1}"
if (( rc_godot != 0 )); then
    exit "$rc_godot"
fi
if (( rc_tee != 0 )); then
    exit "$rc_tee"
fi

if (( ! skip_summary_check )); then
    last_summary="$(grep -E 'Executed test cases[[:space:]]*:' "$log_file" | tail -n 1 || true)"
    if ! printf '%s\n' "$last_summary" | grep -Eq 'Executed test cases[[:space:]]*:[[:space:]]*\([1-9][0-9]*/[1-9][0-9]*\)'; then
        printf '错误：未发现或未执行任何 gdUnit4 测试用例（套件：res://%s）。\n' "$suite" >&2
        exit 1
    fi
fi
