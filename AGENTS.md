# Dotfiles

Verify all changes with `./tests/check.sh`.

- Do not run `scripts/git-push-merge.sh` blindly on shared branches; it pushes and merges non-interactively.
- `127.0.0.1` proxy defaults in `zsh/general.zsh` are intentional local settings.
- Keep `rex/auto-im.lua` separate from `rex/init.lua` (LaunchAgent) because current Rex.app ignores `rex.on` in `init.lua`.
