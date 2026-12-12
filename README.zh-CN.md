<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/logo/logo-dark.png">
    <img alt="Computer MCP 图标" src=".github/assets/logo/logo-light.png" width="128" height="128">
  </picture>
  <h1>Computer MCP</h1>
  <p><strong>聊天在哪，你的电脑就在哪。</strong></p>
  <p>
    <a href="#快速开始">快速开始</a> ·
    <a href="https://computer-mcp.github.io/">产品官网</a> ·
    <a href="Documentation/README.md">文档</a> ·
    <a href="https://github.com/computer-mcp/computer-mcp/releases/latest">最新版本</a> ·
    <a href="README.md">English</a>
  </p>
</div>

让 ChatGPT 或其他兼容 MCP 的客户端直接使用本机能力。组合类型明确的工具、CLI、
MCP、Skills 与 Computer Use，跨多台电脑推进工作，每台宿主独立管理访问权限。
Codex 是可选集成。

- **接上你的 CLI 工具。** 注册命令或安装 CLI 插件，让 ChatGPT 调用已开放的工具、
  读取执行结果。
- **在对话里调用 Codex 写代码。** 使用独立 Codex 插件启动任务、跟进进度、查看结果。
- **用 MCP 和 Skills 扩展工作方式。** 直接接入 MCP 服务与可复用说明，或通过插件组合。
- **跨多台电脑工作。** 连接各台宿主，选择对应项目，在那台电脑的环境里使用工具。
- **开放什么，由你决定。** 配置项目、集成与隐私权限，在本机回答缺失权限请求。

Computer MCP 支持 macOS 15 或更新系统，可供 ChatGPT 和其他兼容 MCP 的客户端使用。
工具需按各插件的说明安装并配置。
Skills 提供说明和资源，实际执行使用已授权的工具。

## 30 秒理解工作方式

```text
ChatGPT · Codex · 其他 MCP 客户端
                 │
              已认证连接
                 ▼
          Computer MCP.app
                 │
 调用方 → Profile → 声明需求 → 权限判定 → 执行上下文
                 │
                 ▼
 Builtin · Skills · CLI · MCP · AX 兜底 · Git · Shell
                 │
                 ▼
        本地执行 → 有界结果 → 脱敏审计凭据
```

每次调用都绑定到调用方、Profile、能力和相关的已注册项目。未知工具、未授权
项目、不安全路径和无法验证的所有权声明都会 fail closed。

每台宿主独立保有凭据、注册、权限和审计。项目 ID 只属于对应宿主；连接多台
电脑不会共享文件或迁移运行中的进程。完整模型见
[产品定位](Documentation/Architecture/ProductIdentity.md)。

## 插件与直接集成

Plugin 是可以组合 MCP、CLI 和 Skills 的分发包。原生 MCP、本地 CLI 与 Skill
也支持直接注册；两种来源共用宿主策略、项目范围和审计。

可以使用 App 的插件管理页面，或本机管理 CLI：

```sh
computer-mcp plugins search --refresh
computer-mcp plugins list
```

官方包包括 [Codex](https://github.com/computer-mcp/plugin-codex)、
[Computer Use](https://github.com/computer-mcp/plugin-computer-use)、
[Claude Code](https://github.com/computer-mcp/plugin-claude)、
[Cursor](https://github.com/computer-mcp/plugin-cursor)、
[Swift Format](https://github.com/computer-mcp/plugin-swift-format) 和
[TRAE](https://github.com/computer-mcp/plugin-trae)（需要仓库访问权限）。选择发布附件安装，
检查依赖和工具暴露范围后再启用。新安装默认停用，不自动授予权限。Bundled 包
走相同生命周期，外部工具仍由用户或厂商管理。

原生 Computer Use 还受厂商调用者认证限制，并非仅授予
macOS 隐私权限即可保证可用；原生 AX 工具继续作为兜底路径。

安装、升级与恢复见[插件包](Documentation/Reference/PluginPackages.md)；经过验证的
命令投影和结构化覆盖范围见 [CLI Trees](Documentation/Reference/CLITrees.md)。

## 能做什么

- 让 ChatGPT 查看本地项目、调用已接入的资料工具，再把实现任务交给 Codex。
- 运行已注册的格式化工具、检查 Git diff，或通过已授权的本机命令处理文件，
  根据结果继续下一步。
- 围绕一个任务，组合 CLI 命令、下游 MCP 服务与可复用 Skills。
- 通过 OpenAI Secure MCP Tunnel 连接 ChatGPT。Claude、Gemini 等兼容客户端
  可试用 Cloudflare 临时隧道，也可使用自己的域名，具体取决于客户端和账号支持。
- 通过 Computer Use 插件或原生 AX 工具接入桌面操作，实际可用性受相应 macOS
  权限和厂商调用者认证约束。

## 决定 Agent 能使用什么

宿主对每次调用检查 Profile 权限和托管限制。项目分别设置读写权限与网络访问；
屏幕、桌面控制、文件与文件夹、插件和 MCP 服务器都有独立权限。新主体默认拥有
机器信息与 Skills 权限。归档安装插件贡献的 Skills 暂不可用，
需先将公开包内容与宿主私有插件状态分离。

未授予的权限返回 `permission.required` 和待处理请求。可在 **隐私与安全性** 或
本机 CLI 中处理。**仅这一次** 只对原调用的重试及其执行生命周期有效。**始终允许**
会更新共享的配置方案。项目注册可选 **允许** 或 **不允许**。批准后需由客户端重试。
显式拒绝和托管限制不会产生授权提示。

执行方式独立于权限。完全访问需要 Profile 允许，并由用户在本机对连接明确同意；
它不会授予项目、屏幕或其他宿主权限。支持完全访问执行的后端会以 macOS 用户的
操作系统权限运行程序，包括用户可访问的文件与凭据。**仅此会话**与**始终允许此客户端**分别控制
连接同意和保存的信任。Cloudflare 临时隧道的完全访问仅对本次会话有效。
修改权限使旧同意失效，并撤销依赖被收回权限的执行。
本机控制方式见[客户端权限](Documentation/Reference/CLI.md#client-access)。

所有程序启动都必须有可强制执行的授权上下文。通用沙盒写入所需的 worktree／私有
Git 上下文，以及项目绑定的插件／服务器上下文尚未接入，相应操作会被拒绝。
缺少上下文不会回退到完全访问。Darwin 无法证明持久进程归属的任意完全访问执行
也仍不可用。App 将长期隧道凭据保存在 macOS 数据保护钥匙串中。临时隧道凭据
只在本次运行期间保存在内存中。示例、诊断、日志和审计只保留占位符或脱敏摘要。

文件与结构化工具逐级检查目录句柄，拒绝检查时发现的符号链接和已有多硬链接文件，
保护 Git 元数据与配置。新建文件完成后通过描述符检查链接数；并发链接可能在检查前
读到内容，具体边界见[工具参考](Documentation/Reference/Tools.md#file-mutation-boundaries)。
元数据修改后重查路径、父目录与链接数，失败时通过原句柄
恢复模式、时间和受影响的扩展属性。解压只列举一次，通过暂存目录描述符启动 tar，
将单次提取的内容流写入宿主创建的文件，核对后通过锚定重命名发布。
解压保留归档成员的修改时间；目录模式与时间在内容发布和暂存清理完成后，从深到浅恢复。
已有的目标目录保留自身的模式与时间。
清理只删除能证明由本次操作创建的条目：APFS 上按 inode，Linux 上按内核文件句柄，
其他文件系统使用保留描述符，每次操作最多 64 个，并预留清理容量。
外来条目保留在暂存目录中，错误会列出保留路径。
废纸篓操作拒绝项目根目录、先检查所有成员，允许
多硬链接普通文件。这些检查不构成并发事务隔离；检查时点和回滚限制见工具参考。
SQLite 查询使用安全模式，CLI 帮助只返回登记的元数据。
Linux 的 tar 格式解压使用 GNU tar，ZIP 格式解压需要登记 `bsdtar` 可执行文件。
未提供归档工具或 SQLite CLI 绑定时，工具在创建目标或启动相应命令前返回不可用错误。
文件移动仅限同卷；
macOS 复制保留数据、扩展属性、资源叉、ACL、模式和时间，跨卷请先复制，再删除源文件。
glibc Linux 复制保留数据、模式、访问与修改时间、可见扩展属性（含 POSIX ACL），
所有权沿用新建目标；macOS 资源叉、创建时间和 BSD 文件标志不在 Linux 复制范围内。
写入保护各层级的 `.git` 路径分量，比较前做 Unicode 规范化并忽略大小写。
文件访问创建时检查布局：根目录 `.git` 为符号链接，或项目内的 Git 目录、公共目录
不在含 `.git` 的路径下时，拒绝该项目的全部写入。宿主 Git 在每次调用前拒绝
含 `include` 或 `includeIf` 条目的本地配置。
宿主 Git 操作禁用仓库配置指定的程序，`git.commit` 只提交
明确的 `paths`，保留其他已暂存改动。

完整边界见[安全与隐私架构](Documentation/Architecture/SecurityAndPrivacy.md)，安全问题
请按 [SECURITY.md](SECURITY.md) 报告。

## 能力状态

| 状态 | 能力 | 说明 |
| --- | --- | --- |
| 稳定 | App-owned 本地网关、项目注册、Profile、权限请求和脱敏审计 | macOS 15+ 默认产品控制平面 |
| 稳定 | 本地 MCP、经 OpenAI Secure MCP Tunnel 连接 ChatGPT、Cloudflare Named Tunnel | 每条远程路径都有独立 Caller 与 Profile 边界 |
| 试用 | 需要认证的 Cloudflare 临时隧道 | 地址和凭据仅当次有效，不支持实时工具通知 |
| 稳定 | Builtin、Skill、已注册 CLI、下游 MCP、Shell 与原生 AX 兜底 | 是否可用仍取决于 Profile、项目、依赖和 macOS 权限 |
| 稳定 | 受治理的项目与 Git 操作 | 调用需要权限及可强制执行的上下文；不会隐式 Push |
| 稳定 | 插件包生命周期、直接／插件 MCP 注册、经过验证的 CLI Tree 与配置的 Skills 库 | 宿主授权独立，不自动安装外部依赖 |
| 规划中 | 更广的平台支持和更完整的高级编排 UI | 暂无承诺日期；当前签名 App 仅支持 macOS |

Shell 与已注册进程提供稳定 ID、输出游标、标准输入写入和取消。等待调用默认两分钟、
最多十分钟；后台执行默认无时限，保留最近 8 MiB 输出。断线续读、重启恢复与限额
见[执行工具](Documentation/Reference/zh-CN/Executions.md)。程序启动需要已授权的执行上下文。

## ChatGPT 编排，Codex 执行

ChatGPT 可以查看已注册项目，并通过独立的 [Codex 插件](https://github.com/computer-mcp/plugin-codex)
执行编程任务。宿主管理工具授权、项目、权限请求与审计；插件负责执行与运行时生命周期。

## Computer MCP、Dots 与 Codex Remote

| 选择 | 适合的工作 |
| --- | --- |
| **Computer MCP** | 跨电脑、跨兼容 MCP 客户端，直接组合使用受治理的通用本机能力 |
| **OpenAI Dots** | 带记忆、应用和主动跟进的常驻云端 Agent；同时连接一台个人电脑 |
| **Codex Remote** | 跨已连接电脑启动、跟进、审批和审查 Codex 编程任务 |

Computer MCP 调用普通已注册工具不要求启动 Codex 任务，每台宿主执行自己的能力。
Dots 还有独立的云端电脑；Codex Remote 在选定的已连接宿主上执行编程任务。
账号和服务用量条款仍然适用。
[完整对比](https://computer-mcp.github.io/#comparison)说明接口、执行和权限边界，
OpenAI 官方来源于 2026-10-01 核实。

## 快速开始

Computer MCP 要求 macOS 15 或更高版本。

1. 从[最新版本](https://github.com/computer-mcp/computer-mcp/releases/latest)下载已
   公证的 Universal 2 DMG 和 `SHA256SUMS`；也可以用 Homebrew 安装，然后直接打开 App：

   ```sh
   brew install --cask computer-mcp/tap/computer-mcp
   ```

2. 校验摘要，将 **Computer MCP** 拖入“应用程序”，并从 Finder 打开安装后的 App。
   macOS 隐私授权绑定的是这个签名 App 身份。
3. 在欢迎页或侧栏选择连接方式。**概览** 显示网关状态和各个连接入口。

### 试用远程客户端

打开 **Cloudflare**，点 **快速开始** 旁的 **启动**。无需 Cloudflare 账号或域名。
以 Claude 为例，用手机扫描 **添加到 Claude** 旁的二维码，也可直接在 Mac 上点该按钮。
核对连接器名称和地址，在 Mac 的 **客户端权限** 中核对配对码，选择配置方案并批准请求。
让 Claude 在这台 Mac 上调用 `system.time`，查看 Cloudflare 页面是否显示 **已连接**。

点 **停止** 后，临时地址和凭据随即失效。需要固定地址时，选 **使用自己的域名**，
审查隧道和 DNS 变更后再确认。[Cloudflare 指南](Documentation/Reference/zh-CN/Cloudflare.md#连接客户端)
也介绍了 Gemini、Antigravity 和支持自定义请求头的客户端。
连接 ChatGPT 请选 **ChatGPT**，使用 OpenAI Secure MCP Tunnel。

### 连接本地客户端

1. 打开 **本地客户端**，如果网关尚未运行，点 **启动**。
2. 点 Codex、Claude Code 或 Claude Desktop 旁的 **连接…**，核对更改后确认。
   确认 Claude Desktop 的更改前先退出 Claude Desktop。终端中可使用
   [注册命令](Documentation/Reference/CLI.md#local-client-registration)完成同样的操作。
3. 新建会话或重新打开 Claude Desktop。让客户端调用 `project.list`，
   在 **审计日志** 中查看成功请求。

也可以在 **本地客户端** 点 **安装命令行工具**。安装过程无需 `sudo`，会创建
`~/.local/bin/computer-mcp`。安装后可在终端运行 Doctor 检查状态。

```sh
computer-mcp doctor --journey local
computer-mcp doctor --journey local --json
```

只有 Ready 或 Verified 才返回退出码 0。即使 App 不可用，schema-1 JSON 仍可解析，
并且不会包含凭据值。

后续可阅读[快速开始](Documentation/Reference/QuickStart.md)、
[ChatGPT Runbook](Documentation/Reference/ChatGPTWebRunbook.md)或
[Cloudflare Runbook](Documentation/Reference/CloudflareRunbook.md)。普通 App 用户不
需要 TOML。

## 架构

App 统一拥有 Gateway、私有 Control Socket、项目 Bookmark、Profile、Provider
与 Tunnel 生命周期、Keychain 凭据和审计数据库。本地客户端使用当前用户独占的
Unix-domain Socket。ChatGPT 使用 OpenAI Secure MCP Tunnel。Cloudflare 将公网
HTTPS 请求转发到需要认证的本机回环地址。请求头认证使用连接的网关配置方案，
OAuth 客户端使用配对时选择的配置方案。临时隧道和通过引导创建的命名隧道
会开启 OAuth。手动设置默认关闭 OAuth。已有隧道保留各自的配置。
详见 [OAuth 设置与撤销](Documentation/Reference/zh-CN/Cloudflare.md#oauth-配对)。

Gateway 解析精确工具名，绑定 Caller/Profile/Project，检查权限与托管限制，安装可强制执行的上下文，分发一个有界 Adapter，并记录脱敏结果。Standalone
TOML 模式只用于开发和诊断，不共享 App 的 Bookmark 或 Keychain 状态。

当前架构见 [Gateway](Documentation/Architecture/Gateway.md)、
[Runtime](Documentation/Architecture/Runtime.md)和
[能力所有权](Documentation/Architecture/Ownership.md)；完整命令与 Schema 见
[Reference](Documentation/Reference/README.md)。

## 当前限制

- 签名产品目前仅支持 macOS 15 或更高版本。
- 远程连接取决于网络与服务可用性、客户端支持和账号策略。配置固定的 Cloudflare
  地址需要有权管理相应域名。
- 需要 Accessibility 或 Screen Recording 的能力必须把权限授予已安装的签名 App；
  其他能力不受影响。
- 多个合格项目存在时不会静默选择一个；不会隐式 Push Git Commit。
- 开发构建或 ad-hoc 签名 App 不是正式版本，也不会继承已安装正式版的 macOS 隐私
  与 Keychain 身份。

## 文档导航

- [文档首页](Documentation/README.md)
- [快速开始](Documentation/Reference/QuickStart.md)
- [CLI Reference](Documentation/Reference/CLI.md)
- [配置 Reference](Documentation/Reference/Config.md)
- [工具 Reference](Documentation/Reference/Tools.md)
- [常见故障](Documentation/Reference/Troubleshooting.md)
- [架构](Documentation/Architecture/README.md)
- [安全与隐私](Documentation/Architecture/SecurityAndPrivacy.md)
- [版本规则](VERSIONING.md)
- [发布流程](Documentation/Reference/Release.md)

## 开发与贡献

修改 Product 或 Target 前先检查 [Package.swift](Package.swift)。在仓库根目录构建与
测试：

```sh
swift-format lint --strict --recursive --configuration .swift-format Package.swift Sources Tests
/usr/bin/swift build
/usr/bin/swift test
```

Standalone 开发模式每个进程只使用一个显式 TOML：

```sh
swift run computer-mcp serve stdio --config Examples/computer-mcp.toml
swift run computer-mcp config validate --config Examples/computer-mcp.toml
swift run computer-mcp tools list --config Examples/computer-mcp.toml
```

Standalone 不使用 App-owned Bookmark、数据库状态或 Keychain Tunnel 凭据，也不能
作为第二个 App 状态所有者同时运行。提交修改前请阅读
[Examples](Examples/README.md)和 [CONTRIBUTING.md](CONTRIBUTING.md)。

正式版本来自 canonical master 的受保护发布 Workflow。源码检查、构建、Developer ID
签名、公证、Staple、签名 Tag、附件上传和正式发布均在 GitHub Actions 完成，官网自动
同步公开发布记录。完整流程见
[Release Reference](Documentation/Reference/Release.md)。

Computer MCP 采用 [Functional Source License 1.1，Apache 2.0 Future License](LICENSE)
（FSL-1.1-ALv2）：除做竞争产品或服务外，任何用途都可以；每个版本发布两年后转为
Apache-2.0。官方可执行版本另附[最终用户许可协议](EULA.md)。
