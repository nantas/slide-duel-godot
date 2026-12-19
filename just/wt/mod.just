set shell := ["bash", "-eu", "-c"]
set positional-arguments
set working-directory := "../.."

# 列出本仓 worktree 命令，并提示单个命令的帮助怎么查看
[default]
[private]
default:
    @exec just help wt

[doc("在 GODOT_WORKTREE_DIR 下创建并初始化关联 worktree，默认放在主检出旁。")]
[metadata("usage", "<name> [branch]")]
[metadata("argument", "<name>", "worktree 目录名。")]
[metadata("argument", "[branch]", "分支名，默认使用 <name>。")]
add NAME="" BRANCH="":
    #!/usr/bin/env bash
    set -eu
    case "$1" in '' ) printf 'Missing worktree name.\nSee `just help wt add`.\n' >&2; exit 2 ;; -h|--help) exec just help wt add ;; esac
    target="$(just wt path "$1")"
    branch="${2:-$1}"
    git check-ref-format --branch "$branch" >/dev/null
    if git show-ref --verify --quiet "refs/heads/$branch"; then
        git worktree add -- "$target" "$branch"
    else
        git worktree add -b "$branch" -- "$target" HEAD
    fi
    cd "$target"
    if just init; then
        exit 0
    else
        result=$?
        printf 'worktree 已创建。请进入 %s 后重试 just init。\n' "$target" >&2
        exit "$result"
    fi

[doc("列出本仓 Git 注册的 worktree。")]
list ARG="":
    @case "${1:-}" in -h|--help) exec just help wt list ;; '') exec git worktree list ;; *) echo 'Usage: just wt list' >&2; exit 2 ;; esac

[doc("输出指定名称对应的 worktree 绝对路径。")]
[metadata("usage", "<name>")]
[metadata("argument", "<name>", "worktree 目录名。")]
path NAME="":
    @case "$1" in '' ) printf 'Missing worktree name.\nSee `just help wt path`.\n' >&2; exit 2 ;; -h|--help) exec just help wt path ;; *) exec python3 -B scripts/worktree.py path "$1" ;; esac

[doc("移除干净的 worktree。")]
[metadata("usage", "<name>")]
[metadata("argument", "<name>", "worktree 目录名。")]
remove NAME="":
    @case "$1" in \
      '' ) printf 'Missing worktree name.\nSee `just help wt remove`.\n' >&2; exit 2 ;; \
      -h|--help) exec just help wt remove ;; \
      *) python3 -B scripts/worktree.py remove "$1" ;; \
    esac

[doc("在指定 worktree 中以无窗口模式运行 gdUnit4。")]
[metadata("usage", "<name> [ARGV]...")]
[metadata("argument", "<name>", "worktree 目录名。")]
[metadata("argument", "[ARGV]...", "零个或多个参数，按原顺序传给指定 worktree 的 just check unit。")]
test NAME="" *ARGS:
    @case "$1" in \
      '' ) printf 'Missing worktree name.\nSee `just help wt test`.\n' >&2; exit 2 ;; \
      -h|--help) exec just help wt test ;; \
      *) python3 -B scripts/worktree.py test "$@" ;; \
    esac
