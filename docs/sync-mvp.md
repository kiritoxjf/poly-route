# PolyRoute 同步 MVP（方案 A：脱敏配置包）

> 状态：**Step 2 产出，2026-12-04 已拍板方案 A**。  
> 关联：[`data-model-v0.3.md`](./data-model-v0.3.md) §4.9、§7；[`product-design-v1.md`](./product-design-v1.md) §5.1。

## 1. 决策

MVP 采用 **A：手动导出 / 导入脱敏配置包**。

| 方案 | 内容 | MVP | 理由 |
|---|---|---|---|
| A 导出包 | 桌面导出 JSON，安卓导入 | ✅ | 不依赖网络发现、证书、设备身份；先把配置 schema 与导入 UX 跑通 |
| B 扫码配对 | 桌面开局域网配对服务，安卓扫码 | v1.1 | 首次连接体验更好，但涉及设备身份、密钥交换、证书轮换、移动后台限制 |

边界：

- 只同步**配置**：Providers / Models / RoutingGroups / Assistants / Skills 元数据 / Plugins 元数据。
- 不同步：聊天历史、消息、保险库明文、Skill 文件、插件二进制、日志、用量统计。
- 安卓连接桌面网关仍需 **URL + 访问令牌**；令牌不进配置包。P1 可加“连接二维码”（只编码 URL + 短期令牌，不是设备配对）。

## 2. 目标与非目标

### 目标

1. 桌面导出 → 安卓导入后，能看到同一套 Provider / 模型 / 路由组 / 助手。
2. 缺失 Key 的 Provider 被明确标记，不静默失败。
3. 导入前可预览差异；导入失败不产生半套配置。
4. 导出文件不含明文密钥；有自动扫描兜底。
5. 同 ID 更新不覆盖本机已填的密钥。

### 非目标

- 实时双向同步、自动冲突合并。
- 聊天记录迁移。
- Skill 文件 / 插件安装包传输。
- 云同步 / 账号系统。
- 跨版本降级（新 schema → 旧 App）。

## 3. 包格式

文件：`polyroute-config-YYYYMMDD-HHmm.polyroute.json`，UTF-8，单文件 JSON。

```json
{
  "schemaVersion": "0.3",
  "exportedAt": "2026-12-04T10:00:00Z",
  "sourceDeviceId": "dev_01JB7Q9K2M4N8P1R3S5T7V9X0Z",
  "payload": {
    "providers": [],
    "models": [],
    "groups": [],
    "assistants": [],
    "skills": [],
    "plugins": []
  }
}
```

- 顶层就是 `SyncPackage`（见数据模型 §4.9），MVP 不写 `secrets` 字段。
- 不额外加 `kind`：`schemaVersion` + Zod 校验足以拒绝无关 JSON。
- 文件大小上限 5 MB；超过直接拒绝。

### 3.1 包含与排除

| 数据 | 导出 | 说明 |
|---|---|---|
| Provider | ✅ | 保留 `secretRef` 路径，不含保险库内容 |
| Model | ✅ | 全量 |
| RoutingGroup | ✅ | 全量；导入后重新校验环 / 深度 |
| Assistant | ✅ | 全量 |
| Skill | ✅ 元数据 | `libraryPath` 导入时重写；`source.location` 为本机绝对路径则剥离 |
| Plugin | ✅ 元数据 | `mcp.env` / `mcp.headers` 值脱敏；不含二进制 |
| Chat / Message | ❌ | 不同步 |
| Vault | ❌ | 永不出本机 |
| Skill 文件 / 插件包 | ❌ | v1.1 再议 |
| 设置 / 主题 / 窗口 | ❌ | 设备本地 |

### 3.2 脱敏规则

按字段处理，宁可多脱敏：

1. **Provider.apiKeys[].secretRef**：原样保留路径；导入端解析不到 → 标记 `needs_secret`。
2. **Provider.headers / query**：保留 key，值替换为 `vault://redacted/provider/<providerId>/<scope>/<key>`；导入后该 Provider 置为 `enabled=false`，提示补填。
3. **Provider.baseUrl**：去掉 URL userinfo；查询参数名匹配 `key|token|api_key|apikey|secret|password|auth` 时，值替换为 `REDACTED`；导入后该 Provider 置为 `enabled=false`，并标记需复查。
4. **Plugin.mcp.env / headers**：保留 key，值替换为 `vault://redacted/plugin/<pluginId>/<scope>/<key>`；导入后插件 `enabled=false`。
5. **Plugin.mcp.command / args / cwd / url**：保留；若包含本机绝对路径，仅提示，不阻断（可能是合法命令）。
6. **Skill.source.location / Plugin.source.location**：绝对路径替换为空字符串并标记 `source=unknown`；相对路径保留。
7. **自由文本**（name / description / systemPrompt）：不主动改写；交给密钥扫描兜底。

> `vault://redacted/...` 与真实 `vault://` 同前缀，Zod 通过；导入端用 `redacted` 段识别“需要补填”，不会误当可用密钥。

### 3.3 导出前扫描

高置信模式（命中即阻断，列出位置）：

- `sk-`、`sk-ant-`、`AIza`、`xoxb-`、`ghp_`、`github_pat_`
- `Bearer ` + 20 位以上 token
- `api_key=` / `token=` / `secret=` + 非空值
- 32+ 位连续 hex / base64（仅警告，避免误伤 ID）

低置信命中：允许用户勾选“我已确认”后继续导出，但默认阻断。导出摘要显示：实体数量、脱敏字段数、被排除项。

## 4. 导出流程（桌面）

1. 检查：无流式请求进行中；配置加载完成。
2. 收集六类实体。
3. 按 §3.2 脱敏。
4. Zod 校验 + 跨实体校验（引用存在、组无环、slug 唯一）。
5. 密钥扫描；失败则停在预览页，不写文件。
6. 用户选路径 → 写临时文件 → fsync → 原子重命名。
7. 成功页：路径、数量、脱敏项、下一步提示（“在安卓导入”）。

文件权限：Unix `0600`；Windows 当前用户 ACL（best effort）。

## 5. 导入流程（安卓 / 桌面）

### 5.1 阶段

1. **选择文件**：系统文件选择器；大小 / 扩展名检查。
2. **解析**：`JSON.parse` → `schemaVersion` 检查 → Zod。
3. **跨实体校验**：同数据模型 §9 末尾的引用 / 环 / 深度 / slug / Key 路径检查。
4. **构建差异**：
   - `new`：ID 不存在
   - `update`：同 ID，内容 hash 不同
   - `same`：同 ID，内容相同
   - `conflict`：slug / name 相同但 ID 不同
   - `needs_secret`：Provider / Plugin 含 `vault://redacted/...` 或 `secretRef` 无法解析
   - `broken_ref`：引用的实体不在包内且本机也没有
5. **预览页**：数量、冲突、需补 Key 列表、受影响的组 / 助手；可展开逐项。
6. **应用**：先备份 → 事务写入 → 校验 → 成功；失败回滚。

### 5.2 冲突策略

| 场景 | 默认 | 可选 |
|---|---|---|
| 同 ID | 更新；保留本机可解析的 secretRef，不用 redacted 覆盖 | 跳过 |
| slug 相同、ID 不同 | 保留两者，新实体 slug 加 `-imported` | 合并 / 跳过 |
| `(providerId, wireId)` 相同 | 更新 wire 字段 | 跳过 |
| 本机有、包内无 | 保留（导入是增量，不是镜像） | — |
| 引用缺失 | 告警，不阻断；相关组 / 助手标记“待修复” | 跳过该实体 |

### 5.3 应用后状态

- 需补 Key 的 Provider：`enabled=false`，列表顶部黄色标记；点击进 Provider 编辑页填 Key。
- 引用它的路由组：保留，但显示“成员不可用”；测试路由会跳过。
- 插件同理：`enabled=false`，详情页列出待填 env / header。
- 聊天 / 消息不受影响（未导入）。

### 5.4 回滚

- 应用前把 `config/` 复制到 `backups/import-<timestamp>/`，保留最近 5 份。
- 失败自动回滚；成功页提供“撤销本次导入”（仅当之后没有新修改）。

## 6. 安卓连接桌面网关

MVP 不做设备配对，但必须能连上。

桌面「设置 → 网关」：

- 开关、端口（默认 `8787`）、绑定地址（默认仅局域网）
- 访问令牌：随机 32 字节，显示 / 复制 / 重置
- 展示 `http://<LAN-IP>:8787/v1` 与 `/health`
- 提示：公网 Wi-Fi 下不要绑定 `0.0.0.0`；MVP 为 HTTP + Bearer，v1.1 加 TLS / 配对

安卓「设置 → 桌面连接」：

- URL + Token 输入；“测试连接”调 `/health`，再拉 `/v1/models`
- Token 存 Expo SecureStore（Keychain / Keystore），不进 AsyncStorage、不进日志
- 连接成功后，对话页顶部显示“桌面网关 · 已连接”

可选 P1：桌面显示连接二维码，内容 `polyroute://connect?url=...&token=...`；安卓扫码填入。**这不是方案 B**：没有设备身份、密钥交换或配对记录，只是省一次手输。

## 7. 版本与迁移

- `schemaVersion` 跟数据模型走（当前 `0.3`）。
- 导入端支持 `<= 当前版本`；更高版本提示升级 App。
- 迁移链：`0.3 → 0.4 → …`，每步纯函数，导入前跑完再校验。
- 未知字段保留（数据模型原则 6）。

## 8. 验收清单

- [ ] 导出文件用测试 Key 全文搜索，0 命中。
- [ ] 安卓导入后能看到 Provider / 模型 / 组 / 助手；需补 Key 的项有标记。
- [ ] 同 ID 更新后，本机已填 Key 仍在。
- [ ] `vault://redacted/...` 不被当成可用密钥。
- [ ] slug 冲突默认保留两者，不覆盖。
- [ ] 坏 JSON / 高版本 / 缺字段：拒绝且不写任何数据。
- [ ] 导入失败自动回滚；成功后“撤销”可用。
- [ ] 聊天历史未变化。
- [ ] 安卓用 URL + Token 连上网关，Token 不在日志 / 配置包中。
- [ ] 组导入后环 / 深度校验仍生效。

## 9. 方案 B（v1.1）概要

- 桌面 mDNS 广播 + 配对码；安卓发现或手输 IP。
- X25519 交换 + 设备公钥登记；二维码含一次性配对票据，不含长期令牌。
- TLS（自签 + 指纹校验）或 Noise；令牌轮换 / 吊销。
- 双向同步：按实体 `updatedAt` + 冲突提示；仍默认排除密钥。
- 延后原因：设备身份、证书轮换、NAT / 多网卡、移动后台限制，工作量远大于 A；A 先把 schema / 导入 UX / 错误处理跑通。
