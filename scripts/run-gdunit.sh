#!/usr/bin/env bash
set -eu

mode="$1"
suite="${2#res://}"
suite="${suite#game/}"
shift 2

godot_bin="${GODOT_BIN:-godot}"
if [[ "$mode" == headless ]]; then
    set -- --headless --ignoreHeadlessMode "$@"
fi

"$godot_bin" --headless --quiet --path game --import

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
"$godot_bin" --path game -s -d res://addons/gdUnit4/bin/GdUnitCmdTool.gd --add "res://$suite" "$@" 2>&1 | tee "$log_file"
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
