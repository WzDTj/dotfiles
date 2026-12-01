# Rex 配置与迁移备忘

## 当前组成

- `init.lua` → `~/.config/rex/init.lua`：前缀快捷键与分屏/浮窗管理
  - `Ctrl+b` → `g`：最右侧 50% 开关 Lazygit
  - `Ctrl+b` → `e`：最左侧 20% 单列开关 `$FILE_MANAGER`（默认 Yazi）
  - `Ctrl+b` → `f`：居中 80%×80% 浮窗开关 FZF 文件搜索（选中复制路径）
  - `Ctrl+b` → `Ctrl+b`：透传一次 `Ctrl+b`
- `auto-im.lua` → `~/.config/rex/auto-im.lua`：事件监听脚本，在 Rex 内聚焦或进入 `lazygit` / `yazi` / `fzf` 时自动调用 `macism com.apple.keylayout.ABC` 切换英文输入法（仅在 `Rex` 为当前前台 App 时触发，不抢占其他应用输入法；仅在焦点/进程切换瞬间触发，不干扰你在 Lazygit 里手动切中文写 commit）。
- `com.jindantong.rex-auto-im.plist` → `~/Library/LaunchAgents/com.jindantong.rex-auto-im.plist`：后台常驻运行 `rex do ~/.config/rex/auto-im.lua --all`。

---

## 待替换的临时方案备忘（Rex 升级后可清理）

### 1. 自动切英文输入法（LaunchAgent → 迁回 `init.lua`）

- **临时原因**：当前 Rex 版本在 `init.lua` 中尚不执行 `rex.on` 监听器（`rex config check` 提示：`Handlers in init.lua run from a later version of Rex`），只能通过独立进程 `rex do ... --all` 运行。
- **如何判断 Rex 已支持**：在 `init.lua` 中测试 `rex.on(...)` 后运行 `rex config check`，不再出现上述 warning 即表示已原生支持。
- **替换步骤**：
  1. 卸载并移除 LaunchAgent：
     ```bash
     launchctl bootout "gui/$(id -u)/com.jindantong.rex-auto-im" 2>/dev/null || true
     rm -f ~/Library/LaunchAgents/com.jindantong.rex-auto-im.plist
     ```
  2. 将 `auto-im.lua` 的事件监听逻辑直接合并进 `init.lua`（或 `require("auto-im")`），然后运行 `rex config reload`。
  3. 从仓库删除 `rex/com.jindantong.rex-auto-im.plist`，并移除 `scripts/deploy.sh` 中对应的 plist 部署项。

### 2. 分屏比例补偿 `enforce_split_ratio`（`init.lua`）

- **临时原因**：`Rex.app 0.1.0-snapshot.2201` 在首次挂载 `session.new_split` 创建的分屏时，会把 `ratio` 重置为 `0.5`，因此 `init.lua` 中的 `enforce_split_ratio` 会在分屏后短暂轮询并调用 `session.resize_pane` 纠偏。
- **替换步骤**：后续新版 `Rex.app` 修复该问题后，直接删除 `init.lua` 中的 `enforce_split_ratio` 及其调用即可。

---

## LaunchAgent 常用管理命令

```bash
# 首次加载并启动（新机器或 bootout 之后执行）
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/com.jindantong.rex-auto-im.plist

# 查看运行状态
launchctl print "gui/$(id -u)/com.jindantong.rex-auto-im"

# 重启服务（修改 auto-im.lua 后执行）
launchctl kickstart -k "gui/$(id -u)/com.jindantong.rex-auto-im"

# 查看日志
cat /tmp/rex-auto-im.log

# 停止并卸载
launchctl bootout "gui/$(id -u)/com.jindantong.rex-auto-im"
```
