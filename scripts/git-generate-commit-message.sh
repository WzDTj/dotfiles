#!/usr/bin/env bash
set -euo pipefail

PRINT_ONLY=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --print-only)
      PRINT_ONLY=true
      shift
      ;;
    -h|--help)
      cat <<'EOF'
Usage: git-generate-commit-message.sh [--print-only]

  --print-only  Print the generated commit subject to stdout and exit without committing.
EOF
      exit 0
      ;;
    *)
      echo "Error: unknown option '$1'." >&2
      exit 1
      ;;
  esac
done

MODEL="${AI_COMMIT_MODEL:-gpt-6-luna}"
DIFF_LIMIT="${AI_COMMIT_DIFF_LIMIT:-12000}"

if [[ ! "$DIFF_LIMIT" =~ ^[1-9][0-9]*$ ]]; then
  echo "Error: AI_COMMIT_DIFF_LIMIT must be a positive integer without leading zeros." >&2
  exit 1
fi

if ! command -v codex >/dev/null 2>&1; then
  echo "Error: 'codex' command not found." >&2
  exit 1
fi

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "Error: current directory is not a git repository." >&2
  exit 1
fi

TEMP_DIR="$(mktemp -d)"
CODEX_PID=""
MSG=""
STAGED_TREE=""

cleanup() {
  if [[ -n "$CODEX_PID" ]]; then
    kill "$CODEX_PID" 2>/dev/null || true
    wait "$CODEX_PID" 2>/dev/null || true
  fi
  rm -rf "$TEMP_DIR"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

cat > "$TEMP_DIR/instructions" <<'EOF'
Generate one English Git commit subject from the supplied staged changes. Use imperative mood, at most 50 characters, and Conventional Commits when suitable. Return the subject only. Do not invoke tools.
EOF

generate_message() {
  local files diff base tree prompt line candidate="" status=0
  base="$(git rev-parse --verify HEAD 2>/dev/null || git hash-object -w -t tree /dev/null)" || return 1
  tree="$(git write-tree)" || return 1
  files="$(git diff --name-only "$base" "$tree")" || return 1
  if [[ -z "$files" ]]; then
    echo "No staged changes. Stage files first." >&2
    return 1
  fi

  diff="$(git diff --no-color --no-ext-diff --no-textconv --unified=1 "$base" "$tree")" || return 1
  if [[ "${#diff}" -gt "$DIFF_LIMIT" ]]; then
    diff="${diff:0:DIFF_LIMIT}"$'\n'"[Diff truncated to $DIFF_LIMIT characters.]"
  fi

  prompt="$(cat <<EOF
Generate ONE concise git commit subject line.
Use only the supplied staged changes; do not read files or run tools.

Rules:
- Max 50 chars
- Imperative mood
- Conventional Commit style if suitable
- Output subject only, no code block, no explanation

Staged files:
$files

Staged diff:
$diff
EOF
)" || return 1

  if [[ "$PRINT_ONLY" == false ]]; then
    printf 'Generating commit message...\n' >&2
  fi
  : > "$TEMP_DIR/message" || return 1
  codex exec \
    --model "$MODEL" \
    --ignore-user-config \
    --cd "$TEMP_DIR" \
    --skip-git-repo-check \
    -c 'model_reasoning_effort="low"' \
    -c "model_instructions_file=\"$TEMP_DIR/instructions\"" \
    -c 'project_doc_max_bytes=0' \
    -c 'web_search="disabled"' \
    -c 'analytics.enabled=false' \
    -c 'otel.metrics_exporter="none"' \
    --disable plugins --disable apps --disable memories \
    --disable multi_agent --disable skill_search --disable hooks \
    --disable shell_tool --disable unified_exec --disable shell_snapshot \
    --sandbox read-only \
    --ephemeral \
    --output-last-message "$TEMP_DIR/message" \
    - <<< "$prompt" >/dev/null 2>"$TEMP_DIR/error" &
  CODEX_PID=$!
  wait "$CODEX_PID" || status=$?
  CODEX_PID=""

  if [[ "$status" -ne 0 ]]; then
    echo "Error: failed to generate commit message with model '$MODEL'." >&2
    cat "$TEMP_DIR/error" >&2
    return 1
  fi

  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line//$'\r'/}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    case "$line" in
      ''|'```'*) continue ;;
    esac
    candidate="$line"
    break
  done < "$TEMP_DIR/message"

  if [[ -z "$candidate" ]]; then
    echo "Error: Codex returned an empty commit message." >&2
    return 1
  fi

  MSG="$candidate"
  STAGED_TREE="$tree"
}

generate_message

if [[ "$PRINT_ONLY" == true ]]; then
  printf '%s\n' "$MSG"
  exit 0
fi

while true; do
  printf '\nSuggested commit message:\n-------------------------\n%s\n-------------------------\n' "$MSG"
  read -r -p "[y] commit, [e] edit, [r] regenerate, [n] cancel: " action || break

  case "$action" in
    y|Y)
      current_tree="$(git write-tree)" || exit 1
      if [[ "$current_tree" != "$STAGED_TREE" ]]; then
        echo "Staged changes have changed. Regenerate the message before committing." >&2
        continue
      fi
      git commit -m "$MSG"
      exit 0
      ;;
    e|E)
      read -r -p "Edit message: " edited || break
      edited="${edited#"${edited%%[![:space:]]*}"}"
      edited="${edited%"${edited##*[![:space:]]}"}"
      if [[ -z "$edited" ]]; then
        echo "Commit message cannot be empty." >&2
        continue
      fi
      MSG="$edited"
      ;;
    r|R)
      generate_message || continue
      ;;
    n|N)
      break
      ;;
    *)
      echo "Invalid choice. Use y/e/r/n."
      ;;
  esac
done

echo "Cancelled."
