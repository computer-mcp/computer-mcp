# 连接 Cloudflare

在 Mac 上打开 Computer MCP，选择 **Cloudflare**。可以先用临时地址试用，再用自己的
域名设置固定地址。两种连接都通过需要身份验证的 Streamable HTTP 访问 Mac 上的工具。
使用期间请保持 Mac 在线、App 运行。连接 ChatGPT 请用
[OpenAI Secure MCP Tunnel](ChatGPT.md)。

## 试用临时隧道

1. 点 **快速开始** 旁的 **启动**。无需 Cloudflare 账号或域名。缺少 `cloudflared`
   时，App 会按需安装。
2. 等待 **MCP 地址** 出现，用以 `/mcp` 结尾的完整 HTTPS 地址[连接客户端](#连接客户端)。
   地址中不含凭据。
3. 用完点 **停止**。停止连接、退出 App 或隧道进程退出后，本次地址、密钥和 OAuth
   授权都会失效。重新启动后，请在客户端更新地址，重新登录或复制新的请求头值。

临时隧道（Quick Tunnel）适合试用。MCP 请求通过 POST 发送，响应采用 JSON。
临时隧道不支持 SSE 流。在有效会话中向 `/mcp` 发送已认证的 GET 请求会返回 405。
可用 `tools/list` 刷新工具列表。需要实时通知或用于生产环境时，请[使用自己的域名](#使用自己的域名)。

## 连接客户端

如果同时运行多个隧道，先在 **连接** 中选对主机名，再选择接入方式。

- **Claude 客户端**。在 Mac 上点 **添加到 Claude**，或点 Claude 旁的二维码按钮，用手机扫码。
  两种方式都会打开 Claude 的添加连接器页面。核对预填的 Computer MCP 名称和 MCP
  地址，继续授权，保留浏览器页面以便配对。
- **Gemini 客户端**。点 **复制并打开**，在 Gemini 网页版的应用页面添加自定义应用，
  粘贴地址并登录。能否添加取决于[账号条件](https://support.google.com/gemini/answer/17209137?hl=en)，
  包括使用美国地区的个人账号、年满 18 岁、使用英语并开启活动记录。
- **Antigravity 客户端**。按[设置指南](https://antigravity.google/docs/mcp/)在本地应用、CLI
  或 IDE 中添加 HTTP 类型的 MCP 服务器，填入地址并通过 OAuth 登录。
  支持自定义请求头时，也可以使用 [Authorization 请求头](#使用请求头认证)。
- **其他 MCP 客户端**。点 **复制地址**，填入 HTTP 服务器地址。使用临时隧道时，
  展开 **其他 MCP 客户端**，点 **复制授权请求头值**，直接粘贴到 `Authorization`
  的值栏。复制的内容已包含 `Bearer` 和空格。持有该值的人可在连接停止前使用相应权限。
  请勿将它放入网址、聊天或日志。命名隧道请用[已保存的访问令牌](#使用请求头认证)。

通过 OAuth 登录时，在 Mac 上打开 **客户端权限 → 登录请求**。对照浏览器页面核对
六位配对码、客户端主机、回调主机和目标连接。确认是自己的请求后，选择所需的配置方案，
点 **批准**，再回到客户端完成登录。若看不到对应入口，请检查[允许的客户端主机](#oauth-配对)。

### 验证工具调用

让客户端在这台 Mac 上调用 `system.time` 并报告时区。此只读工具需要 **设备信息** 权限，
无需项目。检查返回结果，再回到 **Cloudflare**。地址就绪后，客户端成功调用一次工具，
连接才会显示 **已连接**。通过 OAuth 确认客户端身份时还可显示主机名。
共享请求头只能证明有人使用了该凭据。

在 **审计日志** 中按工具名或请求 ID 搜索，核对调用方 `cloudflare-tunnel` 和配置方案。
验证只统计当前隧道实例启动后，使用当前访问令牌或有效 OAuth 授权且配置方案匹配的成功调用。
登录、列出工具、批准权限或调用失败都不计入。更换令牌或撤销授权后，对应的验证记录
随即失效。每条连接都要单独验证，从临时地址换到固定地址后也要再试一次。

### 选择权限

两种连接都遵守 Mac 上的权限设置。请求头认证使用网关配置方案，临时隧道和通过引导
创建的命名隧道默认使用 `cloudflare-observe`。每个 OAuth 授权使用配对时选择的配置方案。
在 **隐私与安全性** 中分别检查各项目的读写和网络访问、文件与文件夹、插件、MCP
服务器、屏幕和桌面控制权限。持久更改会影响共用该方案的所有客户端。
详见[配置方案](../Config.md#callers-and-profiles)。

完全访问可让程序以 Mac 用户的身份运行，须另行在本机同意。临时连接只支持 **仅此会话**，
重启后无法恢复终端会话。临时凭据和 OAuth 授权只留在内存中，脱敏审计记录和保存的
配置方案更改会保留在 Mac 上。

## 使用自己的域名

准备好可管理域名的 Cloudflare 账号，选一个未使用的子域名。

1. 在 **使用自己的域名** 下点 **登录 Cloudflare…**。App 会为设置过程准备专用的
   [Cloudflare CLI](https://developers.cloudflare.com/cf/get-started/) 和 Node.js。设备登录使用独立的 CLI 配置。
2. 点 **打开 Cloudflare**，或用手机扫描登录二维码。两种方式都会打开
   `dash.cloudflare.com` 的设备授权页面。二维码中含有短码，请勿分享。
   在短码过期前核对两端的短码。确认允许读取账号和域名、管理隧道和编辑 DNS 后再批准。
3. 选择 **账号** 和 **域名**，填写 **子域名**（如 `mcp`），核对 **源站端口**。
   点 **审查变更…**，App 会先检查冲突。
4. 核对账号 ID、公网主机名、隧道名称、本机源站和代理 CNAME。
   点 **创建隧道和 DNS 记录** 后，App 才会创建远程管理的命名隧道、配置路由和发布
   DNS 记录。已有记录不会被覆盖。
5. App 会保存并启动隧道。如需请求头认证，请在关闭窗口前保存[访问令牌](#使用请求头认证)。
   用新地址[连接客户端](#连接客户端)并验证工具调用。

如遇中断，请对照 **尚未完成的 Cloudflare 设置** 核实 Cloudflare 里的资源。
取消操作会保留已创建的远程资源。重新登录，使用相同的账号、域名、子域名和端口
再次审查。出现 **继续设置** 时可从中断处继续。若资源或 ID 冲突，先到 Cloudflare
核查。如果 **Cloudflare 命名隧道** 下已有该连接，先运行诊断，再尝试启动。

## 选择 cloudflared

展开 **高级 → cloudflared 工具**。临时连接和域名引导优先使用通过 **选择路径…**
指定的可执行文件，其次是 App 管理的版本，最后查找系统安装的版本。自定义路径无效时
会停止设置。点 **重置路径** 恢复自动选择。**安装** 和 **更新** 只管理 App 专用、
经过校验的副本。有可用的旧版本时可以 **回滚**。自选的程序需自行维护。
要更改已有命名隧道保存的路径，请编辑该连接。

## 手动设置

如果已有远程管理的命名隧道，请在 Cloudflare 控制台将公网主机名路由到
`http://127.0.0.1:<源站端口>`，并取得隧道令牌。持有此令牌即可运行隧道，请妥善保管。
如有需要，可另设 Cloudflare Access 应用和 Service Auth 策略。
命名隧道需要 `cloudflared` 2025.4.0 或更高版本才能使用 `tunnel run --token-file`。
缺少程序时可以在 **高级** 下点 **安装**。

1. 展开 **手动设置**，点 **添加 Cloudflare 连接**。
2. 填写本机配置方案 ID、命名隧道名称、不带协议和路径的公网主机名、隧道令牌。
   网关配置方案可选 **Cloudflare 观察**（`cloudflare-observe`）或
   **Cloudflare 控制**（`cloudflare-operate`）。
3. 在 **高级** 下设置不同的源站端口和指标端口，按需填写 `cloudflared` 的绝对路径。
   源站端口须与控制台路由一致。需要登录时配置 [OAuth](#oauth-配对)。
4. 保存连接。如使用请求头认证，请先保存访问令牌。
   在 **Cloudflare 命名隧道** 下先点 **运行诊断**，再点 **启动**。
   诊断会检查可执行文件、两项钥匙串凭据、调用方与配置方案、隧道模式和运行中的本机指标端点。

## 使用请求头认证

命名隧道会单独生成 Computer MCP 访问令牌。需要请求头认证时，请在一次性窗口中将
令牌复制到客户端的安全存储。窗口只显示令牌，设置 `Authorization` 时需在前面加上
`Bearer` 和一个空格。遗失后可点 **编辑**，选中 **生成新的 Computer MCP 访问令牌**，
保存并更新客户端。隧道令牌留在 Mac 上。两个令牌都保存在钥匙串中，清单和配置导出
不含令牌值。

```text
Authorization: Bearer <computer-mcp-access-token>
```

如果 Cloudflare Access 策略要求服务令牌，客户端还需自行提供 `CF-Access-Client-Id`
和 `CF-Access-Client-Secret`。Computer MCP 不保存这两个值。

## OAuth 配对

临时隧道和通过引导创建的命名隧道会开启 OAuth，允许的客户端元数据主机包括 `claude.ai`、
`claude.com`、`accountlinking.google.com`（Gemini）和 `antigravity.google`。
已有连接保留各自的设置。手动设置默认关闭 OAuth，允许列表默认只包含两个 Claude 主机。

如果网络需要代理，请在应用中打开 **通用 → 网络 → 使用系统代理**，然后重试登录。
此选项默认关闭，仅对临时或命名隧道新发起的 OAuth 客户端元数据请求生效。
只有上面四个主机中已获该隧道允许的主机才能使用代理，且仅限 HTTPS 的 443 端口。
自定义主机和其他受支持的端口仍直连经核实的公网 IP 地址。隧道流量和其他连接不受影响。

请只使用可信的代理。代理能看到并解析主机名，还能控制对目标网站的访问。
应用无法独立核实最终的 IP 地址。应用只采用 macOS 返回的首选方式，支持直连、
HTTP 或 HTTPS 代理（CONNECT）和 SOCKS5。自动代理配置和代理认证均不受支持。
代理失败时，请求也会失败，不会改为直连。

要在命名隧道上允许其他客户端，请点 **编辑**，打开 **允许通过 OAuth 登录**，
在 **允许的客户端主机** 中添加完整主机名。保留仍需使用的条目，用逗号分隔。
主机名不能包含协议、端口、路径或通配符。列入名单只允许检查元数据，登录仍需本机批准。

获取元数据前，网关会核对 Gemini 客户端元数据地址中的账号标识与
`oauth-redirect.googleusercontent.com` 下 `/r/` 或 `/a/` 回调中的标识是否一致。
Antigravity 只接受 `https://antigravity.google/oauth/client-metadata.json`
和 `https://antigravity.google/oauth-callback` 这一对地址。
回调还必须在客户端元数据文档中注册。

本机所有者可通过 CLI 管理配对和命名隧道设置。

```sh
computer-mcp tunnel cloudflare save partner --tunnel-name computer-mcp-release --public-hostname mcp.example.com --gateway-profile cloudflare-observe --oauth-enabled
computer-mcp clients authorizations
computer-mcp clients authorize <pairing-code> --profile cloudflare-observe
computer-mcp clients deny <pairing-code>
computer-mcp clients grants
computer-mcp clients revoke-grant <grant-id>
```

上例更新已有连接并保留凭据。新建连接还需 `--tunnel-token-stdin`。重复使用
`--oauth-client-host <host>` 会替换整个 CIMD 主机允许列表。
`--no-oauth-enabled` 可关闭 OAuth。保存已有连接时，省略这些选项会保留原设置。
清单键为 `oauth_enabled` 和 `oauth_client_allowlist`。空列表不接收新客户端。
变更会应用到运行中的监听器。

客户端连接 `https://<hostname>/mcp`，通过 CIMD、S256 PKCE 和本机批准获得授权。
隧道路由需保留公网 Host，并转发 `/.well-known/…`、`/oauth/…` 和 `/mcp`。
配对十分钟后过期。公网页面只能查询状态，只有本机所有者可批准或拒绝。
批准时必须明确指定配置方案（CLI 为 `--profile`，控制面为 `profile_id`）。
该方案须允许 `cloudflare-tunnel`，不能使用 `local-admin`。App 会重新核对权限摘要，
所选方案发生变化后须重新审阅。批准或拒绝时可加 `--tunnel-id` 区分不同连接的同码请求。

在 **客户端权限 → 已登录的远程客户端** 中查看授权对应的连接、配置方案、批准时间和
最近使用时间。点 **撤销** 或运行 `clients revoke-grant` 会使令牌立即失效，并结束
该授权的网关会话和数据流。`clients revoke` 用于管理已保存的完全访问信任。

OAuth 授权码单次使用、有效期六十秒。访问令牌有效一小时。刷新令牌每次使用都会轮换，
三十天未使用即过期。重用旧刷新令牌或撤销刷新令牌都会撤销授权，结束相关会话和数据流。
审计记录授权撤销和会话结束（`oauth.sessions_ended`）。命名隧道只在数据库保存 OAuth
令牌和授权码的 SHA-256 摘要。临时连接结束时，未到期的令牌也随即失效。
日志、审计和钥匙串都不保存 OAuth 原值。

替换 Computer MCP 访问令牌会立即更新监听器，包括正在启动的监听器。
独立的 Cloudflare Access 策略仍需允许该客户端访问相关路径。

HTTP 在请求头阶段进行准入：开启 OAuth 时，`/mcp` 验证凭据期间暂停读取请求体，
失败即返回带资源元数据挑战的 401 并关闭连接；未开启时保持同步 Bearer 验证。
OAuth 路径也在请求头阶段扣除地址限流额度。请求头和 OAuth 请求体上限均为
16 KiB，已认证 MCP 请求体上限为 8 MiB；声明长度或流入字节超限均返回 413 并
关闭。请求体须在请求头后 15 秒内完成，首次请求头也限时 15 秒，否则返回 408
并关闭。每个监听器最多容纳 32 条尚未认证的连接，超额返回 503 并关闭。公开
OAuth 连接在 MCP 认证或断开前保留名额，空闲限时同为 15 秒。

每条隧道最多保留 128 个待批准或已批准但未交付的配对请求，同一客户端地址
最多三个。CIMD 获取前先预留名额：同一地址最多一个获取请求，整条隧道最多
四个并发获取。超过限制直接返回 429 `temporarily_unavailable`，不发起获取；
失败或取消会释放名额。

令牌端点的 400 错误码：参数缺失、为空、重复或内容类型不支持为
`invalid_request`；授权类型不支持为 `unsupported_grant_type`；scope 不是
`mcp` 为 `invalid_scope`；授权码、刷新令牌、客户端 ID、回调、PKCE 或 resource
错误、过期、重用或绑定不符为 `invalid_grant`。客户端认证方式不支持时返回
401 `invalid_client`，`WWW-Authenticate` 挑战与所尝试的 Authorization 方案一致
（Basic 请求返回 `Basic`）。授权端点在验证回调后以 `unsupported_response_type` 或
`invalid_scope` 重定向。回调保留已有查询，追加参数中的 `+` 编码为 `%2B`，
空格编码为 `%20`。

## 诊断与恢复

展开 **命名隧道诊断**，点 **检查请求** 刷新状态。它与
`computer-mcp doctor --journey cloudflare` 都检查第一条运行中的命名隧道。
若没有运行中的命名隧道，则检查第一条已配置的命名隧道。**已就绪** 表示传输正常，
**已验证** 还需要匹配的成功调用。逐条验证请在 **连接** 中切换地址。也可在
**管理隧道** 或通过[本机 CLI](../CloudflareRunbook.md#lifecycle-and-verification)
管理指定连接。

停止命名隧道会清理临时 `0600` 令牌文件，停止 `cloudflared` 和本机回环服务。
Cloudflare 账号内的隧道、DNS 记录和客户端管理的 Access 服务令牌仍会保留。
连接异常时请看[常见故障](Troubleshooting.md#cloudflare-连接问题)。

另见 [Quick Tunnel](https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/)、[Tunnel Token][token] 和 [Run parameters][run]。

[token]: https://developers.cloudflare.com/tunnel/advanced/tunnel-tokens/
[run]: https://developers.cloudflare.com/tunnel/advanced/run-parameters/
