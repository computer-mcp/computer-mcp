# 常见故障

## 先运行 Doctor

```sh
computer-mcp doctor --journey local
computer-mcp doctor --journey chatgpt
computer-mcp doctor --journey cloudflare
computer-mcp doctor --journey chatgpt --json
```

Ready/Verified 返回 0，其他状态返回 1。App 不可达时 JSON 仍符合 `schema_version: 1`。
Cloudflare 的 Doctor 检查命名隧道。临时隧道请在 **Cloudflare** 页面选择对应地址查看状态。

## App 不可达

- 从 Finder 打开 `/Applications/Computer MCP.app`。
- 确认没有把 embedded CLI 或 App 可执行文件单独复制到别处运行。
- 回到 **概览** 点 **重试**。CLI 不会静默启动第二套数据库或网关。

## 无法添加项目

**项目 > 添加** 在所有受支持系统上都会打开 macOS 原生文件夹面板。选择文件夹
本身并点 **添加**，原项目页面会原位刷新；如果面板已经进入目标文件夹，先返回
上一级再选中它。面板未出现属于 App 界面呈现问题，不是网络安全、反爬、Shell 或
Keychain 拒绝。

## 依赖缺失

```sh
command -v codex
command -v tunnel-client
command -v cloudflared
cloudflared --version
```

Codex 和 OpenAI 的 `tunnel-client` 需自行安装。以上命令只检查终端环境。
临时隧道和自有域名引导可按需安装 `cloudflared`。在 **Cloudflare → 高级** 中查看
App 实际使用的版本和路径。

Codex 运行时排障见 [Codex 插件](https://github.com/computer-mcp/plugin-codex)。

## 权限拒绝或撤销

1. 在 **隐私与安全性** 中检查相应客户端的 **屏幕** 或 **桌面控制** 权限。
2. 在 **这台 Mac** 下，点 **辅助功能** 或 **屏幕录制** 旁的 **打开系统设置**。
3. 将权限授予签名的 `Computer MCP.app`，返回 App 等待自动检查。系统提示时重启 App。

权限撤销会立即影响需要该权限的能力，但不阻塞普通文件、系统和非 Computer Use 路径。

## Ready 但没有 Verified

- Ready 只表示 Transport 和本地组件健康。
- 必须由目标消费者在当前 Gateway/Tunnel 启动之后发起真实成功请求。
- 核对 Caller、Profile 和 Tunnel identity；被拒绝或失败的审计记录不会验证路径。
- 新建 ChatGPT 会话或重连公网消费者，再调用一个只读工具并刷新。

## Cloudflare 连接问题

- **没有出现地址**。展开 **高级 → cloudflared 工具**。自选程序移动后请重新选择或点
  **重置路径**。命名隧道请点 **编辑** 检查保存的路径，再点 **运行诊断**，
  核对公网主机名路由和本机源站端口。
- **MCP 返回 401**。核对完整地址及 `/mcp` 路径。临时隧道重启后，请更新地址并
  重新登录或复制新的请求头值。命名隧道的 [Authorization 请求头](Cloudflare.md#使用请求头认证)
  使用 Computer MCP 访问令牌。Cloudflare 隧道令牌仅供 `cloudflared` 使用。
  若已撤销，请点 **编辑** 替换隧道令牌，再重启隧道。
- **临时隧道返回 405**。临时隧道不支持通过 GET 建立 SSE 流。请选择支持 POST
  和 JSON 响应的客户端，或改用命名隧道。
- **没有登录请求**。检查[账号条件](Cloudflare.md#连接客户端)和该连接的
  [OAuth 设置](Cloudflare.md#oauth-配对)。命名隧道应保留公网 Host 并转发发现和 OAuth
  路径。检查 Cloudflare Access 策略。配对码过期后请重新登录，遇到陌生请求应拒绝。
- **地址已就绪，仍在等待工具调用**。核对所选主机名，让客户端调用 `system.time`。
  在 **审计日志** 中查看本次启动后的调用结果。在 **隐私与安全性** 中处理待批准请求，
  批准后让客户端重试。

### 自有域名设置中断

Cloudflare 设备短码过期后请重新登录。看不到域名时请检查所选账号和域名权限。
如果提示退出登录需要处理，请到 Cloudflare 检查设备授权。

如果只完成了部分设置，请[重新审查同一条路由](Cloudflare.md#使用自己的域名)，
到 Cloudflare 核对已记录的资源 ID，确认后再继续。保留已有的 DNS 记录。
如果设置已完成但启动失败，请使用 **Cloudflare 命名隧道** 下已保存的连接。

## 外部编辑配置后未生效

Gateway 运行时，保存配置文件会先验证候选配置，再切换正在使用的配置。现有连接和任务
继续保留。如果配置格式、Provider 启动、工作目录访问或持久化失败，Gateway 状态会显示
配置重新加载错误，继续使用此前已接纳的配置，不会改写你保存的文件。

修复报错原因后再次保存文件，或通过 App、所有者 CLI 应用修正后的配置。如果原因是
Provider 暂时不可用等外部问题，修复后再次保存相同文本也会触发重试。在同一 App 进程中
重新启动 Gateway，会重新检查其停止期间保存的配置。全新 App 进程启动时，磁盘上的
配置仍必须通过验证；不能依靠此前进程的运行配置绕过无效的启动文件。

## 配置恢复冲突

配置文件写入中断后，恢复逻辑会根据数据库实际提交的版本完成替换或还原原文件。
恢复记录保存在配置文件旁，未成功提交的事务不会生成已激活的历史版本。
如果恢复时发现无法确认归属的外部编辑，会保留编辑内容和恢复记录并报告冲突。
请一起保留配置文件、恢复记录和控制平面数据库用于诊断；不要删除恢复记录或丢弃
外部编辑来绕过错误。这些文件属于私有配置，不要把内容发布到公开 Issue。

如果提示另一项配置写入正在进行，可在其结束后重试；预览已过期时，需要重新预览再应用。

## 安全地收集诊断

在 **诊断** 中点 **导出** 获取脱敏诊断包。请勿手工粘贴钥匙串内容、API 密钥、
隧道令牌、授权请求头或设备短码。命名隧道的访问令牌只显示一次，遗失后请重新生成并
更新客户端。
