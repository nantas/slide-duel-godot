#!/usr/bin/env bash
set -eu

cd "$(dirname "$0")/.."
source_repo="$HOME/dev/hardpixel-games/dwbonk-godot"
source_ref=refs/dwbonk/main
reviewed_file=scripts/dwbonk-reviewed.txt
read_reviewed_sha() {
    IFS= read -r reviewed < "$reviewed_file"
    if [[ ! "$reviewed" =~ ^[0-9a-f]{40}$ ]]; then
        printf '非法审核基线 SHA：%s\n' "$reviewed" >&2
        exit 1
    fi
    printf '%s' "$reviewed"
}

case "${1:-sync}" in
    sync)
        sync_repo="$source_repo"
        case "${2:-}" in
            '') ;;
            --remote) sync_repo=$(git -C "$source_repo" remote get-url origin) ;;
            *) printf 'Unknown sync option: %s\n' "$2" >&2; exit 2 ;;
        esac
        GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=30 \
        git fetch --quiet --no-tags --no-write-fetch-head --no-recurse-submodules \
            --no-auto-maintenance "$sync_repo" "+refs/heads/main:$source_ref"
        tip=$(git rev-parse --verify "$source_ref^{commit}")
        printf 'DWBonk main %s\n' "$tip"
        ;;
    pending)
        tip=$(git rev-parse --verify "$source_ref^{commit}")
        reviewed=$(read_reviewed_sha)
        printf '已审核 %s\n待审核 %s\n' "$reviewed" "$tip"
        if ! git merge-base --is-ancestor "$reviewed" "$tip"; then
            printf '审核基线不在当前 main 历史中，请核对基线和上游历史。\n' >&2
            exit 1
        fi
        git --no-pager log --oneline --topo-order "$reviewed..$tip"
        ;;
    *)
        printf '用法：bash scripts/sync-dwbonk.sh [sync [--remote]|pending]\n' >&2
        exit 2
        ;;
esac
