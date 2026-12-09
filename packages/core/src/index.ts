/** @polyroute/core — shared types, schemas, store, validation. */

export const POLYROUTE_VERSION = "0.0.0";

/** Default desktop gateway listen address (docs/sync-mvp.md, routing-runtime.md). */
export const DEFAULT_GATEWAY = {
  host: "127.0.0.1",
  port: 8787,
} as const;

export function gatewayBaseUrl(
  host: string = DEFAULT_GATEWAY.host,
  port: number = DEFAULT_GATEWAY.port,
): string {
  return `http://${host}:${port}`;
}

export type HealthResponse = {
  ok: true;
  version: string;
  uptimeMs: number;
};

/** Minimal client for desktop /health — used by Android pairing screen. */
export async function fetchHealth(baseUrl: string, init?: RequestInit): Promise<HealthResponse> {
  const res = await fetch(`${baseUrl.replace(/\/$/, "")}/health`, {
    ...init,
    method: "GET",
  });
  if (!res.ok) {
    throw new Error(`health ${res.status}`);
  }
  return (await res.json()) as HealthResponse;
}

export * from "./ids.js";
export * from "./routing.js";
export {
  ApiKey,
  AppConfig,
  Assistant,
  AssistantsFile,
  Attempt,
  Chat,
  ChatParams,
  ContentPart,
  DEFAULT_FAILOVER_ON,
  ErrorClass,
  GroupMember,
  GroupsFile,
  IsoDate,
  MemberRef,
  Message,
  Model,
  ModelsFile,
  Plugin,
  PluginPermission,
  PluginsFile,
  Provider,
  ProvidersFile,
  RoutingGroup,
  RoutingStatePersisted,
  RoutingStrategy,
  SCHEMA_VERSION,
  Skill,
  SkillsFile,
  SyncDevice,
  SyncPackage,
  TargetRef,
  ToolCall,
  VaultRef,
} from "./schema.js";
export {
  ConfigStore,
  DEFAULT_STORE_FILES,
  type FileAdapter,
  memoryAdapter,
  type StorePaths,
} from "./store.js";
export {
  type ConfigSnapshot,
  scanSecrets,
  type ValidationIssue,
  validateConfig,
  validateSyncPackage,
} from "./validate.js";
