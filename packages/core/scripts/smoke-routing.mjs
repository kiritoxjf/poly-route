import assert from "node:assert/strict";
import { expandMembers, RoutingError, RoutingRuntime, route } from "../dist/routing.js";
import { RoutingGroup, RoutingStatePersisted } from "../dist/schema.js";

function makeFixture() {
  const providerA = {
    id: "prv_00000000000000000000000000",
    name: "Provider A",
    protocol: "openai-chat",
    baseUrl: "https://a.example/v1",
    apiKeys: [],
    timeoutMs: 1_000,
    enabled: true,
  };
  const providerB = {
    ...providerA,
    id: "prv_00000000000000000000000001",
    name: "Provider B",
  };
  const modelA = {
    id: "mdl_00000000000000000000000000",
    providerId: providerA.id,
    wireId: "model-a",
    name: "Model A",
    capabilities: { streaming: true, vision: false, tools: false, reasoning: false },
    enabled: true,
    source: "manual",
  };
  const modelB = {
    ...modelA,
    id: "mdl_00000000000000000000000001",
    providerId: providerB.id,
    wireId: "model-b",
    name: "Model B",
  };
  const groupId = "grp_00000000000000000000000000";
  const group = {
    id: groupId,
    slug: "primary",
    name: "Primary",
    strategy: "order",
    members: [
      {
        id: "gmr_00000000000000000000000000",
        ref: { type: "model", modelId: modelA.id },
        weight: 1,
        enabled: true,
      },
      {
        id: "gmr_00000000000000000000000001",
        ref: { type: "model", modelId: modelB.id },
        weight: 1,
        enabled: true,
      },
    ],
    failover: {
      on: ["rate_limit", "server", "timeout", "network", "auth", "payment"],
      cooldownMs: 60_000,
      maxAttempts: 2,
    },
    enabled: true,
    createdAt: new Date(0).toISOString(),
    updatedAt: new Date(0).toISOString(),
  };
  const snapshot = {
    providers: [providerA, providerB],
    models: [modelA, modelB],
    groups: [group],
    assistants: [],
    skills: [],
    plugins: [],
  };
  return { snapshot, group, groupId, modelA, modelB };
}

const { snapshot, group, groupId, modelA, modelB } = makeFixture();
assert.equal(expandMembers(groupId, snapshot).length, 2);

const attempts = [];
const now = new Date("2026-01-01T00:00:00.000Z");
const runtime = new RoutingRuntime({ now: () => now });
const result = await runtime.route(
  { source: "test", target: { type: "group", groupId } },
  snapshot,
  async ({ member }) => {
    attempts.push(member.model.wireId);
    if (member.model.id === modelA.id) {
      throw Object.assign(new Error("rate limited"), { status: 429 });
    }
    return { value: "ok" };
  },
);
assert.equal(result.value, "ok");
assert.deepEqual(attempts, ["model-a", "model-b"]);
assert.equal(result.attempts.length, 2);
assert.equal(
  runtime.getRoutingState().memberCooldown[group.members[0].id],
  "2026-01-01T00:01:00.000Z",
);

const nestedOnly = {
  ...group,
  members: [
    {
      id: "gmr_00000000000000000000000002",
      ref: { type: "group", groupId: "grp_00000000000000000000000001" },
      weight: 1,
      enabled: true,
    },
  ],
};
const nestedChild = {
  ...group,
  id: "grp_00000000000000000000000001",
  slug: "nested-child",
  members: [{ ...group.members[1], id: "gmr_00000000000000000000000003" }],
};
const nestedSnapshot = { ...snapshot, groups: [nestedOnly, nestedChild] };
const nestedResult = await route(
  { target: { type: "group", groupId: nestedOnly.id } },
  nestedSnapshot,
  async ({ member }) => ({ value: member.model.id }),
);
assert.equal(nestedResult.value, modelB.id);

const cycleGroup = {
  ...group,
  members: [
    {
      id: "gmr_00000000000000000000000004",
      ref: { type: "group", groupId },
      weight: 1,
      enabled: true,
    },
    group.members[1],
  ],
};
const cycleResult = await route(
  { target: { type: "group", groupId } },
  { ...snapshot, groups: [cycleGroup] },
  async ({ member }) => ({ value: member.model.id }),
);
assert.equal(cycleResult.value, modelB.id);
assert.equal(cycleResult.attempts[0].message, "cycle");

const depthGroups = [
  {
    ...group,
    members: [
      {
        id: "gmr_00000000000000000000000005",
        ref: { type: "group", groupId: "grp_00000000000000000000000001" },
        weight: 1,
        enabled: true,
      },
    ],
  },
  {
    ...group,
    id: "grp_00000000000000000000000001",
    slug: "depth-two",
    members: [
      {
        id: "gmr_00000000000000000000000006",
        ref: { type: "group", groupId: "grp_00000000000000000000000002" },
        weight: 1,
        enabled: true,
      },
    ],
  },
  {
    ...group,
    id: "grp_00000000000000000000000002",
    slug: "depth-three",
    members: [
      {
        id: "gmr_00000000000000000000000007",
        ref: { type: "group", groupId: "grp_00000000000000000000000003" },
        weight: 1,
        enabled: true,
      },
    ],
  },
  {
    ...group,
    id: "grp_00000000000000000000000003",
    slug: "depth-four",
    members: [group.members[1]],
  },
];
const depthError = await route(
  { target: { type: "group", groupId } },
  { ...snapshot, groups: depthGroups },
  async ({ member }) => ({ value: member.model.id }),
).then(
  () => null,
  (error) => error,
);
assert.ok(depthError instanceof RoutingError);
assert.equal(depthError.code, "no_eligible_members");
assert.equal(depthError.details.attempts[0].message, "nesting_limit");

const corrupt = RoutingGroup.safeParse({ ...group, members: [] });
assert.equal(corrupt.success, false);
const persisted = RoutingStatePersisted.safeParse({
  schemaVersion: "0.3",
  memberCooldown: {},
  keyCooldown: {},
  sticky: {},
});
assert.equal(persisted.success, true);

const stopped = await route({ target: { type: "group", groupId } }, snapshot, async () => {
  throw Object.assign(new Error("invalid request"), { status: 400 });
}).then(
  () => null,
  (error) => error,
);
assert.ok(stopped instanceof RoutingError);
assert.equal(stopped.code, "routing_exhausted");
assert.equal(stopped.details.errorClass, "invalid_request");
assert.equal(stopped.details.attempts.length, 1);

const rotateGroup = {
  ...group,
  strategy: "rotate",
  members: [group.members[0], { ...group.members[1], weight: 3 }],
};
const rotateSnapshot = { ...snapshot, groups: [rotateGroup] };
const rotateRuntime = new RoutingRuntime();
const rotated = [];
for (let index = 0; index < 3; index += 1) {
  const rotatedResult = await rotateRuntime.route(
    { target: { type: "group", groupId } },
    rotateSnapshot,
    async ({ member }) => ({ value: member.model.wireId }),
  );
  rotated.push(rotatedResult.value);
}
assert.deepEqual(rotated, ["model-a", "model-b", "model-b"]);
assert.equal(rotateRuntime.rotateCursor.get(groupId), 3);

const cooledProvider = {
  ...snapshot.providers[0],
  apiKeys: [{ id: "key_00000000000000000000000000", secretRef: "vault://test", enabled: true }],
};
const cooledSnapshot = { ...snapshot, providers: [cooledProvider, snapshot.providers[1]] };
const cooledRuntime = new RoutingRuntime({
  now: () => now,
  state: {
    schemaVersion: "0.3",
    memberCooldown: {},
    keyCooldown: { [cooledProvider.apiKeys[0].id]: "2026-01-01T00:01:00.000Z" },
    sticky: {},
  },
});
let cooledMemberCalls = 0;
const cooledResult = await cooledRuntime.route(
  { target: { type: "group", groupId } },
  cooledSnapshot,
  async ({ member }) => {
    cooledMemberCalls += 1;
    return { value: member.model.wireId };
  },
);
assert.equal(cooledResult.value, "model-b");
assert.equal(cooledMemberCalls, 1);
assert.equal(cooledResult.attempts[0].message, "key_cooldown");

console.log(
  JSON.stringify({
    ok: true,
    steps: [
      "expand",
      "failover",
      "nested-group",
      "cycle",
      "depth-limit",
      "stop-non-failover",
      "weighted-rotate",
      "key-cooldown",
    ],
  }),
);
