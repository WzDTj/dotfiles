# dotfiles

## Antigravity CLI 技能

在仓库根目录运行统一部署脚本。它会将 `agents/skills` 链接到 `~/.gemini/antigravity-cli/skills`，供所有 `agy` 工作区使用。加上 `--dry-run` 可以预览部署操作。

```sh
./scripts/deploy.sh
```

已有会话可以运行 `/skills reload` 刷新，再运行 `/skills` 查看列表。仓库里新增和修改的技能会通过同一个链接生效。[Antigravity CLI 技能文档](https://antigravity.google/docs/skills#cli-skill-locations)
