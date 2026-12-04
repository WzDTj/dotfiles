#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_BASE="$(mktemp -d)"
trap 'rm -rf "$TMP_BASE"' EXIT

PASS=0
FAIL=0

assert_eq() {
  local expected="$1" actual="$2" msg="$3"
  if [[ "$expected" == "$actual" ]]; then
    PASS=$((PASS + 1))
  else
    echo "FAIL: $msg (expected='$expected', actual='$actual')" >&2
    FAIL=$((FAIL + 1))
  fi
}

assert_ok() {
  local msg="$1"
  shift
  if "$@"; then
    PASS=$((PASS + 1))
  else
    echo "FAIL: $msg (command exited non-zero: $*)" >&2
    FAIL=$((FAIL + 1))
  fi
}

assert_fail() {
  local msg="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "FAIL: $msg (expected non-zero exit: $*)" >&2
    FAIL=$((FAIL + 1))
  else
    PASS=$((PASS + 1))
  fi
}

# ---------------------------------------------------------------------------
# 1. deploy.sh tests (isolated fake $HOME)
# ---------------------------------------------------------------------------
test_deploy() {
  local fake_home="$TMP_BASE/home_deploy"
  mkdir -p "$fake_home"

  # --force and --backup are mutually exclusive
  assert_fail "deploy rejects --force + --backup" \
    env HOME="$fake_home" "$REPO_ROOT/scripts/deploy.sh" --force --backup

  # --dry-run creates nothing
  assert_ok "deploy --dry-run succeeds" \
    env HOME="$fake_home" "$REPO_ROOT/scripts/deploy.sh" --dry-run >/dev/null
  assert_eq "0" "$(find "$fake_home" -mindepth 1 | wc -l | tr -d ' ')" \
    "deploy --dry-run makes zero filesystem changes"

  # Fresh deploy succeeds and creates key symlinks
  assert_ok "fresh deploy succeeds" \
    env HOME="$fake_home" "$REPO_ROOT/scripts/deploy.sh" >/dev/null
  assert_eq "$REPO_ROOT/zsh/.zshrc" "$(readlink "$fake_home/.zshrc")" "deploy links .zshrc"
  assert_eq "$REPO_ROOT/nvim" "$(readlink "$fake_home/.config/nvim")" "deploy links nvim dir"
  assert_eq "$REPO_ROOT/agents/skills" "$(readlink "$fake_home/.gemini/antigravity-cli/skills")" "deploy links skills dir"
  assert_eq "$REPO_ROOT/rex/init.lua" "$(readlink "$fake_home/.config/rex/init.lua")" "deploy links rex init.lua"

  # Idempotent second run creates 0 links
  local out
  out="$(HOME="$fake_home" "$REPO_ROOT/scripts/deploy.sh")"
  if [[ "$out" == *"Created:"*"0 symlinks"* ]]; then
    PASS=$((PASS + 1))
  else
    echo "FAIL: second deploy should create 0 symlinks" >&2
    FAIL=$((FAIL + 1))
  fi

  # --backup preserves conflicting regular file
  rm "$fake_home/.tmux.conf"
  echo "custom" > "$fake_home/.tmux.conf"
  assert_ok "deploy --backup succeeds" \
    env HOME="$fake_home" "$REPO_ROOT/scripts/deploy.sh" --backup >/dev/null
  assert_eq "$REPO_ROOT/tmux/.tmux.conf" "$(readlink "$fake_home/.tmux.conf")" "deploy --backup replaces file with link"
  assert_eq "custom" "$(cat "$fake_home/.tmux.conf.bak")" "deploy --backup preserves original in .bak"

  # --force replaces wrong symlink
  ln -sfn /tmp/wrong-target "$fake_home/.tmux.conf"
  assert_ok "deploy --force succeeds" \
    env HOME="$fake_home" "$REPO_ROOT/scripts/deploy.sh" --force >/dev/null
  assert_eq "$REPO_ROOT/tmux/.tmux.conf" "$(readlink "$fake_home/.tmux.conf")" "deploy --force fixes wrong symlink"
}

# ---------------------------------------------------------------------------
# 2. stop-work.sh safety checks (stubbed tmux on PATH)
# ---------------------------------------------------------------------------
test_stop_work() {
  local stub_bin="$TMP_BASE/bin_stop"
  local proj_dir="$TMP_BASE/myproj"
  local kill_log="$TMP_BASE/tmux_kill.log"
  mkdir -p "$stub_bin" "$proj_dir"

  cat > "$stub_bin/tmux" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  has-session)
    [[ "${FAKE_TMUX_HAS_SESSION:-1}" == "1" ]]
    ;;
  list-panes)
    printf '%s\n' "${FAKE_TMUX_PANES:-}"
    ;;
  kill-session)
    echo "$*" >> "$FAKE_TMUX_KILL_LOG"
    ;;
esac
EOF
  chmod +x "$stub_bin/tmux"

  # Refuses when pane paths do not match $PWD
  assert_fail "stop-work refuses mismatched pane directory" \
    bash -c "cd '$proj_dir' && PATH='$stub_bin':\$PATH FAKE_TMUX_PANES='/other/dir' FAKE_TMUX_KILL_LOG='$kill_log' '$REPO_ROOT/scripts/stop-work.sh'"
  assert_eq "0" "$( [[ -f "$kill_log" ]] && wc -l < "$kill_log" | tr -d ' ' || echo 0 )" \
    "stop-work did not call kill-session on mismatch"

  # Kills session when pane is in $PWD or subdirectory of $PWD
  assert_ok "stop-work kills session matching subdirectory" \
    bash -c "cd '$proj_dir' && PATH='$stub_bin':\$PATH FAKE_TMUX_PANES='$proj_dir/sub' FAKE_TMUX_KILL_LOG='$kill_log' '$REPO_ROOT/scripts/stop-work.sh' >/dev/null"
  assert_eq "kill-session -t myproj" "$(cat "$kill_log")" "stop-work killed basename(\$PWD) session"

  # Exits 0 cleanly if no session exists
  assert_ok "stop-work exits 0 when session absent" \
    bash -c "cd '$proj_dir' && PATH='$stub_bin':\$PATH FAKE_TMUX_HAS_SESSION=0 FAKE_TMUX_KILL_LOG='$kill_log' '$REPO_ROOT/scripts/stop-work.sh' >/dev/null"
}

# ---------------------------------------------------------------------------
# 3. git-checkout-by-keyword.sh & git-checkout-or-create.sh tests
# ---------------------------------------------------------------------------
test_git_branch_helpers() {
  local repo="$TMP_BASE/git_repo"
  mkdir -p "$repo"
  git -C "$repo" init -b main >/dev/null 2>&1
  git -C "$repo" config user.email "test@example.com"
  git -C "$repo" config user.name "Test"
  echo "init" > "$repo/file.txt"
  git -C "$repo" add file.txt
  git -C "$repo" commit -m "init" >/dev/null 2>&1
  git -C "$repo" branch feat-alpha-1
  git -C "$repo" branch feat-alpha-2

  # git-checkout-by-keyword fails with no arg and no match
  assert_fail "git-checkout-by-keyword rejects empty arg" \
    bash -c "cd '$repo' && '$REPO_ROOT/scripts/git-checkout-by-keyword.sh'"
  assert_fail "git-checkout-by-keyword fails on missing pattern" \
    bash -c "cd '$repo' && '$REPO_ROOT/scripts/git-checkout-by-keyword.sh' nonexistent"

  # Checks out latest matching branch
  assert_ok "git-checkout-by-keyword selects latest match" \
    bash -c "cd '$repo' && '$REPO_ROOT/scripts/git-checkout-by-keyword.sh' feat-alpha >/dev/null 2>&1"
  assert_eq "feat-alpha-2" "$(git -C "$repo" rev-parse --abbrev-ref HEAD)" \
    "git-checkout-by-keyword checked out feat-alpha-2"

  # git-checkout-or-create creates fallback branch <keyword>_dantong.jin_<YYYYMMDD>_ from main
  local today
  today="$(date +%Y%m%d)"
  assert_ok "git-checkout-or-create creates fallback branch non-interactively" \
    bash -c "cd '$repo' && HOME='$TMP_BASE/empty_home' '$REPO_ROOT/scripts/git-checkout-or-create.sh' 'my task' </dev/null >/dev/null 2>&1"
  assert_eq "my-task_dantong.jin_${today}_" "$(git -C "$repo" rev-parse --abbrev-ref HEAD)" \
    "git-checkout-or-create branch naming fallback"

  # Base-branch fallback order: master when main does not exist
  local repo2="$TMP_BASE/git_repo_master"
  mkdir -p "$repo2"
  git -C "$repo2" init -b master >/dev/null 2>&1
  git -C "$repo2" config user.email "test@example.com"
  git -C "$repo2" config user.name "Test"
  echo "init" > "$repo2/a.txt"
  git -C "$repo2" add a.txt
  git -C "$repo2" commit -m "init" >/dev/null 2>&1
  assert_ok "git-checkout-or-create falls back to master" \
    bash -c "cd '$repo2' && HOME='$TMP_BASE/empty_home' '$REPO_ROOT/scripts/git-checkout-or-create.sh' ticket42 </dev/null >/dev/null 2>&1"
  assert_eq "ticket42_dantong.jin_${today}_" "$(git -C "$repo2" rev-parse --abbrev-ref HEAD)" \
    "git-checkout-or-create created branch from master"
}

# ---------------------------------------------------------------------------
# 4. git-generate-commit-message.sh tests (stubbed codex)
# ---------------------------------------------------------------------------
test_git_generate_commit_message() {
  local stub_bin="$TMP_BASE/bin_gcm"
  local repo="$TMP_BASE/gcm_repo"
  mkdir -p "$stub_bin" "$repo"

  cat > "$stub_bin/codex" <<'EOF'
#!/usr/bin/env bash
out_file=""
while [[ $# -gt 0 ]]; do
  if [[ "$1" == "--output-last-message" ]]; then
    out_file="$2"
    shift 2
  else
    shift
  fi
done
cat >/dev/null
printf '```\n  feat: add test file  \n```\n' > "$out_file"
EOF
  chmod +x "$stub_bin/codex"

  git -C "$repo" init -b main >/dev/null 2>&1
  git -C "$repo" config user.email "test@example.com"
  git -C "$repo" config user.name "Test"

  # Fails when nothing is staged
  assert_fail "gcm fails with no staged changes" \
    bash -c "cd '$repo' && PATH='$stub_bin':\$PATH '$REPO_ROOT/scripts/git-generate-commit-message.sh' --print-only"

  # Rejects invalid AI_COMMIT_DIFF_LIMIT
  assert_fail "gcm rejects leading-zero AI_COMMIT_DIFF_LIMIT" \
    bash -c "cd '$repo' && PATH='$stub_bin':\$PATH AI_COMMIT_DIFF_LIMIT=01 '$REPO_ROOT/scripts/git-generate-commit-message.sh' --print-only"

  # Prints stripped commit subject when staged
  echo "hello" > "$repo/hello.txt"
  git -C "$repo" add hello.txt
  local subject
  subject="$(cd "$repo" && PATH="$stub_bin:$PATH" "$REPO_ROOT/scripts/git-generate-commit-message.sh" --print-only)"
  assert_eq "feat: add test file" "$subject" "gcm strips code fences and whitespace in --print-only mode"
}

# ---------------------------------------------------------------------------
# 5. zsh module behavioral tests (PATH guards, git.zsh lock, rg-edit)
# ---------------------------------------------------------------------------
test_zsh_modules() {
  local fake_home="$TMP_BASE/home_zsh"
  mkdir -p "$fake_home"

  # pnpm.zsh PATH guard prevents duplicates even when PNPM_HOME/bin is in the middle of PATH
  local count
  count="$(zsh -c "
    export HOME='$fake_home'
    export PATH='/usr/bin:$fake_home/Library/pnpm/bin:/bin'
    source '$REPO_ROOT/zsh/pnpm.zsh'
    source '$REPO_ROOT/zsh/pnpm.zsh'
    printf '%s' \"\$PATH\" | tr ':' '\n' | grep -cx '$fake_home/Library/pnpm/bin'
  ")"
  assert_eq "1" "$count" "pnpm.zsh PATH guard does not duplicate mid-PATH entry"

  # mise.zsh PATH guard prevents duplicates
  count="$(zsh -c "
    export HOME='$fake_home'
    export PATH='/usr/bin:$fake_home/.local/bin:/bin'
    source '$REPO_ROOT/zsh/mise.zsh'
    source '$REPO_ROOT/zsh/mise.zsh'
    printf '%s' \"\$PATH\" | tr ':' '\n' | grep -cx '$fake_home/.local/bin'
  ")"
  assert_eq "1" "$count" "mise.zsh PATH guard does not duplicate mid-PATH entry"

  # git.zsh respects ~/.gitconfig.lock
  touch "$fake_home/.gitconfig.lock"
  zsh -c "export HOME='$fake_home'; source '$REPO_ROOT/zsh/git.zsh'"
  assert_eq "0" "$( [[ -f "$fake_home/.gitconfig" ]] && echo 1 || echo 0 )" \
    "git.zsh does not write .gitconfig when .gitconfig.lock exists"

  rm "$fake_home/.gitconfig.lock"
  zsh -c "export HOME='$fake_home'; source '$REPO_ROOT/zsh/git.zsh'"
  local ck_val
  ck_val="$(HOME="$fake_home" git config --global alias.ck)"
  # shellcheck disable=SC2016
  assert_eq '!$HOME/WorkSpace/dotfiles/scripts/git-checkout-by-keyword.sh' "$ck_val" \
    "git.zsh configures alias.ck when unlocked"

  # rg-edit opens $EDITOR on single file match and prints rg output on multi-file match
  local rg_dir="$TMP_BASE/rg_test"
  local ed_log="$TMP_BASE/editor.log"
  mkdir -p "$rg_dir"
  echo "unique_needle_xyz" > "$rg_dir/one.txt"
  echo "shared_needle_abc" > "$rg_dir/two.txt"
  echo "shared_needle_abc" > "$rg_dir/three.txt"

  cat > "$TMP_BASE/fake_editor.sh" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "$ed_log"
EOF
  chmod +x "$TMP_BASE/fake_editor.sh"

  zsh -c "
    export HOME='$fake_home'
    source '$REPO_ROOT/zsh/general.zsh'
    export EDITOR='$TMP_BASE/fake_editor.sh'
    cd '$rg_dir'
    rg-edit unique_needle_xyz
  "
  assert_eq $'--\none.txt' "$(cat "$ed_log")" "rg-edit opens single matching file in EDITOR with --"

  rm -f "$ed_log"
  local multi_out
  multi_out="$(zsh -c "
    export HOME='$fake_home'
    source '$REPO_ROOT/zsh/general.zsh'
    export EDITOR='$TMP_BASE/fake_editor.sh'
    cd '$rg_dir'
    rg-edit shared_needle_abc
  ")"
  assert_eq "0" "$( [[ -f "$ed_log" ]] && echo 1 || echo 0 )" "rg-edit does not open EDITOR on multi-file match"
  if [[ "$multi_out" == *"two.txt"* && "$multi_out" == *"three.txt"* ]]; then
    PASS=$((PASS + 1))
  else
    echo "FAIL: rg-edit should pass through rg output on multi-file match" >&2
    FAIL=$((FAIL + 1))
  fi
}

test_deploy
test_stop_work
test_git_branch_helpers
test_git_generate_commit_message
test_zsh_modules

echo "SCRIPT TESTS: passed=$PASS failed=$FAIL"
[[ "$FAIL" -eq 0 ]]
