# 快速开始

## 安装与首次启动

1. 校验 Release 提供的 DMG SHA-256，将 **Computer MCP** 拖入“应用程序”。
2. 从 Finder 打开签名 App。普通 App 用户不需要 TOML。
3. 在欢迎页选择连接方式，或打开 **概览** 查看网关和连接状态。可在侧栏搜索设置，
   用工具栏箭头返回之前的页面。**概览 → 网关详情** 中可查看套接字、版本和命令行工具，
   也可点 **显示欢迎页**。

App 记录引导版本，根据依赖、配置、进程、钥匙串和审计记录判断当前状态。

## 试用远程客户端

1. 在欢迎页选 **通过 Cloudflare 连接**，或在侧栏打开 **Cloudflare**。
   点 **快速开始** 旁的 **启动**。无需 Cloudflare 账号或域名。
2. 使用 Claude 时，用手机扫描 **添加到 Claude** 旁的二维码，也可直接在 Mac 上点该按钮。
   在 Claude 中核对连接器名称和地址。其他客户端请看[接入步骤](Cloudflare.md#连接客户端)。
3. 登录时，在 Mac 上打开 **客户端权限 → 登录请求**，核对配对码和主机名，
   选择配置方案并批准匹配的请求。
4. 让客户端在这台 Mac 上调用 `system.time`。确认返回结果并查看 Cloudflare 页面是否显示
   **已连接**。用完点 **停止**。每次启动都会生成新地址和凭据。

需要固定地址时，可[登录 Cloudflare 并审查 DNS 变更](Cloudflare.md#使用自己的域名)。
连接 ChatGPT 请选 **ChatGPT**，按 [Secure MCP Tunnel 指南](ChatGPT.md) 操作。

## 本地 MCP 客户端

1. 打开 **本地客户端**，如果网关尚未运行，点 **启动**。
2. 点 Codex、Claude Code 或 Claude Desktop
   旁的 **连接…**，核对设置文件与命令后确认。确认 Claude Desktop 的更改前先退出
   Claude Desktop。**更新…** 替换同名的不同条目，**移除…** 删除它，两者都先经过同样的核对。
3. 新建 Codex 或 Claude Code 会话，或重新打开 Claude Desktop。
4. 此处的 **已连接** 表示客户端已注册。让客户端调用 `project.list`，
   在 **审计日志** 中查看来自 `local-mcp` 的成功请求。

其他客户端可在 **其他 MCP 客户端** 中复制 stdio 命令。内嵌 CLI 也提供同样的注册：
`computer-mcp install <client> --app --dry-run` 与 `computer-mcp uninstall <client>`，
见[CLI 参考](../CLI.md#local-client-registration)。

可以在 **本地客户端** 点 **安装命令行工具**，也可以从终端安装并检查状态。

```sh
"/Applications/Computer MCP.app/Contents/Resources/computer-mcp" install cli
computer-mcp doctor --journey local
```

## 状态

以下是 Doctor 的检查结果。如遇连接问题，请看[常见故障](Troubleshooting.md)。

- `not_configured`：还没有该路径的配置。
- `blocked`：依赖、凭据或必要组件缺失。
- `needs_attention`：已有配置，但运行步骤尚未完成。
- `ready`：本地组件、依赖、配置和 Transport 均健康。
- `verified`：当前启动边界之后出现匹配身份的真实成功请求。

## 权限

只有相应 Computer Use 能力真正启用时，Accessibility 或 Screen Recording 才是阻塞
项。拒绝后仍可返回 App 重试、手动打开正确的系统设置页或进入高级诊断。

## 项目配置升级

App 先在一个数据库事务中升级项目表、列、索引和现行授权，再打开 App 管理的
TOML 清单。清单中的旧配置字段、工具 ID 和模式值通过原子文件事务升级，验证成功
后新增一条配置修订。项目 ID、路径和插件参数保持原值；历史修订、审计和已完成
操作的记录不改写，派生登记的持久化内容和摘要保持稳定。

数据库与清单升级各自原子。清单验证或提交失败会报告错误并保留原文件；数据库
即使已经升级，下次启动仍会重试清单升级。已升级的清单再次打开不会新增修订。
独立模式的 `--config` 文件由用户维护：旧名称会使校验失败，错误信息提示新名称，
程序不会改写文件。
