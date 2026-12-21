# PolyRoute Design System

> 方向：**深色 / 科技感 / 高信息密度**。以 [Linear 的 DESIGN.md](https://github.com/VoltAgent/awesome-design-md/tree/main/design-md/linear.app)（来自 VoltAgent/awesome-design-md，MIT）的表面阶梯、细线边框与单一强调色为基底，针对 PolyRoute 移动端（Flutter）和高密度仪表盘场景做了适配。
>
> PolyRoute 与 Linear 无隶属关系；本文只使用公开可见的设计 token 与风格语义，不使用 Linear 的 Logo、专有字体文件或品牌图片。

## 1. Visual Theme & Atmosphere

- **Near-black canvas + 表面阶梯**：以 `#010102` 为画布，靠 `surface-1` 到 `surface-4` 的轻微提亮与 1px hairline 划分层级，而不是依赖大阴影或模糊。
- **单一强调色**：Lavender Blue `#5e6ad2` 只用于主按钮、选中态、焦点环、链接强调和品牌标记；语义色只用于状态（成功、警告、错误、信息）。
- **信息密度优先**：手机首屏也要尽量展示关键信息：供应商状态、账号配额、当前路由、token/费用、工具调用进度。采用紧凑但可读的 4pt 网格，正文 13–14sp，辅助信息 11–12sp。
- **技术感来自排版与数据**：大量使用等宽字体展示 model id、key 掩码、token 数、延迟、费用、重置时间；数字统一使用 tabular figures。
- **克制的装饰**：不要渐变光晕、玻璃拟态、彩色大色块、悬浮霓虹或营销式超大标题。深度由表面提亮 + hairline + 内容密度体现。
- **状态可视化**：连接中、限流冷却、配额耗尽、会话粘性、fallback 等状态用小型 pill、点状指示灯、细进度条和短标签表达，避免大面积色块。

## 2. Color Palette & Roles

### Canvas & Surfaces

| Token | Value | Role |
| --- | --- | --- |
| `colors.canvas` | `#010102` | 应用主背景（带极淡蓝调，不用纯 `#000000`） |
| `colors.surface-1` | `#0f1011` | 卡片、列表面板、输入框背景 |
| `colors.surface-2` | `#141516` | 悬停/选中、次级面板、选中 pill |
| `colors.surface-3` | `#18191a` | 底部弹层、下拉菜单、浮层 |
| `colors.surface-4` | `#191a1b` | 最高层级浮层（很少用） |
| `colors.hairline` | `#23252a` | 1px 边框与分割线 |
| `colors.hairline-strong` | `#34343a` | 输入框聚焦、强调边框 |
| `colors.hairline-tertiary` | `#3e3e44` | 嵌套表面边框 |

### Text

| Token | Value | Role |
| --- | --- | --- |
| `colors.ink` | `#f7f8f8` | 标题、主要文本 |
| `colors.ink-muted` | `#d0d6e0` | 次级文本、当前选中项 |
| `colors.ink-subtle` | `#8a8f98` | 辅助说明、时间戳、元信息 |
| `colors.ink-tertiary` | `#62666d` | 禁用、占位符、脚注 |

### Brand & Semantic

| Token | Value | Role |
| --- | --- | --- |
| `colors.primary` | `#5e6ad2` | 主按钮、选中态、焦点环、链接强调 |
| `colors.primary-hover` | `#828fff` | 悬停/按下 |
| `colors.primary-focus` | `#5e69d1` | 焦点边框 |
| `colors.on-primary` | `#ffffff` | 强调色上的文字 |
| `colors.success` | `#27a644` | 连接正常、请求成功、配额充足 |
| `colors.warning` | `#d4a72c` | 配额偏高、冷却中、需注意 |
| `colors.error` | `#e5484d` | 请求失败、鉴权失败、余额不足 |
| `colors.info` | `#57c1ff` | 提示、可点击信息、远程 magpie 标识 |
| `colors.overlay` | `rgba(0,0,0,0.64)` | 模态/底部弹层遮罩 |

强调色预算：一个屏幕内 `primary` 只出现在 1 个主操作、当前选中项和焦点环；语义色只出现在对应状态元素上。

## 3. Typography

字体替代：Linear 专有字体不随仓库分发；PolyRoute 使用 **Inter**（正文/标题）与 **JetBrains Mono**（模型 ID、密钥掩码、token/费用/延迟、代码），二者均为 OFL 许可，在 M1 时随包或按需下载锁定版本。

| Token | Size / Line | Weight | Tracking | Use |
| --- | --- | --- | --- | --- |
| `typography.screen-title` | 20 / 1.2 | 600 | -0.3 | 页面主标题 |
| `typography.section-title` | 16 / 1.25 | 600 | -0.2 | 卡片/分组标题 |
| `typography.row-title` | 14 / 1.35 | 500 | 0 | 列表主文本、供应商名 |
| `typography.body` | 13 / 1.5 | 400 | 0 | 正文、消息 |
| `typography.body-sm` | 12 / 1.45 | 400 | 0 | 辅助说明、表格内容 |
| `typography.caption` | 11 / 1.35 | 400 | 0 | 时间戳、元信息、状态 |
| `typography.eyebrow` | 10 / 1.3 | 600 | +0.6 (uppercase) | 分组标签、指标名 |
| `typography.button` | 14 / 1.2 | 500 | 0 | 按钮文字 |
| `typography.mono` | 12 / 1.45 | 400 | 0 | model id、key 掩码、token、费用、延迟 |

规则：

- 数字指标使用 `fontFeatures: [tnum]`（tabular figures）；模型 ID 和密钥掩码用等宽字体。
- 不要用全大写长句；eyebrow 仅用于 1–3 个词的短标签。
- 移动端正文不小于 12sp，可点击文本不小于 13sp；标题负字距只在大字号（20sp+）使用。

## 4. Components

通用：卡片/列表/输入框背景 `surface-1`，1px `hairline` 边框，圆角 `8px`（卡片 `12px`）；最小触控区域 44×44pt；不依赖阴影表达层级。

### Status Badge 状态徽章
- 背景 `surface-2`，文字 `ink-muted`，圆角 pill，padding `2px 8px`，`typography.caption`。
- 语义状态仅在左侧加 6px 圆点或改为对应语义色文字；不要把整个徽章铺满高饱和色。

### Provider / Account Row 供应商与账号行
- 高度 56–64px；左侧 28px 图标/首字母块（`surface-2`，`rounded.md`），中间主标题（`row-title`）+ 副标题（`body-sm`，`ink-subtle`，可显示 base URL、账号标签、最近错误），右侧状态徽章 + 1 个指标（延迟/配额%，等宽）。
- 配额：细 3px 轨道（`hairline`）+ 语义色填充；>90% 警告色，>98% 错误色；下方显示重置时间（等宽、`caption`）。
- 禁用/冷却：整行文字降为 `ink-tertiary`，状态徽章显示"冷却中 · 02:14"倒计时。

### Metric Card 指标卡
- `surface-1` + hairline，圆角 12px，padding 12–16px；`eyebrow` 标签（如 INPUT / OUTPUT / COST / CACHE HIT），下方 20–24px 等宽或 600 字重数值，右下角小趋势箭头/百分比（`caption`）。
- 2 列网格为主，平板可 3–4 列；同一页面最多 1 个主指标卡（带 `primary` 细边或高亮，慎用）。
- 数字单位（tokens/¥/$/ms）用 `ink-subtle` 小字紧随数值，不与数值同字号。

### Routing Group Card 路由组卡片
- 顶部：组名（`section-title`）+ 模式 chip（`order` / `rotate` / `usage` / `smart` / `pace` / `weight` / `fast`，`surface-2` 背景、`ink-muted` 文本、等宽小字）+ 启用开关。
- 中部：成员列表，每行显示 `provider/model#account`（`mono`）、权重/优先级、当前首选项高亮（左侧 2px `primary` 竖线或 `surface-2` 背景）。
- 底部：stays 标签、最近一次路由决策摘要（"上次：跳过 1 个冷却账号 → 使用 kimi-code"），用 `caption` + `ink-subtle`。
- 路由追踪页可用纵向时间线，每步最多两行文字；被排除候选以删除线/禁用色展示并给出原因。

### Chat / Agent Surface 对话界面
- 消息区背景 `canvas`；用户消息用 `surface-2` 气泡（圆角 12px，右下角收窄），助手消息直接排布在画布上、不用气泡，最大化信息展示空间。
- 助手消息头部显示模型标识（`mono` 11px，`ink-subtle`，如 `deepseek/deepseek-v4-pro`）与路由/费用微信息；推理内容默认折叠为 1 行摘要（"思考 · 12s"），可展开为 `surface-1` 面板。
- 工具调用采用紧凑时间线行：图标 + 工具名（`mono`）+ 参数摘要（单行省略）+ 状态（运行中动画点 / 成功 ✓ / 失败 ✗ / 等待审批）；展开后显示参数与结果预览，长输出折叠。
- 输入区：底部固定 `surface-1` 容器，圆角 12px，1px hairline；左侧附件按钮，右侧发送/停止按钮（流式中显示停止）；多行自适应最多 6 行；模型/路由组选择器位于输入框上方或左上，以 `mono` 显示当前 `provider/model`。
- 流式光标：2px `primary` 竖线或 6px 圆点，不做花哨动画；取消后保留部分内容并显示"已停止"。

### Approval Sheet 工具审批弹层
- `surface-3` 底部弹层，顶部 16px 圆角；标题（工具名、来源 MCP Server 徽章）、参数摘要（代码/JSON 用 `mono` 12px，最多 6 行可滚动）、风险提示。
- 操作：主按钮"允许一次"（`primary`）、次按钮"始终允许该工具"（`surface-1` hairline）、文字按钮"拒绝"（`error` 文本）。
- 明确显示绑定到具体 `tool_call_id` 的工具名与参数；不可通过点击遮罩误批准。

### Inputs & Forms 输入框
- 背景 `surface-1`，文本 `ink`，占位符 `ink-tertiary`，圆角 8px，padding 10px 12px；聚焦 2px `primary-focus`（50% 透明外环）。
- 错误状态：`error` 1px 边框 + 下方 11px 错误文本；key 输入默认掩码显示、带显隐切换，禁用系统自动纠错/剪贴板建议。
- 表单项间距 12px，分组标题用 `eyebrow`；不要在移动端使用多列复杂表单。

### Bottom Navigation 底部导航
- 背景 `surface-1`，顶部 1px hairline；选中图标与标签 `primary`，未选中 `ink-subtle`；高度遵循平台安全区。
- 最多 5 个一级入口；"更多"里的设置项分 grouped list。

### Buttons
- Primary：`primary` 背景、`on-primary` 文本、8px 圆角、高 44px；一个屏幕一个主操作。
- Secondary：`surface-1` 背景 + hairline；Tertiary：纯文本、`ink-muted`；Destructive：`error` 文本/边框，不铺满红色。
- 列表滑动操作仅在确认后显示；危险操作需二次确认并使用明确动词（"删除供应商"而非"确定"）。

## 5. Layout & Density

- 基础单位 4pt；间距 token：`4 / 8 / 12 / 16 / 24 / 32 / 48`。
- 手机页面水平 padding 16px；紧凑列表 12px；卡片内 padding 12–16px；卡片间距 8–12px。
- 高密度列表行高 52–64px；触控目标最小 44×44pt；紧凑徽章不可作为唯一触控目标。
- 顶部栏保持 44–56px，滚动时可用 `surface-1` 实底 + 底部 hairline；不使用大面积模糊玻璃。
- 信息优先级：首屏优先展示当前路由/模型、剩余配额、进行中的 Agent 状态、异常账号；统计详情放第二层页面。
- 每个卡片只表达一个主题；标题 + 最多 3 行核心信息 + 1 个主要操作；详细信息通过展开/详情页呈现。

## 6. Elevation & Depth

| Level | Treatment | Use |
| --- | --- | --- |
| 0 | `canvas`，无边框 | 页面背景、正文 |
| 1 | `surface-1` + 1px `hairline` | 卡片、列表块、输入框 |
| 2 | `surface-2` + `hairline` | 选中、悬停、嵌套卡片、chip |
| 3 | `surface-3` + 顶部圆角 | BottomSheet、菜单、浮层 |
| 4 | `surface-4` / 2px `primary-focus` 50% | 极少使用；仅焦点/关键浮层 |

- 不使用投影作为主要层级手段；仅 BottomSheet/浮层可叠加极淡黑色遮罩。
- 不使用玻璃拟态、彩色光晕、霓虹边框、渐变按钮；如需强调，用细边框或 `primary` 小面积标记。

## 7. Do's and Don'ts

### Do
- 用 `canvas → surface-1 → surface-2` 的表面阶梯表达层级，避免跳过层级。
- 保持单一强调色 `#5e6ad2`，语义色只表达对应状态。
- 指标优先用等宽数字 + 短标签 + 趋势，信息紧凑但不拥挤。
- 每个屏幕给用户明确的"当前在用什么模型/路由、花了多少、是否正常"的反馈。
- 为加载、空、错误、冷却、离线、流式、取消、审批等状态设计紧凑的组件状态。
- 适配移动端安全区、44pt 触控、BottomSheet 和软键盘。

### Don't
- 不要用纯 `#000000` 画布、紫色/蓝色渐变背景或霓虹发光边框。
- 不要在卡片内堆叠超过 3 种强调色；不要让 `primary` 铺满大面积背景。
- 不要用超大营销标题挤占数据首屏；移动端标题不超过 24sp。
- 不要使用玻璃拟态、模糊卡片、投影堆叠、圆角 999px 的大卡片。
- 不要在 Flutter 里硬编码颜色/字号/间距；所有值从 tokens/ThemeExtension 读取。
- 不要直接使用 Linear 的 Logo、专有字体文件或品牌素材；需要品牌替代物时使用 PolyRoute 自己的图形。

## 8. Responsive Behavior

| Breakpoint | Width | Behavior |
| --- | --- | --- |
| Compact | < 600dp | 单列；Bottom Navigation；卡片 2 列指标；BottomSheet 交互 |
| Medium | 600–839dp | 内容居中最大 720dp；可视情况使用 Navigation Rail；指标 3 列 |
| Expanded | ≥ 840dp | 平板/折叠屏双栏：左侧会话/列表，右侧详情/对话；导航 Rail；指标 4 列 |

- 触控目标 ≥ 44×44pt；紧凑表格/日志行至少 44pt 可点击区域。
- 横屏时输入区不遮挡内容，软键盘弹出时聊天列表保持底部对齐。
- 长 model id / base URL 用中间省略或尾省略，并支持点击复制；数值列右对齐。
- 文本放大（系统字号 ≥ 1.3x）时列表行高自适应，不裁切状态徽章；图表可横向滚动。

## 9. Agent Prompt Guide

实现任何 UI 前：

1. 先阅读本文件与 `AGENTS.md`；在 `app/lib/core/theme/` 建立 token 映射（颜色、字体、间距、圆角、语义色、状态样式），不要逐页写魔法数。
2. 遵循 Flutter 主题分层：`ColorScheme` 映射基础语义色，`ThemeData.textTheme` 映射排版权重，其余设计 token 放 `ThemeExtension`（如 `PolyRouteTokens`）。
3. 组件按状态完整实现：default / pressed / focused / selected / disabled / loading / error / empty / streaming / cancelled / waiting-approval / cooling-down。
4. 信息密度按本文件 §5；新建页面先列出"首屏必须展示的 3 个关键指标/状态"，再决定卡片布局。
5. 完成后自查：
   - 是否只使用 token 中的颜色/字号/间距/圆角？
   - 是否保持单一 `primary` 强调色预算？
   - 是否所有触控目标 ≥ 44pt，并处理安全区与软键盘？
   - 是否覆盖加载、空、错误、取消、冷却与审批状态？
   - 是否避免渐变、发光、玻璃拟态和品牌素材复制？
6. 如果新增 token 或组件变体，先更新本文件，再更新 Flutter theme，再写页面。

常用提示词：

> Read `DESIGN.md` and implement the provider list screen in Flutter using the existing `PolyRouteTokens` theme extension. Dark `#010102` canvas, `surface-1` cards with 1px hairline borders, Inter text and JetBrains Mono for model IDs and metrics, single lavender accent, dense account rows with quota bars and status badges. Cover loading, empty, error, cooldown and disabled states. Do not hardcode colors or sizes.
