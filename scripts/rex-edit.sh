#!/usr/bin/env bash
set -euo pipefail

EDITOR_CMD="${EDITOR:-nvim}"

if [[ -z "${REX_BLOCK:-}" ]] || ! command -v rex >/dev/null 2>&1; then
  exec "$EDITOR_CMD" "$@"
fi

open_in_right_sibling_area() {
  command -v jq >/dev/null 2>&1 || return 1

  local inspect_json after_anchor payload
  inspect_json="$(rex session inspect -s "$REX_BLOCK" --json 2>/dev/null)" || return 1

  # If the current pane sits on the left side of any horizontal split
  # (e.g. the 20% sidebar Yazi, even when Lazygit is also open on the right),
  # split its right sibling area on the left edge so the sidebar keeps its width.
  after_anchor="$(printf '%s' "$inspect_json" | jq -r --arg blk "$REX_BLOCK" '
    .windows[]
    | select(any(.layers[]; .kind == "tiled" and any(.blocks[]; .block_id == $blk)))
    | .layers[]
    | select(.kind == "tiled")
    | .layout
    | .. | objects
    | select(.direction? == "horizontal" and .before?.block_id? == $blk)
    | (.after.split.split_id // .after.block_id // empty)
  ' | head -n 1)"

  [[ -n "$after_anchor" ]] || return 1

  payload="$(jq -n \
    --arg anchor "$after_anchor" \
    --arg cwd "$PWD" \
    --arg editor "$EDITOR_CMD" \
    --args \
    '{
      anchor_id: $anchor,
      direction: "horizontal",
      side: "before",
      ratio: 0.5,
      focus: true,
      layout: {
        block: {
          flavor: "com.superlogical.terminal.shell",
          label: "nvim",
          options: {
            command: ([$editor] + $ARGS.positional),
            interactive: true,
            cwd: $cwd,
            path_prepend: ["/opt/homebrew/bin", "/usr/local/bin"],
            exit: { on_completion: true }
          }
        }
      }
    }' -- "$@")"

  printf '%s' "$payload" | rex api call -s "$REX_BLOCK" session.new_split - >/dev/null
}

if open_in_right_sibling_area "$@"; then
  exit 0
fi

if rex split -b "$REX_BLOCK" --split=right --interactive -c "$PWD" --label nvim -- "$EDITOR_CMD" "$@" >/dev/null 2>&1; then
  exit 0
fi

exec "$EDITOR_CMD" "$@"
