/** Smoke: isolated non-streaming chat proxy and failover using local fake upstreams. */
import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, rm } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = dirname(fileURLToPath(import.meta.url));
const gatewayPath = join(__dirname, "gateway-stub.mjs");
const token = "12345678901234567890123456789012";
const apiKey = "polyroute-smoke-api-key";
const steps = [];

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

async function listen(server) {
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  return server.address().port;
}

async function freePort() {
  const server = createServer();
  const port = await listen(server);
  await closeServer(server);
  return port;
}

async function closeServer(server) {
  if (!server.listening) return;
  server.close();
  await once(server, "close");
}

async function main() {
  let firstCalls = 0;
  let secondCalls = 0;
  let firstPayload;
  let secondPayload;
  let firstAuthorization;
  let secondAuthorization;
  const firstUpstream = createServer(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    firstPayload = JSON.parse(Buffer.concat(chunks).toString("utf8"));
    firstAuthorization = req.headers.authorization;
    firstCalls += 1;
    res.writeHead(429, { "content-type": "application/json" });
    res.end(JSON.stringify({ error: { message: "rate limited" } }));
  });
  const secondUpstream = createServer(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    secondPayload = JSON.parse(Buffer.concat(chunks).toString("utf8"));
    secondAuthorization = req.headers.authorization;
    secondCalls += 1;
    res.writeHead(200, { "content-type": "application/json" });
    res.end(
      JSON.stringify({
        id: "chatcmpl-smoke",
        object: "chat.completion",
        model: secondPayload.model,
      }),
    );
  });
  const firstPort = await listen(firstUpstream);
  const secondPort = await listen(secondUpstream);
  const gatewayPort = await freePort();
  const dataDir = await mkdtemp(join(tmpdir(), "polyroute-smoke-chat-"));
  const child = spawn(process.execPath, [gatewayPath], {
    cwd: join(__dirname, ".."),
    env: {
      ...process.env,
      POLYROUTE_GATEWAY_PORT: String(gatewayPort),
      POLYROUTE_GATEWAY_DATA_DIR: dataDir,
      POLYROUTE_GATEWAY_TOKEN: token,
      POLYROUTE_API_KEY: apiKey,
    },
    stdio: "ignore",
  });
  const base = `http://127.0.0.1:${gatewayPort}`;

  async function request(path, init = {}) {
    const response = await fetch(`${base}${path}`, {
      ...init,
      headers: {
        "content-type": "application/json",
        ...(init.headers ?? {}),
      },
    });
    const text = await response.text();
    let body;
    try {
      body = text ? JSON.parse(text) : null;
    } catch {
      body = text;
    }
    return { status: response.status, body, headers: response.headers };
  }

  try {
    let ready = false;
    for (let attempt = 0; attempt < 50; attempt += 1) {
      if (child.exitCode !== null) throw new Error(`gateway exited with ${child.exitCode}`);
      try {
        const response = await fetch(`${base}/health`);
        if (response.ok) {
          ready = true;
          break;
        }
      } catch {
        await new Promise((resolve) => setTimeout(resolve, 100));
      }
    }
    assert(ready, "gateway did not become ready");
    steps.push("isolated-gateway-ready");

    const noAuth = await request("/v1/chat/completions", {
      method: "POST",
      body: JSON.stringify({ model: "missing-model", messages: [] }),
    });
    assert(noAuth.status === 401, `missing token should return 401; got ${noAuth.status}`);
    assert(firstCalls === 0 && secondCalls === 0, "unauthorized request reached an upstream");
    const badAuth = await request("/v1/chat/completions", {
      method: "POST",
      headers: { authorization: "Bearer incorrect-token" },
      body: JSON.stringify({ model: "missing-model", messages: [] }),
    });
    assert(badAuth.status === 401, `invalid token should return 401; got ${badAuth.status}`);
    assert(firstCalls === 0 && secondCalls === 0, "invalid-token request reached an upstream");
    steps.push("unauthorized-401");

    const providerA = await request("/v1/config/providers", {
      method: "POST",
      body: JSON.stringify({
        name: "Smoke first upstream",
        protocol: "openai-chat",
        baseUrl: `http://127.0.0.1:${firstPort}`,
      }),
    });
    assert(providerA.status === 201, `create provider A failed: ${JSON.stringify(providerA.body)}`);
    const providerB = await request("/v1/config/providers", {
      method: "POST",
      body: JSON.stringify({
        name: "Smoke second upstream",
        protocol: "openai-chat",
        baseUrl: `http://127.0.0.1:${secondPort}`,
      }),
    });
    assert(providerB.status === 201, `create provider B failed: ${JSON.stringify(providerB.body)}`);
    const unsupportedProvider = await request("/v1/config/providers", {
      method: "POST",
      body: JSON.stringify({
        name: "Unsupported upstream",
        protocol: "anthropic-messages",
        baseUrl: `http://127.0.0.1:${secondPort}`,
      }),
    });
    assert(
      unsupportedProvider.status === 201,
      `create unsupported provider failed: ${JSON.stringify(unsupportedProvider.body)}`,
    );

    const modelA = await request("/v1/config/models", {
      method: "POST",
      body: JSON.stringify({ providerId: providerA.body.id, name: "first", wireId: "wire-first" }),
    });
    assert(modelA.status === 201, `create model A failed: ${JSON.stringify(modelA.body)}`);
    const modelB = await request("/v1/config/models", {
      method: "POST",
      body: JSON.stringify({
        providerId: providerB.body.id,
        name: "second",
        wireId: "wire-second",
      }),
    });
    assert(modelB.status === 201, `create model B failed: ${JSON.stringify(modelB.body)}`);
    const unsupportedModel = await request("/v1/config/models", {
      method: "POST",
      body: JSON.stringify({
        providerId: unsupportedProvider.body.id,
        name: "unsupported",
        wireId: "wire-unsupported",
      }),
    });
    assert(
      unsupportedModel.status === 201,
      `create unsupported model failed: ${JSON.stringify(unsupportedModel.body)}`,
    );
    const collisionModel = await request("/v1/config/models", {
      method: "POST",
      body: JSON.stringify({
        providerId: providerB.body.id,
        name: "wire collision",
        wireId: "wire-first",
      }),
    });
    assert(
      collisionModel.status === 201,
      `create collision model failed: ${JSON.stringify(collisionModel.body)}`,
    );

    const group = await request("/v1/config/groups", {
      method: "POST",
      body: JSON.stringify({ name: "Smoke group", slug: "smoke-chat", modelId: modelA.body.id }),
    });
    assert(group.status === 201, `create group failed: ${JSON.stringify(group.body)}`);
    const members = await request(`/v1/config/groups/${group.body.id}`, {
      method: "PATCH",
      body: JSON.stringify({ members: [{ modelId: modelA.body.id }, { modelId: modelB.body.id }] }),
    });
    assert(
      members.status === 200 && members.body.members.length === 2,
      "group member patch failed",
    );
    steps.push("configure-two-member-group");

    const headers = { authorization: `Bearer ${token}` };
    const stream = await request("/v1/chat/completions", {
      method: "POST",
      headers,
      body: JSON.stringify({ model: "group/smoke-chat", messages: [], stream: true }),
    });
    assert(
      stream.status === 501 && stream.body?.error === "stream_unsupported",
      "stream request was not rejected",
    );
    steps.push("stream-rejected");

    const missing = await request("/v1/chat/completions", {
      method: "POST",
      headers,
      body: JSON.stringify({ model: "not-configured", messages: [] }),
    });
    assert(missing.status === 404, `unknown target should return 404; got ${missing.status}`);
    steps.push("unknown-model-404");

    const failover = await request("/v1/chat/completions", {
      method: "POST",
      headers,
      body: JSON.stringify({
        model: "group/smoke-chat",
        messages: [{ role: "user", content: "hello" }],
      }),
    });
    assert(failover.status === 200, `failover request failed: ${JSON.stringify(failover.body)}`);
    assert(
      firstCalls === 1 && secondCalls === 1,
      `expected one call per upstream, got ${firstCalls}/${secondCalls}`,
    );
    assert(
      firstPayload?.model === "wire-first" && secondPayload?.model === "wire-second",
      "member wireId was not forwarded",
    );
    assert(
      firstAuthorization === `Bearer ${apiKey}` && secondAuthorization === `Bearer ${apiKey}`,
      "provider API key was not forwarded",
    );
    assert(
      failover.headers.get("x-polyroute-attempts") === "2",
      "attempt count header should be 2",
    );
    assert(
      failover.headers.get("x-polyroute-model") === modelB.body.id,
      "final model header is incorrect",
    );
    assert(
      failover.headers.get("x-polyroute-provider") === providerB.body.id,
      "final provider header is incorrect",
    );
    assert(!JSON.stringify(failover.body).includes(apiKey), "API key leaked in response body");
    assert(
      ![...failover.headers.values()].join(" ").includes(apiKey),
      "API key leaked in response headers",
    );
    steps.push("429-failover-success");

    const direct = await request("/v1/chat/completions", {
      method: "POST",
      headers,
      body: JSON.stringify({
        model: "wire-second",
        messages: [{ role: "user", content: "hello" }],
      }),
    });
    assert(
      direct.status === 200 && direct.headers.get("x-polyroute-attempts") === "1",
      "direct model route failed",
    );
    assert(secondCalls === 2, "direct model did not reach second upstream");
    steps.push("direct-model-success");

    const ambiguous = await request("/v1/chat/completions", {
      method: "POST",
      headers,
      body: JSON.stringify({ model: "wire-first", messages: [] }),
    });
    assert(ambiguous.status === 404, "colliding wire ID should require provider-qualified routing");
    const qualified = await request("/v1/chat/completions", {
      method: "POST",
      headers,
      body: JSON.stringify({
        model: `provider/${providerB.body.id}/wire-first`,
        messages: [],
      }),
    });
    assert(qualified.status === 200, "provider-qualified model route failed");
    assert(
      qualified.headers.get("x-polyroute-model") === collisionModel.body.id,
      "qualified model was not selected",
    );
    assert(secondCalls === 3, "qualified model route did not reach its provider");
    steps.push("provider-qualified-collision");

    const unsupported = await request("/v1/chat/completions", {
      method: "POST",
      headers,
      body: JSON.stringify({ model: "wire-unsupported", messages: [] }),
    });
    assert(
      unsupported.status === 400 && unsupported.body?.error === "protocol_unsupported",
      `unsupported protocol should return an explicit 400; got ${unsupported.status}`,
    );
    assert(secondCalls === 3, "unsupported protocol unexpectedly reached upstream");
    steps.push("unsupported-protocol-400");

    console.log(JSON.stringify({ ok: true, steps }, null, 2));
  } finally {
    if (child.exitCode === null && child.signalCode === null) {
      child.kill();
      await once(child, "exit").catch(() => {});
    }
    await Promise.all([closeServer(firstUpstream), closeServer(secondUpstream)]);
    await rm(dataDir, { recursive: true, force: true });
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
