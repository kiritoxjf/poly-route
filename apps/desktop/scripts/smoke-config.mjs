/**
 * Smoke: Node FileAdapter + ConfigStore Provider/Group CRUD.
 * Usage: pnpm --filter @polyroute/desktop smoke:config
 */

import { mkdir, readFile, rename, rm, writeFile } from "node:fs/promises";
import { mkdtemp } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import {
  ConfigStore,
  newGroupId,
  newKeyId,
  newMemberId,
  newModelId,
  newProviderId,
  SCHEMA_VERSION,
} from "@polyroute/core";

function createNodeFileAdapter(rootDir) {
  const resolveUnder = (rel) => {
    const abs = join(rootDir, rel);
    if (!abs.startsWith(rootDir)) throw new Error(`path escapes root: ${rel}`);
    return abs;
  };
  return {
    async readText(path) {
      try {
        return await readFile(resolveUnder(path), "utf8");
      } catch (err) {
        if (err && err.code === "ENOENT") return null;
        throw err;
      }
    },
    async writeText(path, content) {
      const abs = resolveUnder(path);
      await mkdir(dirname(abs), { recursive: true });
      await writeFile(abs, content, "utf8");
    },
    async writeAtomic(path, content) {
      const abs = resolveUnder(path);
      await mkdir(dirname(abs), { recursive: true });
      const tmp = `${abs}.${process.pid}.${Date.now()}.tmp`;
      await writeFile(tmp, content, "utf8");
      await rename(tmp, abs);
    },
    async mkdir(path) {
      await mkdir(resolveUnder(path), { recursive: true });
    },
  };
}

function assert(cond, msg) {
  if (!cond) throw new Error(msg);
}

const root = await mkdtemp(join(tmpdir(), "polyroute-smoke-"));
const fs = createNodeFileAdapter(root);
const store = new ConfigStore(fs);

try {
  const now = new Date().toISOString();
  const providerId = newProviderId();
  const modelId = newModelId();
  const groupId = newGroupId();
  const memberId = newMemberId();
  const keyId = newKeyId();

  const provider = {
    id: providerId,
    name: "Smoke OpenAI",
    protocol: "openai-chat",
    baseUrl: "https://api.openai.com/v1",
    apiKeys: [
      {
        id: keyId,
        label: "default",
        secretRef: "vault://keys/smoke",
        enabled: true,
      },
    ],
    timeoutMs: 60_000,
    enabled: true,
    createdAt: now,
    updatedAt: now,
  };

  const model = {
    id: modelId,
    providerId,
    name: "gpt-smoke",
    wireId: "gpt-smoke",
    capabilities: {
      streaming: true,
      tools: false,
      vision: false,
      reasoning: false,
      imageGen: false,
    },
    source: "manual",
    enabled: true,
    createdAt: now,
    updatedAt: now,
  };

  const group = {
    id: groupId,
    name: "Smoke Order",
    slug: "smoke-order",
    strategy: "order",
    members: [
      {
        id: memberId,
        ref: { type: "model", modelId },
        enabled: true,
        weight: 1,
      },
    ],
    failover: {
      on: ["auth", "payment", "rate_limit", "server", "timeout", "network"],
      cooldownMs: 60_000,
    },
    enabled: true,
    createdAt: now,
    updatedAt: now,
  };

  // CREATE
  let issues = store.setSnapshot({
    providers: [provider],
    models: [model],
    groups: [group],
    assistants: [],
    skills: [],
    plugins: [],
  });
  assert(issues.length === 0, `create validate: ${JSON.stringify(issues)}`);
  issues = await store.saveAll();
  assert(issues.length === 0, `saveAll: ${JSON.stringify(issues)}`);

  // READ (reload)
  const store2 = new ConfigStore(fs);
  issues = await store2.load();
  assert(issues.length === 0, `load: ${JSON.stringify(issues)}`);
  const snap = store2.snapshot();
  assert(snap.providers.length === 1, "providers count");
  assert(snap.providers[0].id === providerId, "provider id");
  assert(snap.models[0].wireId === "gpt-smoke", "model wireId");
  assert(snap.groups[0].slug === "smoke-order", "group slug");
  assert(snap.groups[0].strategy === "order", "group strategy");

  // UPDATE provider name + group strategy
  const updatedAt = new Date().toISOString();
  issues = store2.setSnapshot({
    ...snap,
    providers: [
      { ...snap.providers[0], name: "Smoke OpenAI Updated", updatedAt },
    ],
    groups: [{ ...snap.groups[0], strategy: "rotate", updatedAt }],
  });
  assert(issues.length === 0, `update validate: ${JSON.stringify(issues)}`);
  issues = await store2.saveAll();
  assert(issues.length === 0, `update save: ${JSON.stringify(issues)}`);

  const store3 = new ConfigStore(fs);
  issues = await store3.load();
  assert(issues.length === 0, `reload: ${JSON.stringify(issues)}`);
  assert(
    store3.snapshot().providers[0].name === "Smoke OpenAI Updated",
    "provider rename",
  );
  assert(store3.snapshot().groups[0].strategy === "rotate", "group rotate");

  // DELETE group (keep provider/model)
  issues = store3.setSnapshot({
    ...store3.snapshot(),
    groups: [],
  });
  assert(
    issues.length === 0,
    `delete group validate: ${JSON.stringify(issues)}`,
  );
  issues = await store3.saveAll();
  assert(issues.length === 0, `delete save: ${JSON.stringify(issues)}`);

  const store4 = new ConfigStore(fs);
  issues = await store4.load();
  assert(issues.length === 0, `post-delete load: ${JSON.stringify(issues)}`);
  assert(store4.snapshot().groups.length === 0, "groups empty");
  assert(store4.snapshot().providers.length === 1, "providers kept");

  // Export package (no secrets)
  const { pkg, issues: exportIssues } = store4.exportPackage();
  assert(exportIssues.length === 0, `export: ${JSON.stringify(exportIssues)}`);
  assert(pkg.schemaVersion === SCHEMA_VERSION, "schemaVersion");
  assert(pkg.payload.providers.length === 1, "export providers");

  console.log(
    JSON.stringify(
      {
        ok: true,
        root,
        providerId,
        modelId,
        schemaVersion: SCHEMA_VERSION,
        steps: ["create", "read", "update", "delete-group", "export"],
      },
      null,
      2,
    ),
  );
} finally {
  await rm(root, { recursive: true, force: true });
}
