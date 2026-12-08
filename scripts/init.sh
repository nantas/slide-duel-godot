#!/usr/bin/env bash
set -eu

missing=0
for tool in git python3 "${GODOT_BIN:-godot}" gdscript-formatter cog "${SCULTA_BIN:-sculta}"; do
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
