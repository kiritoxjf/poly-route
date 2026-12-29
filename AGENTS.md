# AGENTS.md

本文件是参与 PolyRoute 开发的编码 Agent / 工程师的工程规范。开始任何任务前请先阅读本文件与 [README.md](./README.md)（中文版：[README.zh-CN.md](./README.zh-CN.md)）。

## 0. 当前阶段

- 仓库处于 **M2 供应商与对话 MVP**：M0 设计与 M1 骨架已完成。已落地加密保险库、SQLite schema v9、实验性 Cursor 订阅登录、模型目录与启用管理、默认模型、自定义 API Key 供应商（OpenAI Chat / Responses、Anthropic Messages、Gemini）、内置 API Key 预设（ChatGPT、OpenAI、Anthropic、Gemini、DeepSeek、Kimi、GLM、MiniMax、Qwen、OpenRouter、Ollama、LM Studio）、models.dev 元数据补全，以及四种协议与 Cursor 的流式对话、会话持久化和 Cursor 多轮上下文。Cursor 流式取消、推理展示和用量账本尚未完成。对话折叠属 M3，精炼在 M3 之后，见 `docs/design/conversation-memory.md`。
- 未经任务明确要求，不要凭空扩展后续里程碑范围或改动设计决策；需要落地 M2+ 功能时，先确认对应里程碑（见 README 的 Roadmap / 路线图章节）。
- 若实现与文档冲突，以 README 的产品/架构约定为准；若文档本身需要变更，在同一变更中更新文档并说明原因。

## 1. 文档地图与事实源

| 文档 | 作用 |
| --- | --- |
| `README.md`（英文主版本） / `README.zh-CN.md`（简体中文） | 产品定位、功能设计、总体架构、数据模型、路线图、风险；两版需同步，冲突时以英文版为准 |
| `AGENTS.md` | 工程约束、目录与依赖规则、编码/测试/安全规范、常用命令 |
| `DESIGN.md` | 视觉与交互设计系统：v1 深色/科技感/高信息密度 token、组件、主题策略、动效与触感、数据可视化、图标、文案与无障碍规范；所有 UI 变更的事实源 |
| `docs/design/screens-and-flows.md` | 页面与核心流程：信息架构、5 tab 归属、页面清单、核心用户流程、空/加载/错误状态约定 |
| `docs/design/conversation-memory.md` | 单一持续对话的折叠、精炼、冷归档、记忆与技能；折叠属 M3，精炼在 M3 之后，M2 不实现 |
| `docs/spec/ffi-contract.md` | Flutter–Rust FFI 契约：初始化/握手、命令与流、DTO、run 事件与审批、背压/取消、密钥边界；FFI 变更的事实源 |
| `docs/spec/error-model.md` | 错误模型：分类、稳定错误码、重试语义、类型化建议动作、脱敏详情、本地化映射与测试要求 |
| `docs/adr/NNNN-*.md` | 架构决策记录：模板与 0001–0006（技术栈与 clean-room、本地存储与保险库、路由与故障转移、远程 magpie 兼容、许可证、持续对话记忆生命周期） |
| `docs/compat/`（待建） | 与 magpie 的协议/备份兼容说明、测试向量与差异记录 |
| `docs/subsystems/`（待建） | 各子系统细化设计，随实现补充 |

规则：一个事实只在一个地方定义，其他文档用链接引用；不要在多处复制会漂移的细节。

## 2. 硬性约束（不可违反）

### 2.1 Clean-room 与 magpie 边界

- **禁止复制或改写 yetone/magpie 的源码、Go 实现、界面文案、图片/图标/Logo 等资源** 到本仓库。PolyRoute 不在 magpie 源码上二次开发。
- 兼容性只通过公开文档、公开协议、公开 API 行为与独立编写的测试来对齐；可参考 magpie 的公开文档（README、`docs/reference.md`、`docs/integrating.md` 等）理解语义。
- 不使用 magpie 的名称/Logo 作为 PolyRoute 品牌；提及兼容性时使用事实性描述（如 "Magpie-compatible provider"）。
- 不要修改或提交 magpie 仓库内容；如需兼容性验证，在测试中用环境变量指向外部实例，不把其代码或凭据带入本仓库。

### 2.2 技术栈与分层

- 移动端：**Flutter (Dart) + Rust Core**，通过 **flutter_rust_bridge v2** 通信。
- Rust Core 是业务逻辑、网络、存储、状态机的唯一事实源。Flutter 只做 UI、平台能力（安全存储/浏览器/文件选择/分享/通知/生命周期）和展示状态。
- 禁止在 Dart 中直接调用模型厂商 API、维护第二份业务数据库、解析供应商协议或保存长期密钥。
- 平台相关能力通过 Rust trait / 平台服务接口注入，保持 `core`、`protocol` 等 crate 平台无关、可单元测试。

### 2.3 移动端假设

- 不假设存在常驻守护进程或对外可访问的 localhost 网关；Core 作为进程内库运行。
- 移动端 MCP 只支持 Streamable HTTP / HTTP+SSE；`stdio` 仅允许出现在开发 CLI/测试工具中。
- 所有长任务（模型流、Agent 循环、工具调用）必须支持取消、超时、事件持久化与进程重启后的中断恢复。
- 不假设 App 能在后台长期运行；遵守 iOS/Android 生命周期与权限限制，必要时显式降级并告知用户。

### 2.4 密钥与隐私

- 密钥、OAuth token、MCP token、同步口令、备份口令**永远不得**：
  - 以明文写入 SQLite、配置文件、日志、错误消息、崩溃上报、分析事件或提交到 Git；
  - 出现在 Flutter 业务状态、widget 树日志或调试输出中。
- 凭据存入系统安全存储/加密保险库，通过 `secret_ref` 引用；Rust 内存中使用 `secrecy`/`zeroize` 等降低残留。
- 测试夹具只能使用假密钥；脱敏后的日志才允许进入 tracing。
- 不实现订阅凭据导出/共享；带密钥备份必须显式选择并加密。

### 2.5 安全默认值

- TLS 默认开启（rustls）；明文 HTTP 仅允许用户对明确指定的局域网/本地地址显式开启，并记录风险提示。
- `web_fetch`、MCP HTTP 客户端等访问外部 URL 必须做 SSRF 防护：协议白名单、DNS/IP 校验、逐跳重定向校验、超时与响应大小限制，默认拒绝 localhost、私网、链路本地和云元数据地址（用户显式添加的局域网 MCP Server 除外）。
- 工具调用默认 `ask`；未标注只读/安全的工具、有副作用或破坏性的操作必须经用户确认。审批绑定具体 `tool_call_id`，不得自动批准未确认的调用。
- 工具输出与网页内容视为不可信输入，在上下文中明确标记，防止 prompt injection 升级为未授权操作。
- 远程 magpie / 同步使用最小权限 Key；不默认启用管理员写入权限。

### 2.6 订阅账号与合规

- 不绕过任何厂商的配额、限流、付费墙或鉴权；不伪造客户端身份；不实现共享账号逻辑。
- **Claude Pro/Max 订阅不得在移动端原生伪装实现**；必须通过远程 magpie 桥接（magpie 驱动真实 `claude` 二进制）。
- 非官方订阅适配器（如 ChatGPT/Codex、Copilot 等）必须：
  - 作为独立适配器模块，可被关闭/隐藏；
  - 首次启用展示风险提示（非官方用法、可能受条款/接口变更影响）；
  - 不阻塞其他供应商功能。
- 不对外宣称获得厂商官方支持或授权。

### 2.7 兼容性承诺

- 声称兼容 magpie 的协议/行为（网关端点、路由模式、配额/账号 API、备份格式等）必须有对应文档说明与测试。
- 不要静默改变已声明的 wire 行为；差异记录到 `docs/compat/`，并明确是"兼容"还是"有意偏离"。
- 远程 magpie 优先使用其原生端点（OpenAI Chat/Responses、Anthropic Messages、Gemini），避免不必要的协议转换损失。

## 3. 架构与依赖规则

### 3.1 目标目录结构

```
rust/
  Cargo.toml                 # workspace
  crates/
    core/                    # 领域模型、ID、错误、trait、配置
    protocol/                # canonical 模型 + 协议编解码/SSE/转换
    provider/                # 预设、模型目录、鉴权/OAuth、配额、请求执行
    routing/                 # 路由组、账号选择、故障转移、粘性、追踪
    agent/                   # Agent 循环、工具注册/执行、审批、上下文
    mcp/                     # MCP 客户端（Streamable HTTP/SSE、OAuth）
    storage/                 # SQLite schema/迁移/查询/FTS/用量账本
    masking/                 # 脱敏规则与流式还原
    sync/                    # 加密备份、WebDAV/S3/GitHub、magpie 导入
    ffi/                     # FRB 暴露层（薄封装）
  cli/                       # 开发/测试 CLI
app/                         # Flutter
  lib/core/                  # FRB 封装、平台服务、主题、l10n
  lib/features/<feature>/    # presentation / application / data
  test/
tools/                       # 构建、代码生成、检查脚本
docs/{adr,compat,design,spec,subsystems}/
```

### 3.2 依赖方向

- 允许：`core` ← `protocol` ← `provider` ← `routing` ← `agent`；上层可组合 `storage`、`mcp`、`masking`、`sync`。
- `ffi` 只依赖各 crate 的公开 API 做薄封装；不得包含业务规则。
- `core`、`protocol` 不得依赖网络/数据库/平台 API；`protocol` 不做账号选择或持久化。
- 禁止循环依赖；新增跨层依赖需在 PR 说明或补 ADR。

### 3.3 数据与状态

- 所有持久化经 `storage`；schema 变更必须通过**追加式版本化迁移**，不得修改已发布迁移；迁移需有升级测试。
- SQLite：开启外键与 WAL；时间统一 UTC；金额/费用使用整数（微美元 `i64`），token 使用 `u64`，避免浮点累计误差。
- 流式事件在产生时即增量持久化；运行状态可恢复为 `interrupted`，不能丢失已生成内容。
- 路由决策使用可注入的 Clock/Rng/配额源，确保测试可确定性复现。
- 领域 ID 使用 newtype（如 `ProviderId`、`SessionId`），避免字符串混用。

## 4. 编码约定

- 所有文本文件遵循 `.editorconfig` 与 `.gitattributes`：UTF-8、LF、文件末尾换行；Rust/TOML 4 空格，Dart/YAML/JSON/ARB 2 空格；Rust 行宽 100、Dart 80、Markdown 120；Markdown 保留硬换行尾随空格。二进制与生成文件按 `.gitattributes` 标记；不提交 `.gitignore` 中的密钥、签名、构建产物与本地配置。

### 4.1 Rust

- 使用 stable toolchain（版本在脚手架时写入 `rust-toolchain.toml`）；`cargo fmt` 统一格式。
- 库 crate 使用 `thiserror` 定义明确错误类型；`anyhow` 仅用于 CLI/测试。生产代码避免 `unwrap()`/`expect()`（不变量可附明确消息），禁止跨 FFI panic。
- 异步代码不执行阻塞 IO/CPU 重任务；必要时 `spawn_blocking` 或专用线程（如 SQLite 访问按设计约定）。
- 流式/取消必须响应 `CancellationToken`/drop 语义；不要遗留后台任务或泄漏连接。
- 日志使用 `tracing` 结构化字段；禁止记录密钥、Authorization、完整敏感 URL；错误对用户友好，对日志保留可诊断分类。
- serde 类型显式命名/兼容别名；外部 API 字段以协议文档为准，不凭猜测添加兼容逻辑。
- 公共 API 写文档注释；复杂状态机/算法补充不变量说明与测试。

### 4.2 Flutter / Dart

- 状态管理用 Riverpod，导航用 go_router；按 `features/<feature>/{presentation,application,data}` 组织。
- 不手改 `flutter_rust_bridge` 生成文件；修改 Rust 暴露接口后运行代码生成并提交生成结果（以 M1 确定的具体流程为准）。
- 所有用户可见文本走 l10n（ARB）；日期/数字/货币按 locale 格式化。
- 不在 Dart 中缓存/打印密钥；敏感输入框关闭自动纠错/剪贴板建议（按平台能力）。
- UI 必须处理加载、空状态、错误、取消、离线/重连、后台恢复等状态；长列表/流式渲染注意性能。

### 4.3 数据库

- 迁移文件放在 `storage/migrations/`（或等价约定位置），命名有序、只追加。
- 查询使用参数绑定，禁止拼接 SQL；为常用查询建立索引并验证查询计划（必要时）。
- 写操作使用事务；并发写入处理 SQLite busy/locked 重试策略。

### 4.4 FFI

- 任何 FFI 变更先阅读并同步 [docs/spec/ffi-contract.md](./docs/spec/ffi-contract.md) 与 [docs/spec/error-model.md](./docs/spec/error-model.md)；命令、事件、DTO、错误码、动作与详情键的增删改遵循其中的版本与命名规则。
- 命令面保持类型化、可版本化；初始化必须做契约握手（semver，同 major 向后兼容）；错误映射为稳定错误码 + 分类 + 可重试标记 + 类型化建议动作 + 白名单脱敏详情，不在 Dart 用字符串匹配错误码。
- 流式事件使用 FRB stream；支持按 `run_id`/`operation_id` 订阅与 `seq` 重放、`after_seq` 续订；delta 合批（16–33ms）、有界队列、溢出以 `stream.lagged` 关闭并可重放；取消用 `CancellationToken`。
- 密钥/令牌只进不出；DTO 不返回明文或 `secret_ref`；只返回 `has_secret`/掩码/状态；错误、日志、诊断不含密钥、原始上游响应体、完整 URL、用户内容。
- FFI 层不做网络/存储逻辑；只做参数校验、调用编排、DTO/事件/错误映射与脱敏清洗；禁止 panic 穿越 FFI。

### 4.5 UI 与设计规范

- 任何 UI 任务开始前必须阅读 [DESIGN.md](./DESIGN.md) 与 [docs/design/screens-and-flows.md](./docs/design/screens-and-flows.md)；页面结构、导航、流程与状态遵循后者，颜色、字体、字号、间距、圆角、边框、动效、图标与组件状态一律使用 `DESIGN.md` 的 token，不在页面中硬编码魔法数。
- 视觉方向固定为 **深色 / 科技感 / 高信息密度**：v1 仅深色主题（token 预留浅色扩展）；`#010102` 画布 + surface 阶梯 + 1px hairline；`primary` 只作填充/非文本图形，深色表面上的文本/图标用 `primary-text`，交互控件边界用 `border-control`；指标/模型 ID 用等宽字体与 tabular figures；避免渐变、发光、玻璃拟态和投影堆叠。
- 动效遵循 `DESIGN.md` §10：使用 `PolyRouteMotion` token，实现共享元素、数字滚动、stagger 等科技感动效，同时处理系统"减弱动效"与低端设备性能；禁止无限装饰动画与页面内魔法时长。
- 图标只用 Lucide 线性图标（供应商 Logo 除外）；数据可视化遵循 §11 紧凑仪表盘规则；首发文案为简体中文 + English，全部走 ARB，错误文案遵循"发生了什么 + 可以做什么"，术语与按钮文案按 §13。
- 无障碍遵循 §14（WCAG 2.2 AA 基础无障碍）：文本对比度、200% 系统字号不裁切、屏幕阅读器语义/焦点、状态不只靠颜色、图表摘要与数据表、减弱动效。
- Flutter 中通过 `ColorScheme`、`TextTheme` 与 `ThemeExtension`（如 `PolyRouteTokens`、`PolyRouteMotion`）落地 token；新增/修改 token 先改 `DESIGN.md`，再改 theme，再写页面。
- 每个页面/组件必须覆盖加载、空、错误、禁用、流式/取消；涉及账号/路由/审批时补齐冷却、配额阈值、等待审批、已中断等状态。
- 不得直接使用 Linear 或 magpie 的 Logo、专有字体文件、截图或品牌素材；字体使用 OFL 许可的替代（Inter / JetBrains Mono），并在脚手架时记录许可。

## 5. 测试要求

任何功能变更必须包含相应测试；默认测试不访问真实外网、不使用真实凭据。

- **协议适配**：金样本覆盖 OpenAI Chat/Responses、Anthropic Messages、Gemini 的请求/响应/SSE；包含工具调用增量、reasoning、usage、错误、跨 chunk 多字节字符、中断流；解析→canonical→编码往返测试。
- **供应商/路由**：mock HTTP server；假时钟/假随机/假配额；覆盖 429/5xx/超时/鉴权失败/刷新、故障转移（仅首个可见 delta 前）、粘性、冷却、配额阈值与路由组嵌套。
- **存储/安全**：迁移升级、备份加解密往返、magpie 备份兼容向量（在格式确认后）、脱敏/日志泄漏扫描、token 刷新并发单飞。
- **Agent/MCP**：脚本化模型响应驱动循环；mock MCP Server 覆盖 Streamable HTTP、OAuth、审批、取消、超时、超大响应、SSRF/prompt injection 用例。
- **Flutter**：widget test 覆盖流式渲染、审批弹窗、错误/空状态、供应商与路由表单；关键路径在模拟器/真机验证安全存储、OAuth 返回与前后台切换。
- **兼容性契约测试**：对真实远程 magpie 的测试必须 opt-in（环境变量配置地址/Key），不在默认 CI 运行；测试结束清理状态。

## 6. 常用命令（脚手架落地后生效）

M1 完成后，以下应作为标准入口（实际脚本名以届时仓库配置为准，并在本文件更新）：

```sh
# Rust
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# Flutter
cd app
flutter analyze
flutter test

# FRB 代码生成（示例，按最终配置为准）
flutter_rust_bridge_codegen generate
```

在 M0 阶段尚无代码时，不要声称上述命令已通过。

## 7. 变更流程与完成标准（Definition of Done）

- [ ] 需求/行为变化已同步更新 `README.md`、`README.zh-CN.md` 与 `docs/`（协议、兼容性、数据模型变更必须更新对应文档）。
- [ ] 重大架构选择新增或更新 `docs/adr/NNNN-*.md`。
- [ ] 新增/修改行为有单元/集成/契约测试，且默认测试离线可跑。
- [ ] 格式化、lint、测试全部通过（或在交付说明中明确未运行项与原因）。
- [ ] 安全自查：无密钥泄漏、无敏感日志、SSRF/审批/权限边界未被绕过、取消与生命周期路径已处理。
- [ ] 数据库变更包含前向迁移与升级测试；不修改历史迁移。
- [ ] 生成文件（FRB 等）与源码一致，不手改生成文件。
- [ ] UI 变更遵循 `DESIGN.md` 与 `docs/design/screens-and-flows.md`（仅使用 token、覆盖必需状态、满足对比度与 200% 字号、处理减弱动效、文案走 ARB、通过移动端触控/安全区检查），新增 token 已先更新 `DESIGN.md`。
- [ ] 提交信息符合第 8 节"提交规范"；脚手架落地后以 [commitlint.config.mjs](./commitlint.config.mjs) 为准，不得使用 `--no-verify` 绕过提交检查。
- [ ] 不提交无关改动、构建产物、真实密钥或本地配置。

## 8. 提交规范

提交格式以 [commitlint.config.mjs](./commitlint.config.mjs) 为准；已通过 Husky 接入 `.husky/commit-msg`（`npm install` 后生效），不得使用 `--no-verify` 绕过。格式：

```
<type>(<scope>): <subject>
```

- `scope` 可选；`type` 必须小写，仅允许：`feat`、`fix`、`docs`、`style`、`refactor`、`perf`、`test`、`build`、`ci`、`chore`、`revert`。
- 摘要（subject）可使用中文或英文，**精炼概括核心变更**：一句话、动词开头、不超过 50 字符（commitlint 强制校验），且不以句号结尾。
- 一个提交只做一件事；禁止空泛标题（如"更新代码""update code"），避免"相关""一些""进行"等冗余词。
- 提交正文（如有）可使用中文或英文，仅在需要说明**动机（why）、关键取舍、影响范围或破坏性变更**时填写；用 1–3 条短句/要点即可，不重复摘要标题、不逐文件罗列改动、不粘贴大段日志或代码。无必要说明时省略正文。
- 提交头（header）最长 100 字符；正文每行最长 120 字符（正文与提交头之间空一行）。
- 常用 scope（小写 kebab-case）：`core`、`protocol`、`provider`、`routing`、`agent`、`mcp`、`storage`、`masking`、`sync`、`ffi`、`cli`、`app`、`ui`、`auth`、`accounts`、`chat`、`settings`、`usage`、`android`、`ios`、`build`、`ci`、`docs`、`deps`、`release`。
- 合法示例：`feat(provider): 新增远程 magpie 供应商接入`、`fix(protocol): 修复 SSE 跨分片 UTF-8 解析`、`feat(provider): add remote magpie provider`、`docs: 补充移动端订阅账号可行性说明`。
- 非法/不合格示例：`更新代码`、`update code`、`fix bug`、`Feature: Add admin`、`feat(provider): 新增功能.`、`feat(ui): 优化了一下设置页面的一些相关交互逻辑使其更加流畅自然`（冗长）。
- 涉及破坏性变更时使用 `!`（如 `feat(protocol)!: ...`）并在正文说明 `BREAKING CHANGE:`。

## 9. 常见陷阱

- **SSE**：`data:` 多行、CRLF、注释行、UTF-8 跨 chunk 截断、尾包 usage、`[DONE]`、流中断；不要假设每个 chunk 是完整 JSON。
- **工具调用**：参数是增量拼接的 JSON 片段；需处理多个并行 tool call、空参数、无效 JSON、取消后残留。
- **重试**：已有可见文本/工具执行后不要自动切换账号重放，避免重复输出或副作用重复执行。
- **OAuth**：iOS 后台挂起可能导致 loopback 回调失败；token 刷新需单飞并原子写回；不要内嵌 WebView 收集密码。
- **平台差异**：iOS ATS/Keychain 可访问性、Android cleartext 配置与 Keystore、后台限制、通知权限；测试要在真机/模拟器分别验证。
- **Windows 本地构建**：非管理员且未开启 Developer Mode 时，Flutter 无法为插件创建符号链接；先运行 `pwsh -File tools/ensure_windows_plugin_junctions.ps1` 创建目录 junction。`flutter run` / F5 在依赖变化时会强制重建插件符号链接，因此建议开启 Windows Developer Mode，或在 `flutter pub get` 后重新运行该脚本。FRB 生成文件（`rust/crates/ffi/src/frb_generated.rs`、`app/lib/core/ffi/generated/`）不得手改；修改 FFI 后从 `app/` 运行 `flutter_rust_bridge_codegen generate`。
- **远程 magpie**：局域网需要其开启共享并配置 Gateway Key；明文 HTTP 必须显式授权；不要把 Key 发给其他主机；管理 API 权限最小化。
- **订阅适配**：不要用"看起来能用"的私有接口伪装官方支持；Claude 订阅只走远程 magpie；实验性适配器要可关闭。
- **金额/配额**：避免浮点累计；区分厂商报告值、缓存值与本地估算，并标注来源。

## 10. 待决事项（不要擅自拍板）

以下问题需产品/架构确认后再实现，相关任务中应先询问或记录到 ADR：

- 各订阅适配器的优先级、回调方式、合规/商店审核结论。
- magpie 备份格式兼容的版本范围与验证向量。
- iOS 后台长任务的产品策略（前台优先 vs 有限后台收尾）。
- 本地脱敏 NER 模型的选型与分发方式。
- 是否/何时提供可选的本地调试网关或 Android 前台网关能力。
