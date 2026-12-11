/**
 * Smoke: Magpie-style provider model discovery.
 * Spawns a fake upstream + gateway-stub, then:
 *   POST /v1/config/providers → POST …/discover → POST models → re-discover.
 * Usage:
 *   pnpm --filter @polyroute/desktop smoke:discover
 */
import { spawn } from "node:child_process";
import { mkdtemp, rm } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { SCHEMA_VERSION } from "@polyroute/core";

const __dirname = dirname(fileURLToPath(import.meta.url));
const steps = [];

function assert(cond, msg) {
  if (!cond) throw new Error(msg);
}

function listen(server, host, port) {
  return new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(port, host, () => resolve());
  });
}

function waitClose(server) {
  return new Promise((resolve) => server.close(() => resolve()));
}

async function waitHealth(base, attempts = 40) {
  for (let i = 0; i < attempts; i += 1) {
    try {
      const res = await fetch(`${base}/health`);
      if (res.ok) return;
    } catch {
      // retry
    }
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error(`gateway health timeout: ${base}`);
}

async function req(base, path, init) {
  const res = await fetch(`${base}${path}`, {
    ...init,
    headers: {
      "content-type": "application/json",
      ...(init?.headers ?? {}),
    },
  });
  const text = await res.text();
  let body;
  try {
    body = text ? JSON.parse(text) : null;
  } catch {
    body = text;
  }
  return { status: res.status, body };
}

async function main() {
  const dataDir = await mkdtemp(join(tmpdir(), "polyroute-discover-"));
  const upstream = createServer((req, res) => {
    if (req.url?.startsWith("/v1/models") && req.method === "GET") {
      res.writeHead(200, { "content-type": "application/json" });
      res.end(
        JSON.stringify({
          object: "list",
          data: [
            { id: "alpha-model", object: "model" },
            { id: "beta-model", object: "model" },
            { id: "alpha-model", object: "model" },
          ],
        }),
      );
      return;
    }
    res.writeHead(404, { "content-type": "application/json" });
    res.end(JSON.stringify({ error: "not_found" }));
  });

  await listen(upstream, "127.0.0.1", 0);
  const upstreamPort = /** @type {import("node:net").AddressInfo} */ (upstream.address()).port;
  const upstreamBase = `http://127.0.0.1:${upstreamPort}/v1`;

  const gatewayPort = 8792 + Math.floor(Math.random() * 200);
  const gatewayBase = `http://127.0.0.1:${gatewayPort}`;
  const child = spawn(process.execPath, [join(__dirname, "gateway-stub.mjs")], {
    env: {
      ...process.env,
      POLYROUTE_GATEWAY_PORT: String(gatewayPort),
      POLYROUTE_GATEWAY_DATA_DIR: dataDir,
      POLYROUTE_KEY_smoke_discover: "sk-smoke-discover",
    },
    stdio: ["ignore", "pipe", "pipe"],
  });

  let stderr = "";
  child.stderr.on("data", (chunk) => {
    stderr += String(chunk);
  });

  try {
    await waitHealth(gatewayBase);
    steps.push("health");

    const provider = await req(gatewayBase, "/v1/config/providers", {
      method: "POST",
      body: JSON.stringify({
        name: "Discover Smoke",
        protocol: "openai-chat",
        baseUrl: upstreamBase,
        secretRef: "vault://keys/smoke_discover",
        apiKeys: [
          {
            id: "smoke_discover",
            label: "smoke",
            secretRef: "vault://keys/smoke_discover",
            enabled: true,
          },
        ],
      }),
    });
    assert(
      provider.status === 201 && provider.body?.id,
      `create provider: ${JSON.stringify(provider)}`,
    );
    const providerId = provider.body.id;
    steps.push("create-provider");

    const missingKey = await req(
      gatewayBase,
      `/v1/config/providers/${encodeURIComponent(providerId)}/discover`,
      { method: "POST" },
    );
    // key is set via POLYROUTE_KEY_smoke_discover — should succeed
    assert(
      missingKey.status === 200 && Array.isArray(missingKey.body?.models),
      `discover: ${JSON.stringify(missingKey)} stderr=${stderr}`,
    );
    const wireIds = missingKey.body.models.map((m) => m.wireId);
    assert(
      wireIds.join(",") === "alpha-model,beta-model",
      `unexpected models: ${wireIds.join(",")}`,
    );
    assert(
      missingKey.body.models.every((m) => m.existing === false),
      "fresh discover should mark models as not existing",
    );
    steps.push("discover");

    const created = await req(gatewayBase, "/v1/config/models", {
      method: "POST",
      body: JSON.stringify({
        providerId,
        wireId: "alpha-model",
        name: "alpha-model",
        source: "discovered",
      }),
    });
    assert(
      created.status === 201 && created.body?.source === "discovered",
      JSON.stringify(created),
    );
    steps.push("enable-model");

    const again = await req(
      gatewayBase,
      `/v1/config/providers/${encodeURIComponent(providerId)}/discover`,
      { method: "POST" },
    );
    assert(again.status === 200, `re-discover: ${JSON.stringify(again)}`);
    const alpha = again.body.models.find((m) => m.wireId === "alpha-model");
    const beta = again.body.models.find((m) => m.wireId === "beta-model");
    assert(alpha?.existing === true, "alpha should be existing after enable");
    assert(beta?.existing === false, "beta should still be new");
    steps.push("rediscover");

    console.log(JSON.stringify({ ok: true, schemaVersion: SCHEMA_VERSION, steps }, null, 2));
  } finally {
    child.kill();
    await waitClose(upstream);
    await rm(dataDir, { recursive: true, force: true }).catch(() => {});
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
