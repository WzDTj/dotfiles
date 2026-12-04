#!/usr/bin/env zsh
set -euo pipefail

push_and_merge() {
    if [[ -z "${1:-}" ]]; then
        echo "请提供目标分支作为参数。"
        return 1
    fi

    local current_branch
    current_branch="$(git rev-parse --abbrev-ref HEAD)"

    git push origin "$current_branch"
    git checkout "$1"
    git pull origin "$1"
    git merge "$current_branch"
    git push origin "$1"

    echo "分支推送并合并完成。"
}

push_and_merge "$@"
