#!/usr/bin/env bash
set -eu

project=game
import=0
expect=
for arg in "$@"; do
    if [[ -n "$expect" ]]; then
        case "$expect" in
            path) project="$arg" ;;
            log)
                if [[ "$arg" == /dev/* || -c "$arg" || -b "$arg" ]]; then
                    printf '错误：Godot 4.7.1 RotatedFileLogger 会因设备日志路径崩溃；请省略 --log-file 或使用普通临时文件路径：%s\n' "$arg" >&2
                    exit 2
                fi ;;
        esac
        expect=
        continue
    fi
    case "$arg" in
        --|++) break ;;
        --path) expect=path ;;
        --import) import=1 ;;
        --log-file) expect=log ;;
        --log-file=*)
            value="${arg#--log-file=}"
            if [[ "$value" == /dev/* || -c "$value" || -b "$value" ]]; then
                printf '错误：Godot 4.7.1 RotatedFileLogger 会因设备日志路径崩溃；请省略 --log-file 或使用普通临时文件路径：%s\n' "$value" >&2
                exit 2
            fi ;;
        -d|--debug)
            if [[ ! -t 0 ]]; then
                printf '错误：非交互 LocalDebugger 遇到 EOF 会退出，导致 Godot 4.7.1 关闭时发生 0x1d8 崩溃；请省略 -d 或在 TTY 中交互运行。\n' >&2
                exit 2
            fi ;;
    esac
done

if (( import )); then
    while IFS= read -r -d '' font; do
        if [[ ! -f "$font.import" ]] || ! grep -Eq '^importer="keep"[[:space:]]*$' "$font.import"; then
            printf '错误：字体 %s 缺少安全导入配置。请在同名 .woff2.import 中添加：\n[remap]\nimporter="keep"\n' "$font" >&2
            exit 2
        fi
    done < <(find "$project" \( -name .godot -o -name addons -o -name reports \) -type d -prune -o -type f -name '*.woff2' -print0)
fi

exec "${GODOT_BIN:-godot}" "$@"
