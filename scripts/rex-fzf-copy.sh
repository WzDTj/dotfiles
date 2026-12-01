#!/usr/bin/env bash
set -euo pipefail

if ! command -v fzf >/dev/null 2>&1; then
  echo "Error: 'fzf' command not found." >&2
  exit 1
fi

if command -v rg >/dev/null 2>&1; then
  list_cmd=(rg --files --hidden --follow -g '!.git/*' -g '!node_modules/*')
elif command -v fd >/dev/null 2>&1; then
  list_cmd=(fd --type f --hidden --follow --exclude .git --exclude node_modules)
else
  list_cmd=(find . -type f -not -path '*/.git/*' -not -path '*/node_modules/*')
fi

if command -v bat >/dev/null 2>&1; then
  preview_cmd='bat --color=always --style=numbers --line-range :200 -- {}'
else
  preview_cmd='nl -ba -- {} 2>/dev/null | head -n 200'
fi

selected="$("${list_cmd[@]}" 2>/dev/null | fzf \
  --multi \
  --height=100% \
  --layout=reverse \
  --border=rounded \
  --prompt='File > ' \
  --header='Enter: copy path | Tab: multi-select | Esc: close' \
  --preview="$preview_cmd" \
  --preview-window='right:55%:wrap' \
)" || exit 0

if [[ -n "$selected" ]]; then
  printf '%s' "$selected" | pbcopy
fi
