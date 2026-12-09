/** Routing runtime for order/rotate selection and failover. */

import type {
  ErrorClass,
  GroupMember,
  Model,
  Provider,
  RoutingGroup,
  RoutingStatePersisted,
  TargetRef,
} from "./schema.js";
import type { ConfigSnapshot } from "./validate.js";

export type RouteSource = "app" | "gateway" | "test" | "slot";
export type RouteCapability =
  | "chat"
  | "vision"
  | "image_gen"
  | "web_search"
  | "title"
  | "embedding";

export interface RouteRequest {
  source?: RouteSource;
  capability?: RouteCapability;
  target: TargetRef;
  hasImages?: boolean;
  needsTools?: boolean;
  sessionKey?: string;
  signal?: AbortSignal;
}

export interface ExpandedMember {
  member: GroupMember;
  model: Model;
  provider: Provider;
  path: string[];
}

export type MemberSkipReason =
  | "member_disabled"
  | "target_disabled"
  | "capability_mismatch"
  | "cooldown"
  | "nesting_limit"
  | "cycle"
  | "missing_ref";

export interface FilteredMember extends ExpandedMember {
  skipReason?: MemberSkipReason;
}

export interface RouteAttemptContext {
  request: RouteRequest;
  member: ExpandedMember;
  key?: Provider["apiKeys"][number];
}

export interface RouteExecutionResult<T> {
  value: T;
  keyId?: string;
}

export type RouteExecutor<T> = (context: RouteAttemptContext) => Promise<RouteExecutionResult<T>>;

export interface RouteResult<T> {
  value: T;
  model: Model;
  provider: Provider;
  member?: GroupMember;
  keyId?: string;
  attempts: RouteAttempt[];
  strategy: RoutingGroup["strategy"];
  strategyFallback?: boolean;
}

export interface RouteAttempt {
  memberId?: string;
  keyId?: string;
  modelId?: string;
  providerId?: string;
  startedAt: string;
  latencyMs?: number;
  outcome: "success" | "error" | "skipped";
  errorClass?: ErrorClass;
  httpStatus?: number;
  message?: string;
}

export interface RouteErrorDetails {
  errorClass?: ErrorClass;
  httpStatus?: number;
  body?: string;
  attempts: RouteAttempt[];
}

export class RoutingError extends Error {
  readonly code: "no_eligible_members" | "routing_exhausted" | "target_not_found" | "canceled";
  readonly details: RouteErrorDetails;

  constructor(
    code: RoutingError["code"],
    message: string,
    details: RouteErrorDetails = { attempts: [] },
  ) {
    super(message);
    this.name = "RoutingError";
    this.code = code;
    this.details = details;
  }
}

export class UpstreamError extends Error {
  readonly httpStatus?: number;
  readonly body?: string;
  readonly errorClass?: ErrorClass;

  constructor(
    message: string,
    options: { httpStatus?: number; body?: string; errorClass?: ErrorClass } = {},
  ) {
    super(message);
    this.name = "UpstreamError";
    this.httpStatus = options.httpStatus;
    this.body = options.body;
    this.errorClass = options.errorClass;
  }
}

export interface RoutingRuntimeOptions {
  state?: RoutingStatePersisted;
  now?: () => Date;
  rotateCursor?: Map<string, number>;
  persistState?: (state: RoutingStatePersisted) => void | Promise<void>;
}

type ResolvedTarget =
  | { type: "model"; model: Model; provider: Provider; member: GroupMember }
  | { type: "group"; group: RoutingGroup };

export function normalizeBaseUrl(baseUrl: string): string {
  const withoutVersionSuffix = baseUrl.trim().endsWith("#");
  const url = new URL(withoutVersionSuffix ? baseUrl.trim().slice(0, -1) : baseUrl.trim());
  if (!withoutVersionSuffix && (!url.pathname || url.pathname === "/")) {
    url.pathname = "/v1";
  }
  return url.toString().replace(/\/$/, "");
}

export function upstreamChatUrl(baseUrl: string): string {
  return `${normalizeBaseUrl(baseUrl)}/chat/completions`;
}

export function classifyError(error: unknown): ErrorClass {
  if (error instanceof UpstreamError && error.errorClass) return error.errorClass;

  const candidate = error as {
    name?: string;
    code?: string;
    status?: number;
    statusCode?: number;
    httpStatus?: number;
    message?: string;
    body?: string;
  } | null;
  const status = candidate?.httpStatus ?? candidate?.status ?? candidate?.statusCode;
  const body = `${candidate?.body ?? ""} ${candidate?.message ?? ""}`.toLowerCase();

  if (candidate?.name === "AbortError" || candidate?.code === "ABORT_ERR") return "canceled";
  if (candidate?.name === "TimeoutError" || candidate?.code === "ETIMEDOUT") return "timeout";
  if (status === 401 || status === 403) return "auth";
  if (status === 402 || /insufficient|balance|billing|quota exceeded/.test(body)) return "payment";
  if (status === 429) return "rate_limit";
  if (status !== undefined && status >= 500) return "server";
  if (status === 400)
    return /content[_ -]?filter|safety|moderation/.test(body)
      ? "content_filter"
      : "invalid_request";
  if (
    candidate?.code &&
    ["ENOTFOUND", "ECONNREFUSED", "ECONNRESET", "EHOSTUNREACH", "ENETUNREACH"].includes(
      candidate.code,
    )
  ) {
    return "network";
  }
  if (candidate?.name === "AbortError") return "canceled";
  return "unknown";
}

export function expandMembers(
  groupId: RoutingGroup["id"],
  snapshot: ConfigSnapshot,
  maxDepth = 3,
): ExpandedMember[] {
  return expandMembersWithSkips(groupId, snapshot, maxDepth).members;
}

function expandMembersWithSkips(
  groupId: RoutingGroup["id"],
  snapshot: ConfigSnapshot,
  maxDepth = 3,
  now = new Date(),
): { members: ExpandedMember[]; skipped: RouteAttempt[] } {
  const groups = new Map(snapshot.groups.map((group) => [group.id, group]));
  const models = new Map(snapshot.models.map((model) => [model.id, model]));
  const providers = new Map(snapshot.providers.map((provider) => [provider.id, provider]));
  const members: ExpandedMember[] = [];
  const skipped: RouteAttempt[] = [];
  const skip = (member: GroupMember, message: MemberSkipReason) => {
    skipped.push({
      memberId: member.id,
      ...(member.ref.type === "model" ? { modelId: member.ref.modelId } : {}),
      startedAt: now.toISOString(),
      outcome: "skipped",
      message,
    });
  };

  function visit(currentGroupId: RoutingGroup["id"], depth: number, ancestors: string[]): void {
    const group = groups.get(currentGroupId);
    if (!group || depth > maxDepth) return;
    const path = [...ancestors, currentGroupId];

    for (const member of group.members) {
      if (!member.enabled) {
        skip(member, "member_disabled");
        continue;
      }
      if (member.ref.type === "group") {
        if (path.includes(member.ref.groupId)) {
          skip(member, "cycle");
          continue;
        }
        if (depth >= maxDepth) {
          skip(member, "nesting_limit");
          continue;
        }
        const child = groups.get(member.ref.groupId);
        if (!child) {
          skip(member, "missing_ref");
          continue;
        }
        if (!child.enabled) {
          skip(member, "target_disabled");
          continue;
        }
        visit(member.ref.groupId, depth + 1, path);
        continue;
      }

      const model = models.get(member.ref.modelId);
      const provider = model ? providers.get(model.providerId) : undefined;
      if (!model || !provider) {
        skip(member, "missing_ref");
        continue;
      }
      members.push({ member, model, provider, path });
    }
  }

  visit(groupId, 1, []);
  return { members, skipped };
}

export function filterMembers(
  members: ExpandedMember[],
  request: Pick<RouteRequest, "hasImages" | "needsTools">,
  state: RoutingStatePersisted,
  now = new Date(),
): { eligible: ExpandedMember[]; skipped: RouteAttempt[] } {
  const eligible: ExpandedMember[] = [];
  const skipped: RouteAttempt[] = [];
  const nowMs = now.getTime();

  for (const item of members) {
    const { member, model, provider } = item;
    let skipReason: MemberSkipReason | undefined;
    if (!member.enabled) skipReason = "member_disabled";
    else if (!model.enabled || !provider.enabled) skipReason = "target_disabled";
    else if (
      (request.hasImages === true && !model.capabilities.vision) ||
      (request.needsTools === true && !model.capabilities.tools) ||
      (member.requires?.includes("vision") && !model.capabilities.vision) ||
      (member.requires?.includes("tools") && !model.capabilities.tools) ||
      (member.requires?.includes("reasoning") && !model.capabilities.reasoning)
    ) {
      skipReason = "capability_mismatch";
    } else if (
      member.id in state.memberCooldown &&
      Date.parse(state.memberCooldown[member.id] ?? "") > nowMs
    ) {
      skipReason = "cooldown";
    }

    if (skipReason) {
      skipped.push({
        memberId: member.id,
        modelId: model.id,
        providerId: provider.id,
        startedAt: now.toISOString(),
        outcome: "skipped",
        message: skipReason,
      });
    } else {
      eligible.push(item);
    }
  }

  return { eligible, skipped };
}

export function pickMembers(
  group: RoutingGroup,
  members: ExpandedMember[],
  cursor: Map<string, number>,
): { ordered: ExpandedMember[]; strategyFallback: boolean; ringLength: number } {
  const strategyFallback = group.strategy === "smart" || group.strategy === "usage";
  if (group.strategy !== "rotate") {
    return { ordered: members, strategyFallback, ringLength: members.length };
  }

  const ring: ExpandedMember[] = [];
  for (const member of members) {
    for (let i = 0; i < member.member.weight; i += 1) ring.push(member);
  }
  if (ring.length === 0) {
    return { ordered: [], strategyFallback: false, ringLength: 0 };
  }

  const start = (cursor.get(group.id) ?? 0) % ring.length;
  const ordered: ExpandedMember[] = [];
  const seen = new Set<string>();
  for (let offset = 0; offset < ring.length; offset += 1) {
    const item = ring[(start + offset) % ring.length];
    if (!seen.has(item.member.id)) {
      seen.add(item.member.id);
      ordered.push(item);
    }
  }
  return { ordered, strategyFallback: false, ringLength: ring.length };
}

export class RoutingRuntime {
  private readonly state: RoutingStatePersisted;
  private readonly now: () => Date;
  private readonly rotateCursor: Map<string, number>;
  private readonly persistState?: RoutingRuntimeOptions["persistState"];

  constructor(options: RoutingRuntimeOptions = {}) {
    this.state = options.state ?? {
      schemaVersion: "0.3",
      memberCooldown: {},
      keyCooldown: {},
      sticky: {},
    };
    this.now = options.now ?? (() => new Date());
    this.rotateCursor = options.rotateCursor ?? new Map();
    this.persistState = options.persistState;
  }

  getRoutingState(): RoutingStatePersisted {
    return this.state;
  }

  async route<T>(
    request: RouteRequest,
    snapshot: ConfigSnapshot,
    executor: RouteExecutor<T>,
  ): Promise<RouteResult<T>> {
    const resolved = resolveTarget(request.target, snapshot);
    if (!resolved) throw new RoutingError("target_not_found", "Routing target was not found");

    const now = this.now();
    const attempts: RouteAttempt[] = [];
    const isDirectModel = resolved.type === "model";
    if (!isDirectModel && !resolved.group.enabled) {
      throw new RoutingError("no_eligible_members", "Routing group is disabled", { attempts });
    }
    const group = isDirectModel ? directGroup(resolved.model.id) : resolved.group;
    const expansion = isDirectModel
      ? {
          members: [
            {
              member: resolved.member,
              model: resolved.model,
              provider: resolved.provider,
              path: [],
            },
          ],
          skipped: [],
        }
      : expandMembersWithSkips(resolved.group.id, snapshot, 3, now);
    const filtered = filterMembers(expansion.members, request, this.state, now);
    attempts.push(...expansion.skipped, ...filtered.skipped);
    if (filtered.eligible.length === 0) {
      throw new RoutingError("no_eligible_members", "No eligible routing members", { attempts });
    }

    const picked = pickMembers(group, filtered.eligible, this.rotateCursor);
    const maxAttempts = Math.min(group.failover.maxAttempts ?? picked.ordered.length, 10);
    let lastErrorClass: ErrorClass = "unknown";
    let lastErrorMessage = "Routing failed";
    let lastStatus: number | undefined;
    let lastBody: string | undefined;
    let attemptedMembers = 0;

    for (
      let index = 0;
      index < picked.ordered.length && attemptedMembers < maxAttempts;
      index += 1
    ) {
      const member = picked.ordered[index];
      const keys = enabledKeys(member.provider);
      const keyCandidates = keys.length > 0 ? keys : [undefined];
      let attemptedMember = false;
      let memberErrorClass: ErrorClass | undefined;

      for (const key of keyCandidates) {
        if (key && isCooling(this.state.keyCooldown[key.id], this.now())) {
          attempts.push({
            memberId: member.member.id,
            keyId: key.id,
            modelId: member.model.id,
            providerId: member.provider.id,
            startedAt: this.now().toISOString(),
            outcome: "skipped",
            message: "key_cooldown",
          });
          continue;
        }
        if (!attemptedMember) {
          attemptedMember = true;
          attemptedMembers += 1;
        }
        const started = this.now();
        try {
          if (request.signal?.aborted) {
            const abortError = new Error("The operation was aborted");
            abortError.name = "AbortError";
            throw abortError;
          }
          const execution = await executor({ request, member, key });
          attempts.push({
            memberId: member.member.id,
            keyId: execution.keyId ?? key?.id,
            modelId: member.model.id,
            providerId: member.provider.id,
            startedAt: started.toISOString(),
            latencyMs: this.now().getTime() - started.getTime(),
            outcome: "success",
          });
          this.bumpCursor(group, picked.ringLength);
          return {
            value: execution.value,
            model: member.model,
            provider: member.provider,
            member: isDirectModel ? undefined : member.member,
            keyId: execution.keyId ?? key?.id,
            attempts,
            strategy: group.strategy,
            strategyFallback: picked.strategyFallback,
          };
        } catch (error) {
          const errorClass = classifyError(error);
          memberErrorClass = errorClass;
          const upstream = error as { httpStatus?: number; body?: string; message?: string };
          const attempt: RouteAttempt = {
            memberId: member.member.id,
            keyId: key?.id,
            modelId: member.model.id,
            providerId: member.provider.id,
            startedAt: started.toISOString(),
            latencyMs: this.now().getTime() - started.getTime(),
            outcome: "error",
            errorClass,
            httpStatus: upstream.httpStatus,
            message: upstream.message ?? String(error),
          };
          attempts.push(attempt);
          lastErrorClass = errorClass;
          lastErrorMessage = attempt.message ?? lastErrorMessage;
          lastStatus = attempt.httpStatus;
          lastBody = upstream.body;

          if (errorClass === "canceled") {
            throw new RoutingError("canceled", "Routing request was canceled", {
              errorClass,
              httpStatus: lastStatus,
              body: lastBody,
              attempts,
            });
          }
          if (key && ["auth", "payment", "rate_limit"].includes(errorClass)) {
            this.state.keyCooldown[key.id] = new Date(this.now().getTime() + 60_000).toISOString();
            await this.persistState?.(this.state);
            continue;
          }
          break;
        }
      }

      if (!attemptedMember) continue;
      if (!memberErrorClass || !group.failover.on.includes(memberErrorClass)) break;
      if (index + 1 >= picked.ordered.length || attemptedMembers >= maxAttempts) break;

      this.state.memberCooldown[member.member.id] = new Date(
        this.now().getTime() + group.failover.cooldownMs,
      ).toISOString();
      await this.persistState?.(this.state);
    }

    if (attemptedMembers === 0) {
      throw new RoutingError("no_eligible_members", "No eligible routing members", { attempts });
    }
    this.bumpCursor(group, picked.ringLength);
    await this.persistState?.(this.state);
    throw new RoutingError("routing_exhausted", lastErrorMessage, {
      errorClass: lastErrorClass,
      httpStatus: lastStatus,
      body: lastBody,
      attempts,
    });
  }

  private bumpCursor(group: RoutingGroup, ringLength: number): void {
    if (group.strategy !== "rotate" || ringLength === 0) return;
    this.rotateCursor.set(group.id, ((this.rotateCursor.get(group.id) ?? 0) + 1) % ringLength);
  }
}

export function route<T>(
  request: RouteRequest,
  snapshot: ConfigSnapshot,
  executor: RouteExecutor<T>,
  options: RoutingRuntimeOptions = {},
): Promise<RouteResult<T>> {
  return new RoutingRuntime(options).route(request, snapshot, executor);
}

function resolveTarget(target: TargetRef, snapshot: ConfigSnapshot): ResolvedTarget | null {
  if (target.type === "model") {
    const model = snapshot.models.find((item) => item.id === target.modelId);
    if (!model) return null;
    const provider = snapshot.providers.find((item) => item.id === model.providerId);
    if (!provider) return null;
    return {
      type: "model",
      model,
      provider,
      member: {
        id: `member_${model.id}` as GroupMember["id"],
        ref: { type: "model", modelId: model.id },
        enabled: true,
        weight: 1,
      },
    };
  }

  const group = snapshot.groups.find((item) => item.id === target.groupId);
  return group ? { type: "group", group } : null;
}

function directGroup(modelId: string): RoutingGroup {
  return {
    id: `group_direct_${modelId}` as RoutingGroup["id"],
    name: "Direct model",
    slug: "direct-model",
    strategy: "order",
    members: [],
    failover: { on: [], maxAttempts: 1, cooldownMs: 0 },
    enabled: true,
    createdAt: new Date(0).toISOString(),
    updatedAt: new Date(0).toISOString(),
  };
}

function enabledKeys(provider: Provider): Provider["apiKeys"] {
  return provider.apiKeys.filter((key) => key.enabled);
}

function isCooling(value: string | undefined, now: Date): boolean {
  return value !== undefined && Date.parse(value) > now.getTime();
}
