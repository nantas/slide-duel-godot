#!/usr/bin/env bash
set -eu

project=
path_given=0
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
        --path) expect=path; path_given=1 ;;
        --path=*) project="${arg#--path=}"; path_given=1 ;;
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
    if (( ! path_given )); then
        if [[ -d game ]]; then
            project=game
        elif [[ -f project.godot ]]; then
            project=.
        fi
    fi
    if [[ ! -d "$project" || "$expect" == path ]]; then
        printf '错误：导入时找不到 Godot 工程目录：%s\n' "$project" >&2
        exit 2
    fi
    tmp_list="$(mktemp)"
    trap 'rm -f "$tmp_list"' EXIT
    if ! find "$project" \( -name .godot -o -name addons -o -name reports \) -type d -prune -o -type f -name '*.woff2' -print0 > "$tmp_list"; then
        printf '错误：无法扫描 Godot 工程目录：%s\n' "$project" >&2
        exit 2
    fi
    while IFS= read -r -d '' font; do
        if [[ ! -f "$font.import" ]] || ! grep -Eq '^importer="keep"[[:space:]]*$' "$font.import"; then
            printf '错误：字体 %s 缺少安全导入配置。请在同名 .woff2.import 中添加：\n[remap]\nimporter="keep"\n' "$font" >&2
            exit 2
        fi
    done < "$tmp_list"
    rm -f "$tmp_list"
    trap - EXIT
fi

exec "${GODOT_BIN:-godot}" "$@"
