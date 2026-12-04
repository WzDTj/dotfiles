#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

python3 tests/lint.py
bash tests/test_scripts.sh
NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -n -i NONE -l tests/test_rex.lua
