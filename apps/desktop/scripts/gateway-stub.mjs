/**
 * Dev OpenAI-compatible gateway for Step 7.
 * - ConfigStore + Node FileAdapter under data/desktop/
 * - GET /health, GET /v1/models
 * - CRUD /v1/config/providers|models|groups
 * - POST /v1/chat/completions (non-streaming)
 * Listen: 127.0.0.1:${POLYROUTE_GATEWAY_PORT || 8787}
 */

import { createServer } from "node:http";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  ConfigStore,
  DEFAULT_FAILOVER_ON,
  GroupMember,
  newGroupId,
  newKeyId,
  newMemberId,
  newModelId,
  newProviderId,
  normalizeBaseUrl,
  POLYROUTE_VERSION,
  RoutingError,
  RoutingRuntime,
  SCHEMA_VERSION,
  UpstreamError,
  upstreamChatUrl,
} from "@polyroute/core";
import { createNodeFileAdapter } from "./node-file-adapter.mjs";

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = process.env.POLYROUTE_GATEWAY_DATA_DIR
  ? join(process.env.POLYROUTE_GATEWAY_DATA_DIR)
  : join(__dirname, "..", "..", "..", "data", "desktop");
const HOST = "127.0.0.1";
const PORT = Number(process.env.POLYROUTE_GATEWAY_PORT || 8787);
const GATEWAY_TOKEN = process.env.POLYROUTE_GATEWAY_TOKEN || "";
const startedAt = Date.now();

const store = new ConfigStore(createNodeFileAdapter(ROOT));
await store.load();
const routingRuntime = new RoutingRuntime({
  state: store.getRoutingState(),
  rotateCursor: new Map(),
  persistState: async (state) => {
    store.setRoutingState(state);
    const issues = await store.saveAll();
    if (issues.length) throw new Error("failed to persist routing state");
  },
});

function responseHeaders(extra = {}) {
  return {
    "access-control-allow-origin": "*",
    "access-control-allow-headers": "authorization, content-type",
    "access-control-allow-methods": "GET,POST,PATCH,DELETE,OPTIONS",
    ...extra,
  };
}

function send(res, status, body, headers = {}) {
  const payload = JSON.stringify(body);
  res.writeHead(
    status,
    responseHeaders({ "content-type": "application/json; charset=utf-8", ...headers }),
  );
  res.end(payload);
}

function sendRaw(res, status, body, headers = {}) {
  res.writeHead(status, responseHeaders(headers));
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on("data", (c) => chunks.push(c));
    req.on("end", () => {
      const raw = Buffer.concat(chunks).toString("utf8");
      if (!raw) {
        resolve(null);
        return;
      }
      try {
        resolve(JSON.parse(raw));
      } catch (err) {
        reject(err);
      }
    });
    req.on("error", reject);
  });
}

function issuesPayload(issues) {
  return { error: "validation_failed", issues };
}

function listModelsOpenAI() {
  const snap = store.snapshot();
  const byId = new Map(snap.models.map((m) => [m.id, m]));
  const data = [];

  for (const g of snap.groups) {
    if (!g.enabled) continue;
    data.push({
      id: `group/${g.slug}`,
      object: "model",
      created: Math.floor(Date.parse(g.createdAt) / 1000),
      owned_by: "polyroute",
      polyroute: { kind: "group", groupId: g.id, strategy: g.strategy },
    });
  }

  const wireCount = new Map();
  for (const m of snap.models) {
    if (!m.enabled) continue;
    wireCount.set(m.wireId, (wireCount.get(m.wireId) || 0) + 1);
  }

  for (const m of snap.models) {
    if (!m.enabled) continue;
    const collide = (wireCount.get(m.wireId) || 0) > 1;
    const id = collide ? `provider/${m.providerId}/${m.wireId}` : m.wireId;
    data.push({
      id,
      object: "model",
      created: Math.floor(Date.parse(m.createdAt) / 1000),
      owned_by: m.providerId,
      polyroute: {
        kind: "model",
        modelId: m.id,
        providerId: m.providerId,
        wireId: m.wireId,
        name: m.name,
      },
    });
  }

  void byId;
  return { object: "list", data };
}

async function persist(snap) {
  const issues = store.setSnapshot(snap);
  if (issues.length) return issues;
  return store.saveAll();
}

function nowIso() {
  return new Date().toISOString();
}

function isAuthorized(req) {
  const header = req.headers.authorization;
  return Buffer.byteLength(GATEWAY_TOKEN, "utf8") === 32 && header === `Bearer ${GATEWAY_TOKEN}`;
}

function unauthorized(res) {
  send(res, 401, { error: "unauthorized", message: "Invalid gateway token" });
}

function resolveTarget(modelId) {
  const snap = store.snapshot();
  if (modelId.startsWith("group/")) {
    const group = snap.groups.find((item) => item.enabled && `group/${item.slug}` === modelId);
    return group ? { type: "group", groupId: group.id } : null;
  }

  const explicit = modelId.match(/^provider\/([^/]+)\/(.+)$/);
  if (explicit) {
    const model = snap.models.find(
      (item) => item.enabled && item.providerId === explicit[1] && item.wireId === explicit[2],
    );
    return model ? { type: "model", modelId: model.id } : null;
  }

  const models = snap.models.filter((item) => item.enabled && item.wireId === modelId);
  return models.length === 1 ? { type: "model", modelId: models[0].id } : null;
}

function resolveApiKey(provider, key) {
  if (!key) return undefined;
  const secretRef = key.secretRef.startsWith("vault://")
    ? key.secretRef.slice("vault://".length)
    : key.secretRef;
  const secretSuffix = secretRef.replace(/[^a-zA-Z0-9_]/g, "_");
  const candidates = [`POLYROUTE_KEY_${key.id}`, `POLYROUTE_KEY_${secretSuffix}`];
  for (const name of candidates) {
    if (process.env[name]) return process.env[name];
  }
  if (
    key.label === "default" &&
    key.id === provider.apiKeys.find((item) => item.label === "default")?.id
  ) {
    return process.env.POLYROUTE_API_KEY;
  }
  return undefined;
}

function protocolUnsupportedError() {
  return new UpstreamError("protocol_unsupported", { errorClass: "invalid_request" });
}

function requestSignal(timeoutMs, clientSignal) {
  return AbortSignal.any([AbortSignal.timeout(timeoutMs), clientSignal]);
}

async function executeChat(context, body, clientSignal) {
  const { member, key } = context;
  const provider = member.provider;
  if (provider.protocol !== "openai-chat") throw protocolUnsupportedError();
  const apiKey = resolveApiKey(provider, key);
  if (!apiKey)
    throw new UpstreamError("Provider API key is not configured", { errorClass: "auth" });

  const payload = { ...body, model: member.model.wireId, stream: false };
  const timeoutMs = member.member.timeoutMs ?? provider.timeoutMs ?? 60_000;
  const signal = requestSignal(timeoutMs, clientSignal);
  try {
    const url = new URL(upstreamChatUrl(provider.baseUrl));
    for (const [name, value] of Object.entries(provider.query ?? {}))
      url.searchParams.set(name, value);
    const headers = new Headers(provider.headers ?? {});
    headers.set("content-type", "application/json");
    headers.set("authorization", `Bearer ${apiKey}`);
    const response = await fetch(url, {
      method: "POST",
      headers,
      body: JSON.stringify(payload),
      signal,
    });
    const responseBody = (await response.text()).split(apiKey).join("[REDACTED]");
    if (!response.ok) {
      throw new UpstreamError(`Upstream request failed with ${response.status}`, {
        httpStatus: response.status,
        body: responseBody,
      });
    }
    return {
      status: response.status,
      body: responseBody,
      contentType: response.headers.get("content-type"),
    };
  } catch (error) {
    if (signal.aborted && !clientSignal.aborted) {
      throw new UpstreamError("Upstream request timed out", { errorClass: "timeout" });
    }
    throw error;
  }
}

function isProtocolUnsupported(error) {
  return (
    (error instanceof UpstreamError && error.message === "protocol_unsupported") ||
    (error instanceof RoutingError &&
      error.details.attempts.at(-1)?.message === "protocol_unsupported")
  );
}

function routeErrorStatus(error) {
  if (isProtocolUnsupported(error)) return 400;
  if (error instanceof RoutingError) {
    if (error.code === "routing_exhausted")
      return error.details.errorClass === "rate_limit" ? 429 : 502;
    if (error.code === "target_not_found") return 404;
    if (error.code === "no_eligible_members") return 400;
    if (error.code === "canceled") return 499;
  }
  return 502;
}

function routeErrorBody(error) {
  if (isProtocolUnsupported(error)) {
    return { error: "protocol_unsupported", message: "Provider protocol is unsupported" };
  }
  if (error instanceof RoutingError) {
    if (error.code === "routing_exhausted") {
      return {
        error: error.code,
        message: error.details.errorClass ? "Routing attempts were exhausted" : "Routing failed",
        ...(error.details.httpStatus ? { upstreamStatus: error.details.httpStatus } : {}),
      };
    }
    return { error: error.code, message: error.message };
  }
  return { error: "upstream_error", message: "Upstream request failed" };
}

function createGroupMembers(body, snap) {
  const raw =
    body?.members ?? (body?.modelId ? [{ ref: { type: "model", modelId: body.modelId } }] : null);
  if (!Array.isArray(raw) || raw.length === 0) return null;
  const members = [];
  for (const member of raw) {
    if (!member || typeof member !== "object") return null;
    const candidate = {
      id: member.id || newMemberId(),
      ref:
        member.ref ||
        (member.modelId
          ? { type: "model", modelId: member.modelId }
          : member.groupId
            ? { type: "group", groupId: member.groupId }
            : null),
      enabled: member.enabled ?? true,
      weight: member.weight ?? 1,
      timeoutMs: member.timeoutMs,
      requires: member.requires,
    };
    const parsed = GroupMember.safeParse(candidate);
    if (!parsed.success) return null;
    const ref = parsed.data.ref;
    if (
      (ref.type === "model" && !snap.models.some((item) => item.id === ref.modelId)) ||
      (ref.type === "group" && !snap.groups.some((item) => item.id === ref.groupId))
    ) {
      return null;
    }
    members.push(parsed.data);
  }
  return members;
}

async function handleChat(req, res) {
  if (req.method !== "POST") {
    send(res, 405, {
      error: "method_not_allowed",
      method: req.method,
      path: "/v1/chat/completions",
    });
    return;
  }
  if (!isAuthorized(req)) {
    unauthorized(res);
    return;
  }

  let body;
  try {
    body = await readBody(req);
  } catch {
    send(res, 400, { error: "invalid_json" });
    return;
  }
  if (!body || typeof body !== "object" || typeof body.model !== "string") {
    send(res, 400, { error: "invalid_request", message: "model is required" });
    return;
  }
  if (body.stream === true) {
    send(res, 501, {
      error: "stream_unsupported",
      message: "Streaming chat completions are not supported",
    });
    return;
  }

  const clientController = new AbortController();
  const abortClient = () => clientController.abort();
  const abortIfDisconnected = () => {
    if (!res.writableEnded) abortClient();
  };
  req.once("aborted", abortClient);
  res.once("close", abortIfDisconnected);
  const target = resolveTarget(body.model);
  if (!target) {
    req.off("aborted", abortClient);
    res.off("close", abortIfDisconnected);
    send(res, 404, { error: "target_not_found", message: "Requested model was not found" });
    return;
  }
  const requestBody = { ...body, stream: false };
  try {
    const result = await routingRuntime.route(
      {
        source: "gateway",
        capability: "chat",
        target,
        needsTools: Array.isArray(body.tools),
        sessionKey: req.headers["x-polyroute-session"] || undefined,
        signal: clientController.signal,
      },
      store.snapshot(),
      async (context) => ({
        value: await executeChat(context, requestBody, clientController.signal),
      }),
    );
    const headers = {
      "content-type": result.value.contentType || "application/json; charset=utf-8",
      "x-polyroute-model": result.model.id,
      "x-polyroute-provider": result.provider.id,
      "x-polyroute-attempts": String(
        result.attempts.filter((attempt) => attempt.outcome !== "skipped").length,
      ),
    };
    sendRaw(res, result.value.status, result.value.body, headers);
  } catch (error) {
    if (!res.destroyed) send(res, routeErrorStatus(error), routeErrorBody(error));
  } finally {
    req.off("aborted", abortClient);
    res.off("close", abortIfDisconnected);
  }
}

async function handleDiscover(_req, res, providerId) {
  const snap = store.snapshot();
  const provider = snap.providers.find((item) => item.id === providerId);
  if (!provider) {
    send(res, 404, { error: "not_found", id: providerId });
    return;
  }
  if (provider.protocol !== "openai-chat") {
    send(res, 400, {
      error: "protocol_unsupported",
      message: "Only openai-chat providers can discover models",
    });
    return;
  }

  const key = provider.apiKeys.find((item) => item.enabled) ?? provider.apiKeys[0];
  const apiKey = resolveApiKey(provider, key);
  if (!apiKey) {
    send(res, 400, {
      error: "key_missing",
      message: "Set POLYROUTE_KEY_<keyId> or POLYROUTE_API_KEY before discovering models",
    });
    return;
  }

  try {
    const url = new URL(`${normalizeBaseUrl(provider.baseUrl)}/models`);
    for (const [name, value] of Object.entries(provider.query ?? {})) {
      url.searchParams.set(name, value);
    }
    const headers = new Headers(provider.headers ?? {});
    headers.set("authorization", `Bearer ${apiKey}`);
    const response = await fetch(url, { headers, signal: AbortSignal.timeout(15_000) });
    if (!response.ok) {
      send(res, 502, {
        error: "discover_failed",
        message: `Upstream model list returned ${response.status}`,
      });
      return;
    }
    const payload = await response.json();
    const items = Array.isArray(payload?.data) ? payload.data : [];
    const configured = new Set(
      snap.models.filter((item) => item.providerId === provider.id).map((item) => item.wireId),
    );
    const wireIds = [
      ...new Set(
        items
          .map((item) => (typeof item?.id === "string" ? item.id : null))
          .filter((wireId) => wireId !== null),
      ),
    ].sort((a, b) => a.localeCompare(b));
    send(res, 200, {
      providerId: provider.id,
      models: wireIds.map((wireId) => ({ wireId, existing: configured.has(wireId) })),
    });
  } catch (error) {
    send(res, 502, {
      error: "discover_failed",
      message: error instanceof Error ? error.message : "Model discovery failed",
    });
  }
}

async function handleConfig(req, res, pathname) {
  const parts = pathname.split("/").filter(Boolean);
  // v1 / config / <entity> / [id]
  const entity = parts[2];
  const id = parts[3] ? decodeURIComponent(parts[3]) : null;
  const method = req.method || "GET";

  if (!["providers", "models", "groups"].includes(entity)) {
    send(res, 404, { error: "not_found", path: pathname });
    return;
  }

  if (entity === "providers" && parts[4] === "discover" && method === "POST" && id) {
    await handleDiscover(req, res, id);
    return;
  }

  const snap = store.snapshot();
  const key = entity === "providers" ? "providers" : entity === "models" ? "models" : "groups";

  if (method === "GET" && !id) {
    send(res, 200, {
      schemaVersion: SCHEMA_VERSION,
      items: snap[key],
    });
    return;
  }

  if (method === "GET" && id) {
    const item = snap[key].find((x) => x.id === id);
    if (!item) {
      send(res, 404, { error: "not_found", id });
      return;
    }
    send(res, 200, item);
    return;
  }

  let body;
  try {
    body = await readBody(req);
  } catch {
    send(res, 400, { error: "invalid_json" });
    return;
  }

  if (method === "POST" && !id) {
    const t = nowIso();
    if (entity === "providers") {
      const provider = {
        id: newProviderId(),
        name: String(body?.name || "Untitled Provider"),
        protocol: body?.protocol || "openai-chat",
        baseUrl: body?.baseUrl || "https://api.openai.com/v1",
        apiKeys: Array.isArray(body?.apiKeys)
          ? body.apiKeys
          : [
              {
                id: newKeyId(),
                label: "default",
                secretRef: body?.secretRef || "vault://keys/default",
                enabled: true,
              },
            ],
        headers: body?.headers,
        query: body?.query,
        timeoutMs: body?.timeoutMs ?? 60_000,
        proxy: body?.proxy,
        enabled: body?.enabled ?? true,
        createdAt: t,
        updatedAt: t,
      };
      const next = { ...snap, providers: [...snap.providers, provider] };
      const issues = await persist(next);
      if (issues.length) {
        send(res, 400, issuesPayload(issues));
        return;
      }
      send(res, 201, provider);
      return;
    }

    if (entity === "models") {
      if (!body?.providerId || !snap.providers.some((p) => p.id === body.providerId)) {
        send(res, 400, {
          error: "validation_failed",
          issues: [{ code: "E_REF_MISSING", message: "providerId required / missing" }],
        });
        return;
      }
      const model = {
        id: newModelId(),
        providerId: body.providerId,
        name: String(body?.name || "Untitled Model"),
        wireId: String(body?.wireId || body?.name || "model"),
        capabilities: {
          streaming: body?.capabilities?.streaming ?? true,
          tools: body?.capabilities?.tools ?? false,
          vision: body?.capabilities?.vision ?? false,
          reasoning: body?.capabilities?.reasoning ?? false,
          imageGen: body?.capabilities?.imageGen ?? false,
        },
        contextWindow: body?.contextWindow,
        pricing: body?.pricing,
        source: body?.source || "manual",
        enabled: body?.enabled ?? true,
        createdAt: t,
        updatedAt: t,
      };
      const next = { ...snap, models: [...snap.models, model] };
      const issues = await persist(next);
      if (issues.length) {
        send(res, 400, issuesPayload(issues));
        return;
      }
      send(res, 201, model);
      return;
    }

    if (entity === "groups") {
      const modelId = body?.modelId || snap.models[0]?.id;
      if (!body?.members && !modelId) {
        send(res, 400, {
          error: "validation_failed",
          issues: [
            {
              code: "E_EMPTY_GROUP",
              message: "need at least one model before creating a group",
            },
          ],
        });
        return;
      }
      if (!body?.members && !snap.models.some((m) => m.id === modelId)) {
        send(res, 400, {
          error: "validation_failed",
          issues: [{ code: "E_REF_MISSING", message: "modelId missing" }],
        });
        return;
      }
      const slugBase = String(body?.slug || body?.name || "group")
        .toLowerCase()
        .replace(/[^a-z0-9-]+/g, "-")
        .replace(/^-+|-+$/g, "")
        .slice(0, 48);
      const slug = slugBase.length >= 2 ? slugBase : `g-${Date.now().toString(36)}`;
      const members = createGroupMembers(body, snap);
      if (!members) {
        send(res, 400, {
          error: "validation_failed",
          issues: [
            { code: "E_REF_MISSING", message: "members must reference existing models or groups" },
          ],
        });
        return;
      }
      const group = {
        id: newGroupId(),
        name: String(body?.name || "Untitled Group"),
        slug,
        strategy: body?.strategy || "order",
        members,
        failover: {
          on: Array.isArray(body?.failover?.on) ? body.failover.on : [...DEFAULT_FAILOVER_ON],
          maxAttempts: body?.failover?.maxAttempts,
          cooldownMs: body?.failover?.cooldownMs ?? 60_000,
        },
        enabled: body?.enabled ?? true,
        createdAt: t,
        updatedAt: t,
      };
      const next = { ...snap, groups: [...snap.groups, group] };
      const issues = await persist(next);
      if (issues.length) {
        send(res, 400, issuesPayload(issues));
        return;
      }
      send(res, 201, group);
      return;
    }
  }

  if ((method === "PATCH" || method === "PUT") && id) {
    const idx = snap[key].findIndex((x) => x.id === id);
    if (idx < 0) {
      send(res, 404, { error: "not_found", id });
      return;
    }
    const prev = snap[key][idx];
    const t = nowIso();
    let updated;
    if (entity === "providers") {
      updated = {
        ...prev,
        name: body?.name ?? prev.name,
        protocol: body?.protocol ?? prev.protocol,
        baseUrl: body?.baseUrl ?? prev.baseUrl,
        enabled: body?.enabled ?? prev.enabled,
        timeoutMs: body?.timeoutMs ?? prev.timeoutMs,
        headers: body?.headers ?? prev.headers,
        query: body?.query ?? prev.query,
        proxy: body?.proxy ?? prev.proxy,
        updatedAt: t,
      };
    } else if (entity === "models") {
      updated = {
        ...prev,
        name: body?.name ?? prev.name,
        wireId: body?.wireId ?? prev.wireId,
        enabled: body?.enabled ?? prev.enabled,
        capabilities: body?.capabilities
          ? { ...prev.capabilities, ...body.capabilities }
          : prev.capabilities,
        contextWindow: body?.contextWindow ?? prev.contextWindow,
        pricing: body?.pricing ?? prev.pricing,
        updatedAt: t,
      };
    } else {
      let members = prev.members;
      if (body?.members !== undefined) {
        members = createGroupMembers(body, snap);
        if (!members) {
          send(res, 400, {
            error: "validation_failed",
            issues: [
              {
                code: "E_REF_MISSING",
                message: "members must reference existing models or groups",
              },
            ],
          });
          return;
        }
      }
      updated = {
        ...prev,
        name: body?.name ?? prev.name,
        slug: body?.slug ?? prev.slug,
        strategy: body?.strategy ?? prev.strategy,
        enabled: body?.enabled ?? prev.enabled,
        members,
        failover: body?.failover
          ? {
              on: body.failover.on ?? prev.failover.on,
              maxAttempts: body.failover.maxAttempts ?? prev.failover.maxAttempts,
              cooldownMs: body.failover.cooldownMs ?? prev.failover.cooldownMs,
            }
          : prev.failover,
        updatedAt: t,
      };
    }
    const list = snap[key].slice();
    list[idx] = updated;
    const next = { ...snap, [key]: list };
    const issues = await persist(next);
    if (issues.length) {
      send(res, 400, issuesPayload(issues));
      return;
    }
    send(res, 200, updated);
    return;
  }

  if (method === "DELETE" && id) {
    if (entity === "providers") {
      const used = snap.models.some((m) => m.providerId === id);
      if (used) {
        send(res, 409, {
          error: "blocked",
          message: "Provider has models; delete or reassign models first (cascade later)",
        });
        return;
      }
      const next = {
        ...snap,
        providers: snap.providers.filter((p) => p.id !== id),
      };
      const issues = await persist(next);
      if (issues.length) {
        send(res, 400, issuesPayload(issues));
        return;
      }
      send(res, 200, { ok: true, id });
      return;
    }

    if (entity === "models") {
      const inGroup = snap.groups.some((g) =>
        g.members.some((m) => m.ref.type === "model" && m.ref.modelId === id),
      );
      if (inGroup) {
        send(res, 409, {
          error: "blocked",
          message: "Model is referenced by a group; remove from groups first",
        });
        return;
      }
      const next = {
        ...snap,
        models: snap.models.filter((m) => m.id !== id),
      };
      const issues = await persist(next);
      if (issues.length) {
        send(res, 400, issuesPayload(issues));
        return;
      }
      send(res, 200, { ok: true, id });
      return;
    }

    if (entity === "groups") {
      const next = {
        ...snap,
        groups: snap.groups.filter((g) => g.id !== id),
      };
      const issues = await persist(next);
      if (issues.length) {
        send(res, 400, issuesPayload(issues));
        return;
      }
      send(res, 200, { ok: true, id });
      return;
    }
  }

  send(res, 405, { error: "method_not_allowed", method, path: pathname });
}

const server = createServer(async (req, res) => {
  const url = new URL(req.url || "/", `http://${HOST}:${PORT}`);
  const { pathname } = url;

  if (req.method === "OPTIONS") {
    res.writeHead(204, {
      "access-control-allow-origin": "*",
      "access-control-allow-methods": "GET,POST,PATCH,DELETE,OPTIONS",
      "access-control-allow-headers": "authorization, content-type",
    });
    res.end();
    return;
  }

  try {
    if (pathname === "/health" && req.method === "GET") {
      send(res, 200, {
        ok: true,
        version: POLYROUTE_VERSION || "0.0.0",
        uptimeMs: Date.now() - startedAt,
        schemaVersion: SCHEMA_VERSION,
        dataDir: ROOT,
      });
      return;
    }

    if (pathname === "/v1/models" && req.method === "GET") {
      send(res, 200, listModelsOpenAI());
      return;
    }

    if (pathname === "/v1/chat/completions") {
      await handleChat(req, res);
      return;
    }

    if (pathname.startsWith("/v1/config/")) {
      await handleConfig(req, res, pathname);
      return;
    }

    if (pathname.startsWith("/v1/")) {
      send(res, 501, {
        error: "not_implemented",
        message: "Endpoint not implemented",
        path: pathname,
      });
      return;
    }

    send(res, 404, { error: "not_found", path: pathname });
  } catch {
    send(res, 500, { error: "internal", message: "Gateway request failed" });
  }
});

server.listen(PORT, HOST, () => {
  console.log(`[polyroute] gateway stub http://${HOST}:${PORT}/health`);
  console.log(`[polyroute] data dir ${ROOT}`);
  console.log(`[polyroute] /v1/models  /v1/config/{providers,models,groups}`);
});
