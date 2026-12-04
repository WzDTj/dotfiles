#!/usr/bin/env python3
"""Static and structural invariant linter for this dotfiles repository.

Replaces unstructured prose rules with executable checks across:
- scripts/ (permissions, shebangs, set -euo pipefail, syntax, shellcheck, cross-refs)
- zsh/ (.zshrc source-router purity, module sync, PATH guards, git.zsh lock guard)
- nvim/ (Lua syntax, leader before lazy, single colorscheme owner, no option leaks, no dup keymaps)
- rex/, yazi/, lazygit/, deploy.sh, agents/skills/ (syntax, plist/toml/json/frontmatter, source refs)
"""

from __future__ import annotations

import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
ERRORS: list[str] = []


def err(msg: str) -> None:
    ERRORS.append(msg)


def run_cmd(cmd: list[str], extra_env: dict[str, str] | None = None) -> tuple[int, str]:
    env = os.environ.copy()
    if extra_env:
        env.update(extra_env)
    proc = subprocess.run(cmd, capture_output=True, text=True, cwd=REPO_ROOT, env=env)
    out = (proc.stdout + proc.stderr).strip()
    return proc.returncode, out


def check_scripts() -> None:
    scripts_dir = REPO_ROOT / "scripts"
    scripts = sorted(scripts_dir.glob("*.sh"))
    if not scripts:
        err("scripts/: no *.sh scripts found")
        return

    bash_scripts: list[str] = []
    for path in scripts:
        rel = path.relative_to(REPO_ROOT).as_posix()
        text = path.read_text(encoding="utf-8")
        lines = text.splitlines()
        if not lines:
            err(f"{rel}: empty script")
            continue

        # Executable permission
        if not os.access(path, os.X_OK):
            err(f"{rel}: missing executable (+x) permission")

        # Valid shebang
        shebang = lines[0]
        is_bash = shebang in ("#!/usr/bin/env bash", "#!/bin/bash")
        is_zsh = shebang in ("#!/usr/bin/env zsh", "#!/bin/zsh")
        if not (is_bash or is_zsh):
            err(f"{rel}: invalid shebang '{shebang}' (expected bash or zsh)")

        # Strict mode safeguard
        if not re.search(r"^\s*set\s+-euo\s+pipefail\s*$", text, re.MULTILINE):
            err(f"{rel}: missing 'set -euo pipefail' safeguard")

        # Recurring failure mode check: git branch -[dD] must use '--' separator,
        # and scripts filtering with --merged= should not rely on HEAD-relative `git branch -d`
        for idx, line in enumerate(lines, 1):
            stripped = line.strip()
            if stripped.startswith("#"):
                continue
            if re.search(r"\bgit\s+branch\s+-[dD]\b", stripped) and not re.search(r"\bgit\s+branch\s+-[dD]\s+--\b", stripped):
                err(f"{rel}:{idx}: use '--' separator with 'git branch -[dD]' to prevent option injection")
        if "--merged=" in text and re.search(r"\bgit\s+branch\s+-d\b", text):
            err(f"{rel}: 'git branch -d' checks merge against HEAD, not base ref; use 'git branch -D --' after --merged=<base>")

        # Syntax check
        if is_bash:
            bash_scripts.append(rel)
            rc, out = run_cmd(["bash", "-n", str(path)])
            if rc != 0:
                err(f"{rel}: bash -n failed: {out}")
        elif is_zsh:
            rc, out = run_cmd(["zsh", "-n", str(path)])
            if rc != 0:
                err(f"{rel}: zsh -n failed: {out}")

    if bash_scripts and shutil.which("shellcheck"):
        test_bash_scripts = sorted(p.relative_to(REPO_ROOT).as_posix() for p in (REPO_ROOT / "tests").glob("*.sh"))
        rc, out = run_cmd(["shellcheck", *bash_scripts, *test_bash_scripts])
        if rc != 0:
            err(f"shellcheck failed:\n{out}")


def check_zsh() -> None:
    zsh_dir = REPO_ROOT / "zsh"
    zshrc = zsh_dir / ".zshrc"
    if not zshrc.exists():
        err("zsh/.zshrc: missing")
        return

    # Syntax check .zshrc and all *.zsh
    zsh_files = [zshrc, *sorted(zsh_dir.glob("*.zsh"))]
    for path in zsh_files:
        rel = path.relative_to(REPO_ROOT).as_posix()
        rc, out = run_cmd(["zsh", "-n", str(path)])
        if rc != 0:
            err(f"{rel}: zsh -n failed: {out}")

    # .zshrc must be a pure source-order router
    source_re = re.compile(r"^source\s+~/\.config/zsh/([A-Za-z0-9._-]+\.zsh)\s*$")
    sourced_modules: list[str] = []
    for idx, raw_line in enumerate(zshrc.read_text(encoding="utf-8").splitlines(), 1):
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        m = source_re.match(line)
        if not m:
            err(
                f"zsh/.zshrc:{idx}: non-router logic disallowed in .zshrc "
                f"(move into zsh/<module>.zsh): {raw_line!r}"
            )
            continue
        mod = m.group(1)
        if mod in sourced_modules:
            err(f"zsh/.zshrc:{idx}: duplicate source of '{mod}'")
        sourced_modules.append(mod)

    actual_modules = sorted(p.name for p in zsh_dir.glob("*.zsh"))
    missing = sorted(set(sourced_modules) - set(actual_modules))
    unsourced = sorted(set(actual_modules) - set(sourced_modules))
    for mod in missing:
        err(f"zsh/.zshrc: sources missing module 'zsh/{mod}'")
    for mod in unsourced:
        err(f"zsh/{mod}: module exists but is not sourced by zsh/.zshrc")

    # PATH guard invariant in runtime manager modules
    for mod_name in ("mise.zsh", "pnpm.zsh"):
        path = zsh_dir / mod_name
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        if 'case ":$PATH:" in' not in text:
            err(f"zsh/{mod_name}: missing PATH deduplication guard (case \":$PATH:\" in)")
        elif not re.search(r'\*":[^"]+:"\*\)', text):
            err(f"zsh/{mod_name}: PATH guard pattern must wrap with *\":...:\"*")

    # git.zsh lock guard + alias script references
    git_zsh = zsh_dir / "git.zsh"
    if git_zsh.exists():
        text = git_zsh.read_text(encoding="utf-8")
        if ".gitconfig.lock" not in text:
            err("zsh/git.zsh: missing ~/.gitconfig.lock guard")
        for alias_name in ("alias.ck", "alias.pm", "alias.gcm"):
            if alias_name not in text:
                err(f"zsh/git.zsh: missing required git alias '{alias_name}'")
        for script_name in re.findall(r"dotfiles/scripts/([A-Za-z0-9._-]+\.sh)", text):
            if not (REPO_ROOT / "scripts" / script_name).is_file():
                err(f"zsh/git.zsh: references missing script 'scripts/{script_name}'")

    # general.zsh script references
    general_zsh = zsh_dir / "general.zsh"
    if general_zsh.exists():
        text = general_zsh.read_text(encoding="utf-8")
        for script_name in re.findall(r"dotfiles/scripts/([A-Za-z0-9._-]+\.sh)", text):
            if not (REPO_ROOT / "scripts" / script_name).is_file():
                err(f"zsh/general.zsh: references missing script 'scripts/{script_name}'")


def check_lua_syntax(lua_files: list[Path]) -> None:
    if not shutil.which("nvim"):
        err("nvim not found on PATH; cannot verify Lua syntax")
        return
    lua_script = (
        "local ok = true\n"
        "for i = 1, #arg do\n"
        "  local f, e = loadfile(arg[i])\n"
        "  if not f then\n"
        "    io.stderr:write(arg[i] .. ': ' .. tostring(e) .. '\\n')\n"
        "    ok = false\n"
        "  end\n"
        "end\n"
        "if not ok then os.exit(1) end\n"
    )
    tmp_checker = REPO_ROOT / "tests" / ".tmp_lua_syntax.lua"
    try:
        tmp_checker.write_text(lua_script, encoding="utf-8")
        rc, out = run_cmd(
            [
                "nvim",
                "--headless",
                "-u",
                "NONE",
                "-n",
                "-i",
                "NONE",
                "-l",
                str(tmp_checker),
                *[str(p) for p in lua_files],
            ],
            extra_env={"NVIM_LOG_FILE": "/dev/null"},
        )
        if rc != 0:
            err(f"Lua syntax check failed:\n{out}")
    finally:
        if tmp_checker.exists():
            tmp_checker.unlink()


def check_nvim() -> None:
    nvim_dir = REPO_ROOT / "nvim"
    lua_files = sorted(nvim_dir.rglob("*.lua"))
    if not lua_files:
        err("nvim/: no Lua files found")
        return

    # Leader key before lazy.nvim
    init_lua = (nvim_dir / "init.lua").read_text(encoding="utf-8")
    leader_m = re.search(r'vim\.g\.mapleader\s*=\s*"`"', init_lua)
    localleader_m = re.search(r'vim\.g\.maplocalleader\s*=\s*"`"', init_lua)
    lazy_m = re.search(r'require\(["\']lazy["\']\)', init_lua)
    if not leader_m or not localleader_m:
        err('nvim/init.lua: must set vim.g.mapleader = "`" and vim.g.maplocalleader = "`"')
    elif lazy_m and (leader_m.start() > lazy_m.start() or localleader_m.start() > lazy_m.start()):
        err("nvim/init.lua: mapleader/maplocalleader must be set before require('lazy')")

    # Single colorscheme owner (ui.lua only)
    for path in lua_files:
        rel = path.relative_to(REPO_ROOT).as_posix()
        text = path.read_text(encoding="utf-8")
        if rel != "nvim/lua/plugins/ui.lua" and re.search(r"vim\.cmd(?:\.colorscheme|\(\s*['\"]colorscheme)", text):
            err(f"{rel}: colorscheme bootstrap must live exclusively in nvim/lua/plugins/ui.lua")

    # Core options stay in lua/config/, not inside plugin specs
    for path in sorted((nvim_dir / "lua" / "plugins").glob("*.lua")):
        rel = path.relative_to(REPO_ROOT).as_posix()
        text = path.read_text(encoding="utf-8")
        if re.search(r"\bvim\.(?:opt|o)\.", text):
            err(f"{rel}: global vim.opt/vim.o mutation belongs in nvim/lua/config/options.lua")

    # No duplicate keymaps across config/keymaps.lua and plugins/*.lua
    keymap_re = re.compile(
        r"""(?:vim\.keymap\.set|\bmap)\(\s*['"]([nvisxotc]+)['"]\s*,\s*['"]([^'"]+)['"]"""
    )
    seen_keymaps: dict[tuple[str, str], str] = {}
    keymap_sources = [nvim_dir / "lua" / "config" / "keymaps.lua", *sorted((nvim_dir / "lua" / "plugins").glob("*.lua"))]
    for path in keymap_sources:
        rel = path.relative_to(REPO_ROOT).as_posix()
        for idx, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            for mode, lhs in keymap_re.findall(line):
                key = (mode, lhs)
                loc = f"{rel}:{idx}"
                if key in seen_keymaps:
                    err(f"Duplicate Neovim keymap ({mode}, {lhs}): {seen_keymaps[key]} and {loc}")
                else:
                    seen_keymaps[key] = loc

    # Treesitter build hook
    lint_lua = (nvim_dir / "lua" / "plugins" / "lint.lua").read_text(encoding="utf-8")
    if 'build = ":TSUpdate"' not in lint_lua:
        err('nvim/lua/plugins/lint.lua: nvim-treesitter must keep build = ":TSUpdate"')

    # lazy-lock.json valid JSON
    lazy_lock = nvim_dir / "lazy-lock.json"
    if lazy_lock.exists():
        try:
            json.loads(lazy_lock.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            err(f"nvim/lazy-lock.json: invalid JSON: {exc}")


def check_rex_and_configs() -> None:
    # Rex LaunchAgent plist
    plist_path = REPO_ROOT / "rex" / "com.jindantong.rex-auto-im.plist"
    if plist_path.exists():
        try:
            with plist_path.open("rb") as fh:
                plist_data = plistlib.load(fh)
            if not plist_data.get("Label"):
                err("rex/com.jindantong.rex-auto-im.plist: missing Label")
        except Exception as exc:
            err(f"rex/com.jindantong.rex-auto-im.plist: invalid plist: {exc}")
        if shutil.which("plutil"):
            rc, out = run_cmd(["plutil", "-lint", str(plist_path)])
            if rc != 0:
                err(f"plutil -lint failed on {plist_path.name}: {out}")

    # Rex init.lua script references & LaunchAgent separation invariant
    rex_init = (REPO_ROOT / "rex" / "init.lua").read_text(encoding="utf-8")
    if re.search(r"\brex\.on\s*\(", rex_init):
        err("rex/init.lua: rex.on() is ignored by current Rex.app; keep event handlers in rex/auto-im.lua")
    for script_name in re.findall(r"\.local/bin/([A-Za-z0-9._-]+\.sh)", rex_init):
        if not (REPO_ROOT / "scripts" / script_name).is_file():
            err(f"rex/init.lua: references missing script 'scripts/{script_name}'")

    # No stray headless Neovim log artifact in repo root
    if (REPO_ROOT / ".nvimlog").exists():
        err(".nvimlog: stray Neovim log artifact found in repo root (run nvim with NVIM_LOG_FILE=/dev/null)")

    # No stale references to deleted docs or removed tool subtrees
    stale_patterns = (
        ("opencode/", "removed opencode/ subtree"),
        ("coc-settings.json", "removed coc-settings.json"),
        ("rex/README.md", "pruned rex/README.md"),
        ("scripts/AGENTS.md", "pruned scripts/AGENTS.md"),
        ("nvim/AGENTS.md", "pruned nvim/AGENTS.md"),
        ("zsh/AGENTS.md", "pruned zsh/AGENTS.md"),
    )
    checked_files = [
        REPO_ROOT / "AGENTS.md",
        REPO_ROOT / "README.md",
        *sorted((REPO_ROOT / "rex").glob("*.lua")),
        *sorted((REPO_ROOT / "scripts").glob("*.sh")),
        *sorted((REPO_ROOT / "zsh").glob("*.zsh")),
    ]
    for path in checked_files:
        if not path.is_file():
            continue
        rel = path.relative_to(REPO_ROOT).as_posix()
        content = path.read_text(encoding="utf-8")
        for needle, desc in stale_patterns:
            if needle in content:
                err(f"{rel}: stale reference to {desc} ({needle!r})")

    # Yazi TOML configs
    for rel in ("yazi/yazi.toml", "yazi-sidebar/yazi.toml"):
        path = REPO_ROOT / rel
        if not path.exists():
            continue
        raw = path.read_text(encoding="utf-8")
        try:
            tomllib.loads(raw)
        except Exception as exc:
            err(f"{rel}: invalid TOML: {exc}")
        for script_name in re.findall(r"\.local/bin/([A-Za-z0-9._-]+\.sh)", raw):
            if not (REPO_ROOT / "scripts" / script_name).is_file():
                err(f"{rel}: references missing script 'scripts/{script_name}'")

    # Lazygit config references configured git alias
    lazygit_cfg = REPO_ROOT / "lazygit" / "config.yml"
    if lazygit_cfg.exists():
        lg_text = lazygit_cfg.read_text(encoding="utf-8")
        git_zsh_text = (REPO_ROOT / "zsh" / "git.zsh").read_text(encoding="utf-8")
        for alias_cmd in re.findall(r'command:\s*"git\s+([A-Za-z0-9_-]+)"', lg_text):
            if f"alias.{alias_cmd}" not in git_zsh_text:
                err(f"lazygit/config.yml: command 'git {alias_cmd}' has no matching alias.{alias_cmd} in zsh/git.zsh")

    # deploy.sh source references exist in repo
    deploy_sh = (REPO_ROOT / "scripts" / "deploy.sh").read_text(encoding="utf-8")
    for ref in re.findall(r'"\$REPO_ROOT/([^"]+)"', deploy_sh):
        if "*" in ref:
            parent = REPO_ROOT / Path(ref).parent
            if not parent.is_dir():
                err(f"scripts/deploy.sh: glob source directory missing: {ref}")
        else:
            if not (REPO_ROOT / ref).exists():
                err(f"scripts/deploy.sh: source path missing: {ref}")

    # start-work.sh script references exist in scripts/
    start_work = (REPO_ROOT / "scripts" / "start-work.sh").read_text(encoding="utf-8")
    for ref in re.findall(r'\$script_dir/([A-Za-z0-9._-]+\.sh)', start_work):
        if not (REPO_ROOT / "scripts" / ref).is_file():
            err(f"scripts/start-work.sh: references missing script 'scripts/{ref}'")


def check_skills_payload() -> None:
    lock_file = REPO_ROOT / "agents" / ".skill-lock.json"
    if lock_file.exists():
        try:
            data = json.loads(lock_file.read_text(encoding="utf-8"))
            if not isinstance(data.get("skills"), dict):
                err("agents/.skill-lock.json: expected object 'skills'")
        except json.JSONDecodeError as exc:
            err(f"agents/.skill-lock.json: invalid JSON: {exc}")

    skills_dir = REPO_ROOT / "agents" / "skills"
    if not skills_dir.is_dir():
        return
    for entry in sorted(skills_dir.iterdir()):
        if not entry.is_dir():
            continue
        skill_md = entry / "SKILL.md"
        if not skill_md.is_file():
            err(f"agents/skills/{entry.name}: missing SKILL.md")
            continue
        text = skill_md.read_text(encoding="utf-8")
        m = re.match(r"^---\n(.*?)\n---", text, re.DOTALL)
        if not m:
            err(f"agents/skills/{entry.name}/SKILL.md: missing YAML frontmatter")
            continue
        fm = m.group(1)
        if not re.search(r"^name:\s*\S+", fm, re.MULTILINE):
            err(f"agents/skills/{entry.name}/SKILL.md: frontmatter missing 'name'")
        if not re.search(r"^description:\s*\S+", fm, re.MULTILINE):
            err(f"agents/skills/{entry.name}/SKILL.md: frontmatter missing 'description'")


def main() -> int:
    check_scripts()
    check_zsh()
    check_nvim()
    lua_files = sorted((REPO_ROOT / "nvim").rglob("*.lua")) + sorted((REPO_ROOT / "rex").glob("*.lua"))
    check_lua_syntax(lua_files)
    check_rex_and_configs()
    check_skills_payload()

    if ERRORS:
        print(f"LINT FAILED ({len(ERRORS)} issue(s)):", file=sys.stderr)
        for item in ERRORS:
            print(f"  - {item}", file=sys.stderr)
        return 1

    print("LINT OK: all static and structural invariants passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
