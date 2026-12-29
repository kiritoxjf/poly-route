# PolyRoute Design System

> 方向：**深色 / 科技感 / 高信息密度**。以 [Linear 的 DESIGN.md](https://github.com/VoltAgent/awesome-design-md/tree/main/design-md/linear.app)（来自 VoltAgent/awesome-design-md，MIT）的表面阶梯、细线边框与单一强调色为基底，针对 PolyRoute 移动端（Flutter）和高密度仪表盘场景做了适配。
>
> PolyRoute 与 Linear 无隶属关系；本文只使用公开可见的设计 token 与风格语义，不使用 Linear 的 Logo、专有字体文件或品牌图片。
>
> 交互与页面流程见 [docs/design/screens-and-flows.md](docs/design/screens-and-flows.md)。

## 1. Visual Theme & Atmosphere

- **Near-black canvas + 表面阶梯**：以 `#010102` 为画布，靠 `surface-1` 到 `surface-4` 的轻微提亮与 1px hairline 划分层级，而不是依赖大阴影或模糊。
- **v1 仅深色**：不做浅色主题或主题切换；所有 token 使用语义命名，为未来浅色主题预留映射（见 §9）。
- **单一强调色**：Lavender Blue `#5e6ad2` 用于主按钮背景、选中指示、图表主序列；深色表面上的强调文本、链接和选中图标使用更亮的 `primary-text #828fff`。语义色只用于状态（成功、警告、错误、信息）。
- **信息密度优先**：手机首屏也要尽量展示关键信息：供应商状态、账号配额、当前路由、token/费用、工具调用进度。默认紧凑密度（可在设置切到标准），4pt 网格，正文 13–14sp，辅助信息 11–12sp。
- **技术感来自排版、数据与精确动效**：大量使用等宽字体展示 model id、key 掩码、token 数、延迟、费用、重置时间；数字统一使用 tabular figures；关键转场有共享元素、数字滚动与状态过渡，但始终服从内容与性能（见 §10）。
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
| `colors.nav-surface` | `rgba(20,21,22,0.80)` | 悬浮底部导航栏半透明背景（唯一允许的背景模糊层） |
| `colors.nav-border` | `rgba(247,248,248,0.18)` | 悬浮底部导航栏 1px 边框 |
| `colors.hairline` | `#23252a` | 1px 装饰性边框与分割线（卡片、分隔） |
| `colors.hairline-strong` | `#34343a` | 强调边框、嵌套表面分隔、图表基线 |
| `colors.hairline-tertiary` | `#3e3e44` | 嵌套表面边框 |
| `colors.border-control` | `#62666d` | 交互控件边界（输入框、次级按钮、复选框、开关轨道），满足 3:1 非文本对比 |

### Text

| Token | Value | Role |
| --- | --- | --- |
| `colors.ink` | `#f7f8f8` | 标题、主要文本 |
| `colors.ink-muted` | `#d0d6e0` | 次级文本、当前选中项 |
| `colors.ink-subtle` | `#8a8f98` | 辅助说明、时间戳、元信息、占位符、冷却/待处理状态 |
| `colors.ink-tertiary` | `#62666d` | 仅禁用文本与非必要装饰；不用于占位符、说明或需要阅读的状态 |

### Brand & Semantic

| Token | Value | Role |
| --- | --- | --- |
| `colors.primary` | `#5e6ad2` | 主按钮背景、非文本选中指示、图表主序列、焦点环相关装饰 |
| `colors.primary-text` | `#828fff` | 深色表面上的链接、选中标签/图标、强调文本（AA 对比） |
| `colors.primary-hover` | `#828fff` | 悬停/按下 |
| `colors.primary-focus` | `#5e69d1` | 焦点边框（非文本 3:1） |
| `colors.on-primary` | `#ffffff` | 强调色上的文字（对 `primary` 4.70:1） |
| `colors.success` | `#27a644` | 连接正常、请求成功、配额充足 |
| `colors.warning` | `#d4a72c` | 配额偏高、冷却中、需注意 |
| `colors.error` | `#e84c51` | 请求失败、鉴权失败、余额不足 |
| `colors.info` | `#57c1ff` | 提示、可点击信息、远程 magpie 标识 |
| `colors.overlay` | `rgba(0,0,0,0.64)` | 模态/底部弹层遮罩 |

规则：

- 强调色预算：一个屏幕内 `primary` / `primary-text` 只出现在 1 个主操作、当前选中项和焦点环；语义色只出现在对应状态元素上。
- `primary #5e6ad2` 不直接用作深色表面上的小号文本（对 `canvas` 仅 4.44:1，对 `surface-2` 3.71:1）；文本与图标改用 `primary-text #828fff`。
- 完整对比度核对见 §9；修改任何 token 值后必须重新验证。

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
- 所有字号为逻辑 sp，跟随系统文字缩放；必须支持到 200%（见 §14），不得用固定高度容器裁切文本。
- 系统字号 ≥ 1.5x 时自动放宽为"标准"布局密度（不改变用户在设置里的偏好），详见 §5、§8。

## 4. Components

通用：卡片/列表背景 `surface-1`，1px `hairline` 边框，圆角 `8px`（卡片 `12px`）；**交互控件**（输入框、次级按钮、复选/开关）边界用 `border-control`；最小触控区域 44×44pt；不依赖阴影表达层级。

### Status Badge 状态徽章
- 背景 `surface-2`，文字 `ink-muted`，圆角 pill，padding `2px 8px`，`typography.caption`。
- 语义状态仅在左侧加 6px 圆点或改为对应语义色文字（`success`/`warning`/`error`/`info`，均满足 AA 文本对比）；不要把整个徽章铺满高饱和色，也不能只靠颜色区分状态，需带文字。

### Provider / Account Row 供应商与账号行
- 高度 56–64px（标准密度 64–80px）；左侧 28px 图标/首字母块（`surface-2`，`rounded.md`），中间主标题（`row-title`）+ 副标题（`body-sm`，`ink-subtle`，可显示 base URL、账号标签、最近错误），右侧状态徽章 + 1 个指标（延迟/配额%，等宽）。
- 配额：细 3px 轨道（`hairline`）+ 语义色填充；≥90% 警告色，≥98% 错误色；下方显示重置时间（等宽、`caption`）。
- 已停用行可用 `ink-tertiary`；冷却中的倒计时与状态是需要阅读的信息，使用 `ink-subtle` + `warning` 状态徽章，不降为禁用色。

### Metric Card 指标卡
- `surface-1` + hairline，圆角 12px，padding 12–16px；`eyebrow` 标签（如 INPUT / OUTPUT / COST / CACHE HIT），下方 20–24px 等宽或 600 字重数值，右下角小趋势箭头/百分比（`caption`）。
- 2 列网格为主，平板可 3–4 列；同一页面最多 1 个主指标卡（带 `primary` 细边或高亮，慎用）。
- 数字单位（tokens/¥/$/ms）用 `ink-subtle` 小字紧随数值，不与数值同字号。
- 数值首次出现或时间范围切换时可用 320ms 数字滚动（见 §10）；流式实时更新只做 120ms 内补间，不持续跳动。

### Routing Group Card 路由组卡片
- 顶部：组名（`section-title`）+ 模式 chip（`order` / `rotate` / `usage` / `smart` / `pace` / `weight` / `fast`，`surface-2` 背景、`ink-muted` 文本、等宽小字）+ 启用开关。
- 中部：成员列表，每行显示 `provider/model#account`（`mono`）、权重/优先级、当前首选项高亮（左侧 2px `primary` 竖线或 `surface-2` 背景）。
- 底部：stays 标签、最近一次路由决策摘要（"上次：跳过 1 个冷却账号 → 使用 kimi-code"），用 `caption` + `ink-subtle`。
- 路由追踪页可用纵向时间线，每步最多两行文字；被排除候选以删除线/禁用色展示并给出原因（原因必须有文字，不只靠颜色）。

### Chat / Agent Surface 对话界面
- 消息区背景 `canvas`；用户消息使用 `surface-2` 气泡，靠右并按内容收缩（超长时换行占用可用宽度），
  圆角 12px、右下角收窄为 `radii.control`，不使用边框，也不显示“你”/“You”。
  气泡下方右对齐显示发送时间（`caption`、`ink-subtle`）：当天只显示本地时分，昨天显示“昨天 HH:mm”，更早显示日期与时分。
  助手消息直接排布在画布上，不使用气泡、背景或边框，最大化信息展示空间。
- 助手消息按 GitHub Flavored Markdown 渲染（标题、粗体/斜体/删除线、行内代码、列表、引用、表格、链接、围栏代码块）；外部链接仅允许 `http/https/mailto` 并交给系统浏览器。代码块使用 `canvas` 背景 + 1px `hairline` 边框、等宽 12px 字体、语言标签与 44px 触控高度的复制按钮，长代码横向滚动；正在流式更新的消息只重新解析自身，其余消息保持缓存。
- 助手消息下方显示本次实际模型（短名，`模型名·供应商名`）、耗时与上游回报的输入/输出 token；使用 `mono` 11px、`ink-subtle`，以 ` · ` 分隔。上游未回报的 token 不展示，不估算。发生故障转移后显示"已切换"小徽标，可点按查看路由决策摘要。推理内容默认折叠为 1 行摘要（"思考 · 12s"），可展开为 `surface-1` 面板。
- 工具调用采用紧凑时间线行：图标 + 工具名（`mono`）+ 参数摘要（单行省略）+ 状态（运行中动画点 / 成功 ✓ / 失败 ✗ / 等待审批）；展开后显示参数与结果预览，长输出折叠。
- 输入区：参考 OpenCode 的输入栏结构，固定在主内容底部、底部导航上方；单个 `surface-1` 圆角 12px 容器，未聚焦 1px `border-control`，聚焦 2px `primary-focus`。上半部分为无边框多行输入框（1–6 行自适应），下半部分为内联工具行：左侧为无边框、无填充的模型选择与思考程度文本触发器（`mono`，仅文字 + 下箭头，最小触控高度 40），右侧发送按钮为与模型字号协调的 32px 圆形（保留 44px 触控区）：`primary` 填充、16px `on-primary` 箭头，禁用时使用 `surface-2` / `ink-subtle`；流式中显示 16px 紧凑进度指示。事务性选择弹窗使用 `surface-2` + 1px `border-control`、无投影，锚定在触发器下方并保留 4px 间距；空间不足时翻到上方，不得覆盖当前已选触发器。附件按钮在具备附件能力后放入同一工具行左侧。
- 流式光标：2px `primary` 竖线或 6px 圆点，1.2s 缓慢呼吸（透明度 1→0.35）；不做花哨动画。取消后保留部分内容并显示"已停止"；中断恢复显示"已中断"与"继续/重试"。
- 滚动跟随：用户停留在底部（距末尾 ≤48px）时，流式内容增长、Markdown 重排、发送消息与视口变化自动保持最新内容在底部；加载历史或发送时定位到底部。用户上滑离开底部后暂停自动滚动，不强制拉回；滚回底部（进入阈值）后恢复跟随。跟随在帧后合并执行直接定位，避免流式期间叠加动画。

### Approval Sheet 工具审批弹层
- `surface-3` 底部弹层，顶部 16px 圆角；标题（工具名、来源 MCP Server 徽章）、参数摘要（代码/JSON 用 `mono` 12px，最多 6 行可滚动）、风险提示（只读 / 有副作用 / 破坏性）。
- 操作：主按钮"允许一次"（`primary`）、次按钮"始终允许该工具"（`surface-1` + `border-control`）、文字按钮"拒绝"（`error` 文本）。
- 明确显示绑定到具体 `tool_call_id` 的工具名与参数；点击遮罩不可关闭/批准；下滑或返回键关闭 = 拒绝；超时不会自动批准。

### Inputs & Forms 输入框
- 背景 `surface-1`，文本 `ink`，占位符 `ink-subtle`，圆角 8px，padding 10px 12px；默认 1px `border-control`；聚焦 2px `primary-focus` 实线环（可叠加非必要的淡外晕）。
- 错误状态：`error` 1px 边框 + 下方 11px `error` 错误文本（满足对比）；key 输入默认掩码显示、带显隐切换，禁用系统自动纠错/剪贴板建议。
- 表单项间距 12px，分组标题用 `eyebrow`；不要在移动端使用多列复杂表单；大字号时标签与输入框纵向堆叠。

### Bottom Navigation 底部导航
- 形态：**悬浮圆角胶囊**，水平内缩 16px、距底部安全区 12px，最大宽度 440px；圆角 `radii.pill`，背景 `colors.nav-surface` + 18px 背景模糊，1px `colors.nav-border`；不铺满全宽，不使用投影。
- 选中态：图标由 32px 圆形气泡包裹，图标 20px、气泡填充 `colors.primary`、图标 `colors.on-primary`；标签 `primary-text` 且字重 600。未选中图标与标签 `ink-subtle`；不带气泡。
- 主内容与底部导航分为两个独立区域：导航栏占据底部布局空间，主内容不延伸到胶囊或导航栏下方，也不使用 `Scaffold.extendBody`。导航区域使用 `canvas` 背景并以顶部 1px `hairline` 分隔；胶囊距分隔线 8px、水平内缩 16px、距底部安全区 12px。
- 最多 5 个一级入口均匀分布，标签始终显示（不可仅图标）；系统字号放大时允许标签最多 2 行并增高胶囊，不裁切文字；触控目标保持 ≥ 44×44pt。
- 半透明模糊仅用于此悬浮导航胶囊，不扩散到卡片、顶部栏或弹层。
- "更多"里的设置项分 grouped list。

### Buttons
- Primary：`primary` 背景、`on-primary` 文本、8px 圆角、高 44px；一个屏幕一个主操作；大字号时高度自适应、可换行。
- Secondary：`surface-1` 背景 + `border-control`；Tertiary：纯文本、`ink-muted`；Destructive：`error` 文本/边框，不铺满红色。
- 禁用态可用 `ink-tertiary`，但禁用原因若影响理解需在附近用可读文本说明。
- 列表滑动操作仅在确认后显示；危险操作需二次确认并使用明确动词（"删除供应商"而非"确定"）。

## 5. Layout & Density

- 基础单位 4pt；间距 token：`4 / 8 / 12 / 16 / 24 / 32 / 48`。
- **默认紧凑密度**；设置 → 外观提供"紧凑 / 标准"切换，标准密度只增大间距与行高，不改变信息结构。
  - 紧凑：页面水平 padding 16px；列表行高 52–64px；卡片内 padding 12–16px；卡片间距 8–12px；分组间距 16px。
  - 标准：页面水平 padding 16px；列表行高 64–80px；卡片内 padding 16px；卡片间距 12–16px；分组间距 24px。
- 触控目标最小 44×44pt（主操作建议 48pt 高）；紧凑徽章不可作为唯一触控目标。
- 系统字号 ≥ 1.5x 时自动采用标准间距、允许列表行与按钮增高、内联选择器换行；不裁切内容（见 §14）。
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
| 4 | `surface-4` / 2px `primary-focus` 实线 | 极少使用；仅焦点/关键浮层 |

- 不使用投影作为主要层级手段；仅 BottomSheet/浮层可叠加极淡黑色遮罩，悬浮底部导航胶囊不使用投影。
- 不使用玻璃拟态、彩色光晕、霓虹边框、渐变按钮；如需强调，用细边框或 `primary` 小面积标记。唯一例外是悬浮底部导航胶囊的半透明背景模糊。

## 7. Do's and Don'ts

### Do
- 用 `canvas → surface-1 → surface-2` 的表面阶梯表达层级，避免跳过层级。
- 区分 `primary`（填充/图形）与 `primary-text`（深色表面上的文本/图标），语义色只表达对应状态。
- 指标优先用等宽数字 + 短标签 + 趋势，信息紧凑但不拥挤；图表遵循 §11。
- 每个屏幕给用户明确的"当前在用什么模型/路由、花了多少、是否正常"的反馈。
- 为加载、空、错误、冷却、离线、流式、取消、审批、中断等状态设计紧凑的组件状态。
- 使用 §10 的动效 token、§12 的 Lucide 图标与 §13 的中英文案规范。
- 适配移动端安全区、44pt 触控、BottomSheet、软键盘、200% 字号与减弱动效。

### Don't
- 不要用纯 `#000000` 画布、紫色/蓝色渐变背景或霓虹发光边框。
- 不要在卡片内堆叠超过 3 种强调色；不要让 `primary` 铺满大面积背景；不要用 `primary` 写深色表面上的小号文本。
- 不要用超大营销标题挤占数据首屏；移动端标题不超过 24sp。
- 不要使用玻璃拟态、模糊卡片、投影堆叠、圆角 999px 的大卡片（悬浮底部导航胶囊除外）。
- 不要在 Flutter 里硬编码颜色/字号/间距/动画时长；所有值从 tokens/ThemeExtension 读取。
- 不要使用无限循环的装饰动画、视差、屏幕抖动或超过 3Hz 的闪烁；不要无视系统"减弱动效"。
- 不要用 emoji 当 UI 图标，不要混用多个图标家族。
- 不要在界面里硬编码文案；不要用裸错误码/堆栈作为主错误信息；破坏性确认不要用"确定"。
- 不要默认使用 3D 图表、饼图/环图或双 Y 轴；不要用红绿颜色作为唯一状态区分。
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
- 文本放大（系统字号 ≥ 1.5x）时采用标准间距、列表行高自适应、按钮/内联选择器换行，不裁切状态徽章；底部导航标签最多 2 行并增高。
- 200% 字号下表格/请求列表可切换为堆叠卡片；图表可横向滚动并提供数据表；BottomSheet 内容可整体滚动，底部操作区固定且按钮可换行。
- 英文文案允许比中文宽约 30%；不要给按钮/标签设死宽度。

## 9. Theme Strategy & Color Accessibility

### 主题策略
- **v1 仅提供深色主题**：`MaterialApp` 固定 `themeMode: ThemeMode.dark`，不提供浅色/跟随系统开关。
- 所有颜色通过语义 token（`ColorScheme` + `PolyRouteTokens`）访问，禁止在页面中直接写 hex；未来增加浅色主题时只新增 token 映射，不改组件语义。
- 系统栏：状态栏透明、浅色图标；系统导航栏使用 `canvas` 背景与浅色图标，与悬浮导航胶囊融为一体；启动屏背景 `canvas` + PolyRoute 标识，避免白屏闪烁。
- Material 3 的 `surfaceTintColor` 设为透明，避免默认紫色/elevation 染色破坏表面阶梯；所有 `Dialog`/`BottomSheet`/`Menu` 显式使用对应 `surface` token。

### 对比度要求（WCAG 2.2 AA）
- 正文/小号文本（< 18pt 常规或 < 14pt 粗体）≥ **4.5:1**；大号文本 ≥ **3:1**；UI 组件边界、焦点环、图标、图表线条 ≥ **3:1**。
- 禁用控件可豁免，但冷却倒计时、待重新登录、配额不足等**需要用户理解的状态**必须使用可读对比度，不可藏在禁用色里。
- 关键 token 实测（对 `canvas` / `surface-1` / `surface-2` / `surface-3` / `surface-4` 的最低值）：

| Token | 最低对比度 | 结论与限制 |
| --- | --- | --- |
| `ink #f7f8f8` | 16.38:1 | 任意文本 |
| `ink-muted #d0d6e0` | 11.93:1 | 任意文本 |
| `ink-subtle #8a8f98` | 5.36:1 | 辅助文本、占位符、元信息 |
| `ink-tertiary #62666d` | 3.02:1 | 仅禁用文本/非必要装饰；不可作正文/占位符 |
| `primary-text #828fff` | 6.08:1 | 深色表面上的强调文本/图标/链接 |
| `on-primary #ffffff` on `primary #5e6ad2` | 4.70:1 | 主按钮文本（不把 `primary` 当深色表面小字） |
| `primary #5e6ad2` | 3.71:1 | 仅填充/非文本图形；与 `primary-text` 分工 |
| `primary-focus #5e69d1` | 3.67:1 | 焦点边框/环（非文本） |
| `border-control #62666d` | 3.02:1 | 输入框/次级按钮/复选/开关边界 |
| `success #27a644` | 5.50:1 | 语义文本/图标 |
| `warning #d4a72c` | 7.77:1 | 语义文本/图标 |
| `error #e84c51` | 4.63:1 | 语义文本/图标 |
| `info #57c1ff` | 8.70:1 | 语义文本/图标 |

- 颜色不得作为唯一状态提示：同时使用文字、图标或形状；例如"配额耗尽"必须显示文案，不能只变红。
- M1 起在 Flutter 测试中增加 token 对比度断言（针对上述组合），修改色值导致失败时先更新本表再调整设计。

## 10. Motion & Haptics

方向：**丰富但精确的科技感动效**。动效用于表达层级、空间关系与状态变化，而不是持续装饰；任何动效都不能阻塞输入、拖慢操作或干扰阅读。

### 动效 token

| Token | Duration | Curve | Use |
| --- | --- | --- | --- |
| `motion.instant` | 90ms | `standard` | 按下/悬停、颜色切换 |
| `motion.fast` | 140ms | `standard` | chip/选择态、tab 图标 |
| `motion.base` | 200ms | `standard` | 页面切换、状态过渡、Badge 进入 |
| `motion.slow` | 280ms | `enter` / `exit` | BottomSheet、共享元素 |
| `motion.hero` | 320ms | `enter` | 卡片 → 详情共享元素 |
| `motion.data` | 420ms | `standard` | 图表首次绘制（数据） |

- `standard = Cubic(0.2, 0.0, 0.0, 1.0)`（ease-out 类，快速起步、平滑收尾）
- `enter = Cubic(0.16, 1.0, 0.3, 1.0)`；`exit = Cubic(0.4, 0.0, 1.0, 1.0)`
- 所有时长/曲线集中到 `PolyRouteMotion`（ThemeExtension 或常量类），禁止页面内写魔法数字。

### 动效模式

| 场景 | 动效 | 约束 |
| --- | --- | --- |
| Tab / 页面切换 | 淡入 + 8px 向上位移，`base` | 保留各 tab 栈状态；不横向滑动整屏 |
| 共享元素（列表卡片 → 详情） | 图标块/标题/容器位置与圆角插值，`hero` | 仅列表 → 详情；同一时刻最多 1 组；对话消息不参与 |
| BottomSheet / 审批弹层 | 上滑进入 `slow` + 遮罩淡入 `base`；退出 `base` | 可跟手拖拽；审批弹层点击遮罩不关闭 |
| 列表首次加载 stagger | 每项延迟 24ms，淡入 + 6px 上移，最多 8 项 | 总时长 ≤ 320ms；滚动/刷新/状态变化不重复播放 |
| 指标数字滚动 | 首次/切时间范围：数字补间 + 轻微上滑 `hero`；实时更新 120ms 内补间 | 使用 tabular figures 防抖；数值不变不播放 |
| 图表首次绘制 | 折线路径绘制 `data`；柱状从 0 增长 `slow`；实时更新 200ms 形变 | 不循环；数据点很多时退化为淡入 |
| 流式输出 | 光标 1.2s 呼吸（透明度 1→0.35）；新文本逐字渲染不加逐 token 动画 | 不因每个 delta 重建整个列表；工具状态图标 180ms 交叉过渡 |
| 路由切换徽标 | 淡入 + 4px 上移 `base` | 不打断阅读；不弹全屏提示 |
| 控件状态 | 开关滑块 `fast`；复选勾选绘制 160ms；chip 选中 `fast`；配额条填充 240ms | 只动画 transform/opacity/颜色；不弹跳 |
| 操作反馈 | 成功勾选绘制 240ms；错误用颜色 + 图标 + 文案 | 不做屏幕抖动；不做全屏闪烁 |
| 底部导航选中 | 圆形气泡在 `fast` 内淡入/颜色过渡到 `primary`、图标变 `on-primary` 并轻微缩放 0.9→1.0；标签颜色变 `primary-text`；减弱动效时直切 | 不改变布局尺寸；不使用填充图标切换 |

### 触感反馈（Haptics）

- `selectionClick`：切换底部 tab、模型/路由组/智能体选择、chip 选择、开关。
- `lightImpact`：发送消息、批准工具、复制、下拉刷新触发。
- `mediumImpact`：破坏性操作二次确认、恢复/删除完成。
- 禁止：流式 token 到达、滚动、普通列表点击时震动；不要自定义超出平台标准类型的震动模式。
- 设置 → 外观提供"触感反馈"开关（默认开）；始终尊重系统触感设置，关闭后所有触感调用跳过。

### 减弱动效与性能

- 当 `MediaQuery.disableAnimations` 为真或系统开启"减弱动态效果"：
  - 共享元素、stagger、数字滚动、图表绘制、光标呼吸、缩放/位移全部禁用；
  - 页面/弹层改为 ≤100ms 交叉淡入或直接切换；
  - 流式生成用静态"生成中…"状态点 + 文本更新；加载可用系统进度指示器；
  - 功能与状态信息不得丢失（例如路由切换徽标仍显示，只是不播放进入动画）。
- 性能预算：目标 60fps（高刷设备 120fps）；只动画 `transform` / `opacity`；避免动画 blur/阴影/大面积裁剪；列表项使用 `RepaintBoundary`；对话流式更新只重建当前消息项；在低端 Android 真机验证 stagger、图表与流式场景。
- 同时运行的进入动画不超过 2 层（如共享元素 + 内容淡入），避免视觉噪音。

## 11. Data Visualization

方向：**紧凑仪表盘**。首屏先给指标卡，再给一张主趋势图与关键分布；详情通过展开/二级页呈现，不堆满图表。

### 图表 token

| Token | Value | Use |
| --- | --- | --- |
| `chart.line-primary` | `#828fff` | 主序列折线/面积线 |
| `chart.grid` | `#23252a` | 水平网格线（1px，最多 3–4 条） |
| `chart.axis-label` | `colors.ink-subtle` | 轴标签、刻度（等宽 `mono` 10–11px） |
| `chart.baseline` | `colors.hairline-strong` | X 轴基线 |
| `chart.tooltip-bg` | `colors.surface-3` | Tooltip 背景 + `hairline-strong` 边框 |
| `chart.positive` / `chart.warning` / `chart.negative` | `success` / `warning` / `error` | 配额与异常阈值；不作为唯一区分 |
| `chart.categorical` | `#828fff`, `#57c1ff`, `#2dd4bf`, `#d4a72c`, `#e84c51`, `#b18cff`, `#8a8f98` | 分类序列，按顺序分配；最多 6 类 + "其他" |

- 分类色只用于图表序列，不进入按钮/导航/卡片装饰；同一实体在一次会话内保持同一颜色；超过 6 类合并为"其他"。
- 图例/直接标签必须带文字；折线/柱状在图例或 tooltip 中同时显示名称与数值，不依赖颜色辨认。

### 图表类型与规则

- **趋势图**：折线或细面积图；默认从 0 基线开始（面积图/柱状图必须从 0 开始）；X 轴为本地时区；时间范围：今天 / 7 天 / 30 天 / 自定义。
- **分布/排行**：横向条形图，按数值降序，最多 5 项 + "其他"；零基线；适合按供应商/模型/账号展示 token 或费用。
- **指标卡 sparkline**：只展示趋势形状，不画坐标轴；点按进入对应趋势页。
- **配额进度条**：3px 轨道（`hairline`）+ 语义色填充；≥90% `warning`，≥98% 或耗尽 `error`；必须同时显示百分比、已用/上限与重置时间文字。
- **不使用**：默认不使用饼图/环图、3D、渐变填充、双 Y 轴；确需对比不同量纲时拆成两张小图。
- **缺失与未知**：缺失数据留空（不插值、不补 0）；价格未知显示"—"并在 tooltip/说明中写"价格未知"；不要把未知费用画成 0。
- **数值格式**：轴标签与指标卡用紧凑格式（`12.4K`、`1.2M`），tooltip/详情显示精确值；货币按供应商上报币种显示；延迟用 ms；百分比取整（配额）。

### 交互与可访问性

- 点按/长按图表显示十字准线与 tooltip（完整精度、名称、时间/分类、颜色 swatch）；点按外部关闭；tooltip 不遮挡手指位置。
- 图表容器最小高度 160–220dp；触控采样点命中区域 ≥ 44×44pt；密集数据按像素聚合，不画无意义的上千个点。
- 每个图表提供 `Semantics` 文本摘要（如"过去 7 天费用 $1.23，较前 7 天上升 12%"）；提供"查看数据表"切换，渲染可滚动、可被屏幕阅读器读取的数据表。
- 加载态用静态低对比骨架块（无 shimmer 循环）；空状态说明"开始对话后这里会出现用量"并提供操作；错误时保留上次成功数据并标注"上次更新 …" + 重试。
- 图表首次绘制与更新动效遵循 §10；减弱动效时直接显示最终图形。

## 12. Iconography

- 图标家族：**Lucide** 线性图标（ISC 许可，许可信息列入"关于 → 开源许可"）；不混用 Material Icons 或其他家族（平台系统控件内部图标除外）。
- 尺寸阶梯：`16 / 20 / 24`（空状态插画可用 32–40，但不作为按钮图标）。
  - 16px：行内元信息、chip/badge 内、紧凑状态；
  - 20px：列表前导、输入框内按钮、次级操作；
  - 24px：顶部栏、主操作按钮、BottomSheet 标题（紧凑悬浮底部导航为 20px）。
- 描边：20/24px 用 `stroke-width: 1.5`；16px 与底部导航选中态用 `2.0` 保证清晰；只使用线性（outline）样式，选中态通过 `primary` 圆形气泡 + `on-primary` 图标（描边 2.0）表达，不切换为填充图标。
- 触控：图标视觉尺寸 16–24px，但可点击区域始终 ≥ 44×44pt；相邻可点击图标间距 ≥ 8pt。
- 无障碍：
  - 仅图标按钮必须有 `tooltip` 与 `Semantics(label)`；装饰性图标设置 `excludeSemantics`；
  - 状态不能只靠图标形状/颜色，需配文字或可读语义（例如"连接正常"而非仅绿色圆点）；
  - 方向性图标（返回、前进、外链）在 RTL 语言中镜像（v1 不含 RTL，但组件实现避免写死方向）。
- 供应商 Logo：使用官方品牌 SVG，不重绘、不改色。直角底图的图标（Cursor）放在 28px 圆角方块中；其余标记（含自带圆角底图的图标）直接显示，尺寸同为 28px，不加边框，非正方形标记按比例居中适配。深色界面优先选用官方深色背景版本；每个内置预设都提供 Logo，来源记录在 SVG 文件注释中。仅在标识供应商时使用商标；无 Logo 时用首字母（等宽/600）占位，放在 28px `surface-2` 圆角块中。供应商 Logo 不属于 Lucide 体系。
- 禁止用 emoji 作为界面图标或状态标识；禁止手绘风格混搭；禁止把图标拉伸或改变宽高比。

## 13. Content & UX Writing

### 语言与格式

- 首发语言：**简体中文（zh-CN，默认）+ English（en-US）**；所有 UI 文案通过 Flutter `gen-l10n` / ARB 管理，禁止硬编码或运行时拼接句子片段；使用 ICU 占位符与复数规则。
- 语气：专业、简洁、直接、冷静。避免感叹号、俚语、卖萌、营销腔和指责用户（"你输入错了" → "地址格式不正确，请检查后重试"）。
- 英文：标题/按钮/标签使用 sentence case（专有名词保持原样）；中文：中英文/数字之间加半角空格（如"添加 MCP Server"、"重试 2 次"），中文句子使用全角标点；省略号统一用 `…`；分隔符用 ` · `（前后空格）。
- 字面标识不翻译：`provider/model`、`group/<id>`、`mcp__<server>__<tool>`、`tool_call_id`、模型 ID、HTTP 头名、错误码、URL 均按原样用等宽字体展示。

### 术语表

| 概念 | 简体中文 | English | 说明 |
| --- | --- | --- | --- |
| Provider | 供应商 | Provider | 字面引用模型路径 `provider/model` 不翻译 |
| Model | 模型 | Model | Model ID → 模型 ID / Model ID |
| Routing Group | 路由组 | Routing group | 成员/模式/stays 为其属性 |
| Stays | 粘性（stays） | Stickiness (stays) | 字面值 `stays` 保持等宽 |
| Agent / Agent Profile | 智能体 | Agent | 必要时写"智能体配置"避免歧义 |
| Session | 会话 | Session | |
| Account | 账号 | Account | |
| API Key / Gateway Key | API Key / Gateway Key | API Key / Gateway Key | 不翻译 |
| MCP Server | MCP Server | MCP server | 不翻译；工具名保持原文 |
| Tool / Tool Call | 工具 / 工具调用 | Tool / Tool call | |
| Approval | 审批 | Approval | |
| Quota | 配额 | Quota | |
| Cooldown | 冷却中 | Cooling down | |
| Failover / Fallback | 故障转移 / 回退 | Failover / Fallback | |
| Route Trace | 路由追踪 | Route trace | |
| Remote magpie | 远程 magpie | Remote magpie | `magpie` 小写 |
| Reasoning | 思考过程 | Reasoning | 折叠摘要："思考 · 12s" / "Reasoning · 12s" |
| Token | token | token | 小写，复数 tokens |

### 错误文案公式

主文案 = **发生了什么 + 可以做什么**，最多 2 句；不直接展示裸错误码、堆栈、内部路径或密钥；技术细节放在可展开的"技术详情"中（已脱敏、可复制）。

| 场景 | 简体中文 | English |
| --- | --- | --- |
| 网络超时 | 无法连接到 DeepSeek：请求超时。请检查网络或代理后重试。 | Can't reach DeepSeek: the request timed out. Check your network or proxy and try again. |
| 登录失效 | Claude 账号需要重新登录。请重新授权后继续使用。 | Your Claude account needs to sign in again. Reauthorize it to continue. |
| 无可用候选 | 当前路由组没有可用模型。所有账号都在冷却或配额已耗尽；请等待重置或切换模型。 | No models are available in this routing group. All accounts are cooling down or out of quota. Wait for a reset or switch models. |
| 上下文超限 | 对话已超出模型上下文窗口。请压缩历史或切换到上下文更大的模型。 | This conversation exceeds the model's context window. Compact the history or switch to a model with a larger context. |
| MCP 连接失败 | 无法连接 MCP Server「files」。请检查地址和网络，或重新登录授权。 | Can't connect to MCP server "files". Check the URL and network, or sign in again. |

### 按钮、状态与空状态

- 按钮使用"动词 + 对象"（"添加供应商"、"重试"、"切换模型"）；破坏性确认按钮重复具体动词（"删除供应商"），不使用"确定/是"；取消统一为"取消"。
- 工具审批按钮固定为："允许一次" / "始终允许该工具" / "拒绝"（English: "Allow once" / "Always allow this tool" / "Deny"）。
- 加载中的按钮保留原文案 + 内联进度指示并禁用，不改成"请稍候"。
- 空状态 = 这是什么 + 为什么为空 + 下一步操作；禁止只写"暂无数据"。
- 状态标签统一：未配置 / 连接中 / 已连接 / 需重新登录 / 冷却中 / 配额耗尽 / 已停用 / 实验性 / 已停止 / 已中断。不用含糊的"异常"或"出错了"。
- 风险标签：只读 / 有副作用 / 破坏性（Read-only / Has side effects / Destructive）。

### 数字、时间与隐私文案

- 时间使用本地时区；24 小时内显示相对时间（"2 分钟前"），点按/详情显示完整绝对时间；精确时间格式遵循 locale。
- token 数紧凑显示（`12.4K`、`1.2M`），精确值放 tooltip/详情；延迟用 `ms`；费用按供应商上报币种显示；未知显示 `—` 并标注"价格未知" / "Price unknown"。
- 密钥保存后只显示掩码（`sk-…abcd`），任何提示/日志/复制内容不得包含明文；错误详情复制前执行脱敏。
- 英文/中文切换与 200% 字号下不得截断关键按钮与状态；文案长度按英文预留约 30% 宽度。

## 14. Accessibility

目标：**WCAG 2.2 AA（移动端基础无障碍）**，在 M1 建立检查清单，在 M2+ 每个页面验收。

### 文本与对比度
- 对比度遵循 §9；普通文本 ≥ 4.5:1，大号文本/UI 组件/图形 ≥ 3:1；占位符使用 `ink-subtle`。
- 支持系统文字缩放至 **200%**，不得禁用或截断缩放：
  - 不使用固定高度的文本容器；行高随字号增长；
  - 按钮/输入框高度自适应、允许换行；内联选择器（模型/智能体）在大字号下换行；
  - 底部导航标签最多 2 行并增高悬浮胶囊；空间不足时保持 5 个入口但标签不省略到不可理解；
  - 数据表格/请求列表在 ≥ 1.5x 时可改为堆叠卡片；图表可横向滚动或提供数据表；
  - BottomSheet 内容整体可滚动，底部操作按钮固定且可换行。
- 测试矩阵：每个页面至少验证 100% 与 200% 字号、中/英两种语言、紧凑/标准密度。

### 屏幕阅读器与语义
- 所有图标按钮提供 `tooltip` + 语义标签；图片/装饰图标排除语义；列表行朗读顺序为"标题 → 状态 → 关键指标"。
- 状态变化用 live region 宣告，但只播报阶段变化：开始生成、工具运行、等待审批、完成、失败、已停止、已中断；**不逐 token 播报流式内容**。
- 审批 BottomSheet 为模态：打开时焦点移入并困在弹层内，关闭后焦点返回触发按钮；遮罩点击不批准；按钮语义明确包含工具名/风险。
- 图表提供文本摘要与"查看数据表"；进度条/配额提供 `Semantics(value)` 与文字说明。
- 表单错误与字段关联并在提交后播报；错误摘要放在表单顶部可聚焦区域。

### 触控、焦点与键盘
- 最小触控目标 44×44pt（主操作建议 48pt 高）；相邻目标间距 ≥ 8pt；底部导航 5 项均匀分布。
- 支持外接键盘/平板：逻辑焦点顺序与视觉顺序一致；焦点环 2px `primary-focus` + 2px offset，始终可见；`Esc` 关闭 BottomSheet/菜单；`Tab/Shift+Tab` 在弹层内循环。
- 软键盘弹出时输入区、表单与底部操作按钮不被遮挡；内容可滚动到底。

### 视觉、动效与反馈
- 不仅靠颜色：状态同时有文字/图标/形状；错误同时有 `error` 色 + 图标 + 文案。
- 遵循"减弱动效"（§10）：禁用共享元素、stagger、数字滚动、图表绘制、光标呼吸；保留必要状态反馈。
- 禁止闪烁 > 3Hz；禁止自动播放的循环装饰动画；加载/流式状态不造成布局跳动。
- 触感为可选增强（设置可关）；任何信息都不能只通过触感传达。

### 验收清单
- [ ] 100% 与 200% 字号、中/英、紧凑/标准密度下无裁切、无重叠、按钮可点。
- [ ] 所有文本/控件/焦点/图表满足对比度要求（含 §9 断言测试）。
- [ ] TalkBack / VoiceOver 走通核心流程：添加供应商 → 对话 → 审批 → 路由追踪 → 用量。
- [ ] 开启减弱动效后无共享元素/滚动计数/循环动画，功能与状态完整。
- [ ] 图标按钮均有语义标签；弹层焦点陷阱与返回焦点正确。
- [ ] 图表有摘要与数据表；状态不只靠颜色区分。

## 15. Agent Prompt Guide

实现任何 UI 前：

1. 先阅读本文件、`AGENTS.md` 与 `docs/design/screens-and-flows.md`；在 `app/lib/core/theme/` 建立 token 映射（颜色、字体、间距、圆角、语义色、状态样式、动效 `PolyRouteMotion`），不要逐页写魔法数。
2. 遵循 Flutter 主题分层：`ColorScheme` 映射基础语义色（固定深色 `ThemeMode.dark`），`ThemeData.textTheme` 映射排版权重，其余设计 token 放 `ThemeExtension`（如 `PolyRouteTokens`）；`surfaceTintColor` 透明。
3. 组件按状态完整实现：default / pressed / focused / selected / disabled / loading / error / empty / streaming / cancelled / interrupted / waiting-approval / cooling-down。
4. 信息密度按 §5（默认紧凑，支持设置切换标准与大字号自动放宽）；新建页面先列出"首屏必须展示的 3 个关键指标/状态"，再决定卡片布局。
5. 图标只用 Lucide（§12）；图表按 §11；动效按 §10 并处理减弱动效；所有文案走 ARB 并遵循 §13；无障碍按 §14。
6. 完成后自查：
   - 是否只使用 token 中的颜色/字号/间距/圆角/动效时长？
   - 是否区分 `primary` 与 `primary-text`，并保持单一强调色预算？
   - 是否所有触控目标 ≥ 44pt，并处理安全区、软键盘与 200% 字号？
   - 是否覆盖加载、空、错误、取消、冷却、审批、中断状态？
   - 是否提供图标语义、状态文字、图表摘要/数据表与减弱动效适配？
   - 中英文案是否在 ARB 中、符合"发生了什么 + 可以做什么"、无硬编码与裸错误码？
   - 是否避免渐变、发光、玻璃拟态、无限装饰动画和品牌素材复制？
7. 如果新增 token 或组件变体，先更新本文件，再更新 Flutter theme，再写页面。

常用提示词：

> Read `DESIGN.md`, `AGENTS.md` and `docs/design/screens-and-flows.md`, then implement the provider list screen in Flutter using the existing `PolyRouteTokens` theme extension and `PolyRouteMotion`. Dark `#010102` canvas, `surface-1` cards with 1px hairline borders, `border-control` on interactive controls, Inter text and JetBrains Mono for model IDs and metrics, single lavender accent (`primary` for fills, `primary-text` for text/icons), Lucide icons, compact density with standard-density setting. Include shared-element transition to provider detail, list stagger on first load, and disable non-essential motion under reduced motion. Localize all strings in zh-CN and en-US ARB files. Cover loading, empty, error, cooldown, disabled and needs-re-login states, and verify 200% text scaling. Do not hardcode colors, sizes, durations or copy.
