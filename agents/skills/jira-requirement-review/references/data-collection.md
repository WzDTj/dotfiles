# 数据采集与降级指南

## 1. CLI 探测与认证检查

不要假设目标环境中的 `acli` 版本或登录状态。首次读取前先检查可用性与认证状态：

```bash
acli jira auth status
acli confluence auth status
```

若命令参数有差异，先通过 `acli jira workitem --help` 或 `acli confluence page --help` 确认本地帮助输出。若 `acli` 不可用或未登录，直接说明失败原因并停止，不编造单子内容。

## 2. 读取 Jira 主单与关联内容

`acli jira workitem view` 默认只返回基础字段，评审时应优先拉取全量字段，以免遗漏自定义字段、关联单、附件和子任务：

```bash
# 获取主单全量字段（JSON）
acli jira workitem view <KEY> --fields "*all" --json

# 补充查看评论、关联工作项、附件列表（按需）
acli jira workitem comment list --key <KEY> --json
acli jira workitem link list --key <KEY> --json
acli jira workitem attachment list --key <KEY> --json
```

> 若具体子命令的 flag 与上述示例不同（如位置参数 vs `--key`），以本地 `--help` 输出为准。若直接 `view` 失败，可用 `acli jira workitem search --jql "key = <KEY>" --json --limit 1` 作为 fallback。

### 关联工单追踪原则

- 读取主单中提到的关键父单（Epic/Parent）、子单、阻塞/依赖单及评论中引用的历史相关单。
- 只追踪会实质影响需求范围、技术约束或历史兼容性的关联单，避免无限递归展开无关历史工单。

## 3. 读取 Confluence 仕样书

从 Jira 描述、评论和链接中提取 Confluence URL，解析其中的 Page ID（常见形式如 `/pages/<PAGE_ID>/...` 或 `pageId=<PAGE_ID>`）：

```bash
# 读取 Confluence 页面正文（storage 或 view 格式）
acli confluence page view --id <PAGE_ID> --body-format storage --json

# 若页面像目录页或拆分了多份子仕样书，一并查看直接子页列表
acli confluence page view --id <PAGE_ID> --include-direct-children --json
```

- 重点提取：业务规则、角色权限、界面状态与文案、例外/边界条件、数据定义、迁移/兼容要求和未决事项（TODO/TBD）。
- 如页面包含最新修订记录，优先以最新已确认版本为准；与 Jira 描述冲突时记录为「冲突」。

## 4. 附件与外部文档处理（Figma / Google Docs 等）

| 来源类型 | 获取方式 | 无法访问时的降级处理 |
| --- | --- | --- |
| Jira 附件（截图、PDF、流程图等） | 通过 `acli jira workitem attachment list` 获取元数据；若当前环境有可用的认证下载方式或用户已提供本地文件则读取内容 | 记录附件文件名与用途猜测（来自上下文），标明「未能直接查看附件内容」，提示哪些 UI/流程细节待确认 |
| Figma 设计稿 | 若环境存在可用的 Figma 工具/MCP 且有权限则读取 | 不阻塞评审；标明「未能读取 Figma」，列明受影响的判断（如前端交互复杂度、隐藏状态/异常态、文案或组件复用评估） |
| Google Docs / Sheets / Slides | 若环境存在可用的文档读取工具且有权限则读取 | 不阻塞评审；标明「未能读取外部文档」，建议用户粘贴关键章节摘要或导出 PDF/Markdown 后补充复评 |
| 其他受限外链（Miro、Notion、Slack 等） | 按当前可用工具尝试读取 | 显式登记为资料缺口并说明对评审结论的影响 |

**原则**：永远不要基于链接标题猜测文档里的具体业务规则；受缺口影响的判断必须在对应章节标注「受资料缺口影响 / 待确认」。

## 5. 本地多仓库代码库核查路径

### Comiru 多仓库工作区

1. 先读工作区根目录 `AGENTS.md`、`references/project-map.md` 和 `references/repositories.yaml`。
2. 根据需求关键词检索 `references/`（如 `specifications/`、`constraints/`、`architecture/`、`findings/`、`investigations/`），了解既有约束，但始终以当前代码为最高证据。
3. 进入涉及的仓库前，先读对应仓库的 `AGENTS.md`（或 README / Manifest）。
4. 沿端到端链路定位代码事实：
   - **Web / 后端**：`comiru/`、`comiru-api/` 的路由、Controller、Service/Domain、Policy/权限校验、Model/Migration、Notification、Job/Command。
   - **移动端 / 直播端**：`comiru-app/`、`comiru-recorder/`、`comiru-air/`、`comiru-online/` 的页面、API 调用层、状态管理、原生桥接与版本兼容逻辑；涉及入退室 App 时联动检查 `comiru-auth/`、`comiru-fetch/`。
   - **实验项目**：`comiru-im/` 默认不纳入线上影响范围，除非单子明确涉及。
5. 使用 `git log` / `git blame`（只读）确认近期改动、历史兼容包袱或同类功能的既有实现模式。

### 非 Comiru 工作区

按当前目录结构读取 README、项目配置、路由/接口定义、数据模型与核心业务源码，遵循同样的「以代码事实为最高证据」原则。
