/**
 * Smoke: gateway-stub /health + /v1/models + /v1/config CRUD.
 * Usage: ensure gateway is running, then:
 *   pnpm --filter @polyroute/desktop smoke:gateway
 */
import { DEFAULT_GATEWAY, SCHEMA_VERSION } from "@polyroute/core";

const port = Number(process.env.POLYROUTE_GATEWAY_PORT ?? DEFAULT_GATEWAY.port);
const base = `http://${DEFAULT_GATEWAY.host}:${port}`;
const steps = [];

async function req(path, init) {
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

function assert(cond, msg) {
  if (!cond) throw new Error(msg);
}

async function main() {
  const health = await req("/health");
  assert(
    health.status === 200 && health.body?.ok === true,
    `health failed: ${JSON.stringify(health)}`,
  );
  assert(
    health.body?.schemaVersion === SCHEMA_VERSION,
    `schemaVersion want ${SCHEMA_VERSION}, got ${health.body?.schemaVersion}`,
  );
  steps.push("health");

  const slug = `smoke-${Date.now().toString(36)}`;
  const provider = await req("/v1/config/providers", {
    method: "POST",
    body: JSON.stringify({
      name: `Smoke Provider ${slug}`,
      protocol: "openai-chat",
      baseUrl: "https://api.openai.com/v1",
      secretRef: "vault://keys/smoke-gateway",
    }),
  });
  assert(
    provider.status === 201 && provider.body?.id,
    `create provider: ${JSON.stringify(provider)}`,
  );
  const providerId = provider.body.id;
  steps.push("create-provider");

  const model = await req("/v1/config/models", {
    method: "POST",
    body: JSON.stringify({
      providerId,
      name: "smoke-model",
      wireId: `smoke-wire-${slug}`,
    }),
  });
  assert(model.status === 201 && model.body?.id, `create model: ${JSON.stringify(model)}`);
  const modelId = model.body.id;
  steps.push("create-model");

  const group = await req("/v1/config/groups", {
    method: "POST",
    body: JSON.stringify({
      name: `Smoke Group ${slug}`,
      slug,
      strategy: "order",
      modelId,
    }),
  });
  assert(group.status === 201 && group.body?.id, `create group: ${JSON.stringify(group)}`);
  const groupId = group.body.id;
  steps.push("create-group");

  const blocked = await req(`/v1/config/providers/${encodeURIComponent(providerId)}`, {
    method: "DELETE",
  });
  assert(blocked.status === 409, `provider delete should 409, got ${blocked.status}`);
  steps.push("delete-provider-blocked");

  const patched = await req(`/v1/config/groups/${encodeURIComponent(groupId)}`, {
    method: "PATCH",
    body: JSON.stringify({ strategy: "rotate" }),
  });
  assert(
    patched.status === 200 && patched.body?.strategy === "rotate",
    `patch group: ${JSON.stringify(patched)}`,
  );
  steps.push("patch-group");

  const catalog = await req("/v1/models");
  assert(
    catalog.status === 200 && Array.isArray(catalog.body?.data),
    `models list: ${JSON.stringify(catalog)}`,
  );
  const ids = catalog.body.data.map((m) => m.id);
  assert(ids.includes(`group/${slug}`), `missing group/${slug} in ${ids.join(",")}`);
  assert(
    ids.includes(`smoke-wire-${slug}`) || ids.some((id) => id.includes(`smoke-wire-${slug}`)),
    `missing wire id in ${ids.join(",")}`,
  );
  steps.push("list-models");

  const delGroup = await req(`/v1/config/groups/${encodeURIComponent(groupId)}`, {
    method: "DELETE",
  });
  assert(delGroup.status === 204 || delGroup.status === 200, `delete group: ${delGroup.status}`);
  steps.push("delete-group");

  const delModel = await req(`/v1/config/models/${encodeURIComponent(modelId)}`, {
    method: "DELETE",
  });
  assert(delModel.status === 204 || delModel.status === 200, `delete model: ${delModel.status}`);
  steps.push("delete-model");

  const delProvider = await req(`/v1/config/providers/${encodeURIComponent(providerId)}`, {
    method: "DELETE",
  });
  assert(
    delProvider.status === 204 || delProvider.status === 200,
    `delete provider: ${delProvider.status}`,
  );
  steps.push("delete-provider");

  console.log(JSON.stringify({ ok: true, schemaVersion: SCHEMA_VERSION, steps }, null, 2));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
