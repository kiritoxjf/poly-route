/** Zod schemas — data-model-v0.3 §9. */

import { z } from "zod";
import {
  AssistantId,
  ChatId,
  DeviceId,
  GroupId,
  KeyId,
  MemberId,
  MessageId,
  ModelId,
  PluginId,
  ProviderId,
  SkillId,
  ToolCallId,
} from "./ids.js";

export const SCHEMA_VERSION = "0.3" as const;

export const IsoDate = z.string().datetime();
export const VaultRef = z.string().regex(/^vault:\/\//);

export const ErrorClass = z.enum([
  "auth",
  "payment",
  "rate_limit",
  "server",
  "timeout",
  "network",
  "content_filter",
  "invalid_request",
  "canceled",
  "unknown",
]);
export type ErrorClass = z.infer<typeof ErrorClass>;

export const DEFAULT_FAILOVER_ON: ErrorClass[] = [
  "auth",
  "payment",
  "rate_limit",
  "server",
  "timeout",
  "network",
];

export const ApiKey = z.object({
  id: KeyId,
  label: z.string().optional(),
  secretRef: VaultRef,
  enabled: z.boolean().default(true),
});
export type ApiKey = z.infer<typeof ApiKey>;

export const Provider = z.object({
  id: ProviderId,
  name: z.string().min(1),
  protocol: z.enum(["openai-chat", "openai-responses", "anthropic-messages", "gemini"]),
  baseUrl: z.string().url(),
  apiKeys: z.array(ApiKey).default([]),
  headers: z.record(z.string()).optional(),
  query: z.record(z.string()).optional(),
  timeoutMs: z.number().int().positive().default(60_000),
  proxy: z
    .object({
      mode: z.enum(["system", "none", "manual"]),
      url: z.string().url().optional(),
    })
    .optional(),
  enabled: z.boolean().default(true),
  lastProbe: z
    .object({
      at: IsoDate,
      ok: z.boolean(),
      latencyMs: z.number().int().nonnegative().optional(),
      wireId: z.string().optional(),
      errorClass: ErrorClass.optional(),
      message: z.string().optional(),
    })
    .optional(),
  createdAt: IsoDate,
  updatedAt: IsoDate,
});
export type Provider = z.infer<typeof Provider>;

export const Model = z.object({
  id: ModelId,
  providerId: ProviderId,
  name: z.string().min(1),
  wireId: z.string().min(1),
  capabilities: z.object({
    streaming: z.boolean().default(true),
    tools: z.boolean().default(false),
    vision: z.boolean().default(false),
    reasoning: z.boolean().default(false),
    imageGen: z.boolean().default(false),
  }),
  contextWindow: z.number().int().positive().optional(),
  pricing: z
    .object({
      inputPer1M: z.number().nonnegative(),
      outputPer1M: z.number().nonnegative(),
      currency: z.literal("USD").default("USD"),
    })
    .optional(),
  source: z.enum(["manual", "discovered", "preset"]),
  enabled: z.boolean().default(true),
  createdAt: IsoDate,
  updatedAt: IsoDate,
});
export type Model = z.infer<typeof Model>;

export const MemberRef = z.discriminatedUnion("type", [
  z.object({ type: z.literal("model"), modelId: ModelId }),
  z.object({ type: z.literal("group"), groupId: GroupId }),
]);
export type MemberRef = z.infer<typeof MemberRef>;

export const GroupMember = z.object({
  id: MemberId,
  ref: MemberRef,
  enabled: z.boolean().default(true),
  weight: z.number().int().min(1).max(100).default(1),
  timeoutMs: z.number().int().positive().optional(),
  requires: z.array(z.enum(["vision", "tools", "reasoning"])).optional(),
});
export type GroupMember = z.infer<typeof GroupMember>;

export const RoutingStrategy = z.enum(["order", "rotate", "smart", "usage", "sticky"]);
export type RoutingStrategy = z.infer<typeof RoutingStrategy>;

export const RoutingGroup = z.object({
  id: GroupId,
  name: z.string().min(1),
  slug: z.string().regex(/^[a-z0-9][a-z0-9-]{1,48}$/),
  strategy: RoutingStrategy,
  members: z.array(GroupMember).min(1),
  failover: z.object({
    on: z.array(ErrorClass).default(DEFAULT_FAILOVER_ON),
    maxAttempts: z.number().int().min(1).max(10).optional(),
    cooldownMs: z.number().int().nonnegative().default(60_000),
  }),
  enabled: z.boolean().default(true),
  createdAt: IsoDate,
  updatedAt: IsoDate,
});
export type RoutingGroup = z.infer<typeof RoutingGroup>;

export const TargetRef = z.discriminatedUnion("type", [
  z.object({ type: z.literal("model"), modelId: ModelId }),
  z.object({ type: z.literal("group"), groupId: GroupId }),
]);
export type TargetRef = z.infer<typeof TargetRef>;

export const ChatParams = z.object({
  temperature: z.number().min(0).max(2).optional(),
  topP: z.number().min(0).max(1).optional(),
  maxTokens: z.number().int().positive().optional(),
  stop: z.array(z.string()).optional(),
});
export type ChatParams = z.infer<typeof ChatParams>;

export const Chat = z.object({
  id: ChatId,
  title: z.string(),
  assistantId: AssistantId.optional(),
  target: TargetRef,
  systemPrompt: z.string().optional(),
  params: ChatParams.default({}),
  sessionSkillIds: z.array(SkillId).default([]),
  sessionPluginIds: z.array(PluginId).default([]),
  pinned: z.boolean().default(false),
  archived: z.boolean().default(false),
  createdAt: IsoDate,
  updatedAt: IsoDate,
  lastMessageAt: IsoDate.optional(),
});
export type Chat = z.infer<typeof Chat>;

export const ContentPart = z.discriminatedUnion("type", [
  z.object({ type: z.literal("text"), text: z.string() }),
  z.object({
    type: z.literal("image"),
    assetId: z.string(),
    mime: z.string(),
  }),
  z.object({
    type: z.literal("file"),
    assetId: z.string(),
    name: z.string(),
    mime: z.string(),
    size: z.number().int().nonnegative(),
  }),
]);
export type ContentPart = z.infer<typeof ContentPart>;

export const Attempt = z.object({
  memberId: MemberId.optional(),
  modelId: ModelId.optional(),
  providerId: ProviderId.optional(),
  keyId: KeyId.optional(),
  startedAt: IsoDate,
  latencyMs: z.number().int().nonnegative().optional(),
  outcome: z.enum(["success", "error", "skipped"]),
  errorClass: ErrorClass.optional(),
  httpStatus: z.number().int().optional(),
  message: z.string().optional(),
});
export type Attempt = z.infer<typeof Attempt>;

export const ToolCall = z.object({
  id: ToolCallId,
  name: z.string(),
  argumentsJson: z.string(),
  resultJson: z.string().optional(),
  status: z.enum(["pending", "approved", "running", "success", "error", "rejected"]),
  startedAt: IsoDate.optional(),
  finishedAt: IsoDate.optional(),
  error: z.string().optional(),
});
export type ToolCall = z.infer<typeof ToolCall>;

export const Message = z.object({
  id: MessageId,
  chatId: ChatId,
  role: z.enum(["system", "user", "assistant", "tool"]),
  content: z.array(ContentPart),
  status: z.enum(["complete", "streaming", "stopped", "error"]),
  createdAt: IsoDate,
  editedAt: IsoDate.optional(),
  modelRun: z
    .object({
      requested: z.object({
        type: z.enum(["model", "group"]),
        id: z.string(),
        label: z.string(),
      }),
      attempts: z.array(Attempt),
      finalModelId: ModelId.optional(),
      finalProviderId: ProviderId.optional(),
    })
    .optional(),
  toolCalls: z.array(ToolCall).optional(),
  usage: z
    .object({
      inputTokens: z.number().int().nonnegative().optional(),
      outputTokens: z.number().int().nonnegative().optional(),
      cachedInputTokens: z.number().int().nonnegative().optional(),
    })
    .optional(),
  error: z.object({ code: z.string(), message: z.string() }).optional(),
});
export type Message = z.infer<typeof Message>;

export const Skill = z.object({
  id: SkillId,
  name: z.string().min(1),
  description: z.string(),
  version: z.string().optional(),
  source: z.object({
    type: z.enum(["local", "zip", "git", "market"]),
    location: z.string().optional(),
    ref: z.string().optional(),
  }),
  libraryPath: z.string(),
  tags: z.array(z.string()).default([]),
  enabled: z.boolean().default(true),
  checksum: z.string().optional(),
  installedAt: IsoDate,
  updatedAt: IsoDate,
});
export type Skill = z.infer<typeof Skill>;

export const PluginPermission = z.enum([
  "fs.read",
  "fs.write",
  "network",
  "clipboard",
  "process",
  "notifications",
]);
export type PluginPermission = z.infer<typeof PluginPermission>;

export const Plugin = z.object({
  id: PluginId,
  kind: z.enum(["mcp", "app"]),
  name: z.string().min(1),
  source: z.object({
    type: z.enum(["manual", "market", "file"]),
    location: z.string().optional(),
  }),
  mcp: z
    .object({
      transport: z.enum(["stdio", "http", "sse"]),
      command: z.string().optional(),
      args: z.array(z.string()).optional(),
      env: z.record(z.string()).optional(),
      cwd: z.string().optional(),
      url: z.string().url().optional(),
      headers: z.record(z.string()).optional(),
      auth: z
        .object({
          type: z.enum(["none", "bearer", "oauth"]),
          secretRef: VaultRef.optional(),
        })
        .optional(),
    })
    .optional(),
  app: z
    .object({
      entry: z.string(),
      permissions: z.array(PluginPermission),
    })
    .optional(),
  tools: z
    .array(
      z.object({
        name: z.string(),
        enabled: z.boolean(),
      }),
    )
    .optional(),
  permissions: z.array(PluginPermission).default([]),
  enabled: z.boolean().default(true),
  status: z
    .object({
      checkedAt: IsoDate.optional(),
      ok: z.boolean().optional(),
      message: z.string().optional(),
    })
    .optional(),
  installedAt: IsoDate,
  updatedAt: IsoDate,
});
export type Plugin = z.infer<typeof Plugin>;

export const Assistant = z.object({
  id: AssistantId,
  name: z.string().min(1),
  avatar: z.string().optional(),
  systemPrompt: z.string(),
  defaultTarget: TargetRef,
  params: ChatParams.optional(),
  enabledSkillIds: z.array(SkillId).default([]),
  enabledPluginIds: z.array(PluginId).default([]),
  createdAt: IsoDate,
  updatedAt: IsoDate,
});
export type Assistant = z.infer<typeof Assistant>;

export const SyncDevice = z.object({
  id: DeviceId,
  name: z.string().min(1),
  platform: z.enum(["desktop", "android"]),
  publicKey: z.string(),
  pairedAt: IsoDate,
  lastSeenAt: IsoDate.optional(),
  syncMode: z.enum(["push", "pull", "bidirectional"]),
  excludeSecrets: z.boolean().default(true),
});
export type SyncDevice = z.infer<typeof SyncDevice>;

export const SyncPackage = z.object({
  schemaVersion: z.literal(SCHEMA_VERSION),
  exportedAt: IsoDate,
  sourceDeviceId: DeviceId.optional(),
  payload: z.object({
    providers: z.array(Provider),
    models: z.array(Model),
    groups: z.array(RoutingGroup),
    assistants: z.array(Assistant),
    skills: z.array(Skill),
    plugins: z.array(Plugin),
  }),
  secrets: z.object({ vault: z.string() }).optional(),
});
export type SyncPackage = z.infer<typeof SyncPackage>;

/** Persisted routing state — rotateCursor is memory-only (routing-runtime §12). */
export const RoutingStatePersisted = z.object({
  schemaVersion: z.literal(SCHEMA_VERSION).default(SCHEMA_VERSION),
  memberCooldown: z.record(z.string()).default({}),
  keyCooldown: z.record(z.string()).default({}),
  sticky: z
    .record(
      z.object({
        memberId: MemberId,
        until: IsoDate,
      }),
    )
    .default({}),
});
export type RoutingStatePersisted = z.infer<typeof RoutingStatePersisted>;

/** Root config.json */
export const AppConfig = z.object({
  schemaVersion: z.literal(SCHEMA_VERSION),
  deviceId: DeviceId.optional(),
  createdAt: IsoDate,
  updatedAt: IsoDate,
});
export type AppConfig = z.infer<typeof AppConfig>;

/** File wrappers: each JSON file carries schemaVersion + items. */
export const EntityFile = <T extends z.ZodTypeAny>(item: T) =>
  z.object({
    schemaVersion: z.literal(SCHEMA_VERSION),
    items: z.array(item),
  });

export const ProvidersFile = EntityFile(Provider);
export const ModelsFile = EntityFile(Model);
export const GroupsFile = EntityFile(RoutingGroup);
export const AssistantsFile = EntityFile(Assistant);
export const SkillsFile = EntityFile(Skill);
export const PluginsFile = EntityFile(Plugin);

export type ProvidersFile = z.infer<typeof ProvidersFile>;
export type ModelsFile = z.infer<typeof ModelsFile>;
export type GroupsFile = z.infer<typeof GroupsFile>;
export type AssistantsFile = z.infer<typeof AssistantsFile>;
export type SkillsFile = z.infer<typeof SkillsFile>;
export type PluginsFile = z.infer<typeof PluginsFile>;
