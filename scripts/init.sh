#!/usr/bin/env bash
set -eu

if ! python3 -B -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 9) else 1)'; then
    printf 'Python 3.9 或更高版本为必需。\n' >&2
    exit 1
fi

missing=0
for tool in git python3 "${GODOT_BIN:-godot}" gdscript-formatter cog "${BLENDER_BIN:-blender}"; do
    if ! command -v "$tool" >/dev/null; then
        printf '缺少开发工具：%s\n' "$tool" >&2
        missing=1
    fi
done
if (( missing )); then
    exit 1
fi

for hook in .githooks/pre-commit .githooks/commit-msg; do
    if [[ ! -x "$hook" ]]; then
        printf 'Git hook 不可执行：%s\n' "$hook" >&2
        exit 1
    fi
done

if hooks_path=$(git config --get core.hooksPath); then
    printf 'Git hooks 路径：%s\n' "$hooks_path"
elif [[ $? -eq 1 ]]; then
    git config --local core.hooksPath .githooks
    printf '已启用仓库 Git hooks。\n'
else
    exit 1
fi

godot_bin="${GODOT_BIN:-godot}"
if ! godot_version="$("$godot_bin" --version 2>&1)"; then
    printf '无法读取 Godot 版本：%s\n' "$godot_bin" >&2
    exit 1
fi
python3 -B -c 'import sys; sys.path.insert(0, "scripts"); import web_preview; raise SystemExit(web_preview.report_toolchain(sys.argv[1]))' "$godot_version"
