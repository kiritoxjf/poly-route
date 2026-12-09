/**
 * Dev OpenAI-compatible gateway stub for Step 6 切片3.
 * - ConfigStore + Node FileAdapter under data/desktop/
 * - GET /health, GET /v1/models
 * - CRUD /v1/config/providers|models|groups
 * Listen: 127.0.0.1:${POLYROUTE_GATEWAY_PORT || 8787}
 */

import { createServer } from "node:http";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  ConfigStore,
  DEFAULT_FAILOVER_ON,
  newGroupId,
  newKeyId,
  newMemberId,
  newModelId,
  newProviderId,
  POLYROUTE_VERSION,
  SCHEMA_VERSION,
} from "@polyroute/core";
import { createNodeFileAdapter } from "./node-file-adapter.mjs";

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = join(__dirname, "..", "..", "..", "data", "desktop");
const HOST = "127.0.0.1";
const PORT = Number(process.env.POLYROUTE_GATEWAY_PORT || 8787);
const startedAt = Date.now();

const store = new ConfigStore(createNodeFileAdapter(ROOT));
await store.load();

function send(res, status, body) {
  const payload = JSON.stringify(body);
  res.writeHead(status, {
    "content-type": "application/json; charset=utf-8",
    "access-control-allow-origin": "*",
    "access-control-allow-headers": "authorization, content-type",
    "access-control-allow-methods": "GET,POST,PATCH,DELETE,OPTIONS",
  });
  res.end(payload);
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

  const snap = store.snapshot();
  const key =
    entity === "providers" ? "providers" : entity === "models" ? "models" : "groups";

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
      if (!modelId) {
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
      if (!snap.models.some((m) => m.id === modelId)) {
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
      const group = {
        id: newGroupId(),
        name: String(body?.name || "Untitled Group"),
        slug,
        strategy: body?.strategy || "order",
        members: [
          {
            id: newMemberId(),
            ref: { type: "model", modelId },
            enabled: true,
            weight: 1,
          },
        ],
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
      updated = {
        ...prev,
        name: body?.name ?? prev.name,
        slug: body?.slug ?? prev.slug,
        strategy: body?.strategy ?? prev.strategy,
        enabled: body?.enabled ?? prev.enabled,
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

    if (pathname.startsWith("/v1/config/")) {
      await handleConfig(req, res, pathname);
      return;
    }

    if (pathname.startsWith("/v1/")) {
      send(res, 501, {
        error: "not_implemented",
        message: "chat/completions not yet — Step 7",
        path: pathname,
      });
      return;
    }

    send(res, 404, { error: "not_found", path: pathname });
  } catch (err) {
    console.error("[polyroute] gateway error", err);
    send(res, 500, {
      error: "internal",
      message: err instanceof Error ? err.message : String(err),
    });
  }
});

server.listen(PORT, HOST, () => {
  console.log(`[polyroute] gateway stub http://${HOST}:${PORT}/health`);
  console.log(`[polyroute] data dir ${ROOT}`);
  console.log(`[polyroute] /v1/models  /v1/config/{providers,models,groups}`);
});
