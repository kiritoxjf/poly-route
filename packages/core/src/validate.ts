/** Cross-entity invariants (data-model-v0.3 §5–§6) + secret scan. */

import type {
  Assistant,
  Model,
  Plugin,
  Provider,
  RoutingGroup,
  Skill,
  SyncPackage,
} from "./schema.js";

export type ValidationIssue = {
  code:
    | "E_DUP_ID"
    | "E_DUP_WIRE"
    | "E_DUP_SLUG"
    | "E_REF_MISSING"
    | "E_GROUP_DEPTH"
    | "E_GROUP_CYCLE"
    | "E_EMPTY_GROUP"
    | "E_SECRET_LEAK";
  path: string;
  message: string;
};

export type ConfigSnapshot = {
  providers: Provider[];
  models: Model[];
  groups: RoutingGroup[];
  assistants: Assistant[];
  skills: Skill[];
  plugins: Plugin[];
};

function indexById<T extends { id: string }>(
  items: T[],
  path: string,
  issues: ValidationIssue[],
): Map<string, T> {
  const map = new Map<string, T>();
  for (const item of items) {
    if (map.has(item.id)) {
      issues.push({
        code: "E_DUP_ID",
        path: `${path}/${item.id}`,
        message: `duplicate id ${item.id}`,
      });
    } else {
      map.set(item.id, item);
    }
  }
  return map;
}

function assertGroupNesting(
  groups: Map<string, RoutingGroup>,
  parentGroupId: string,
  childGroupId: string,
  depth: number,
  path: Set<string>,
  issues: ValidationIssue[],
  issuePath: string,
): void {
  if (depth > 3) {
    issues.push({
      code: "E_GROUP_DEPTH",
      path: issuePath,
      message: `nesting depth > 3 at ${childGroupId}`,
    });
    return;
  }
  if (childGroupId === parentGroupId || path.has(childGroupId)) {
    issues.push({
      code: "E_GROUP_CYCLE",
      path: issuePath,
      message: `cycle involving ${childGroupId}`,
    });
    return;
  }
  const child = groups.get(childGroupId);
  if (!child) {
    issues.push({
      code: "E_REF_MISSING",
      path: issuePath,
      message: `group ${childGroupId} not found`,
    });
    return;
  }
  path.add(childGroupId);
  for (const m of child.members) {
    if (m.ref.type === "group") {
      assertGroupNesting(
        groups,
        parentGroupId,
        m.ref.groupId,
        depth + 1,
        path,
        issues,
        `${issuePath}/members/${m.id}`,
      );
    }
  }
  path.delete(childGroupId);
}

/** I1–I5, I9 + nesting. Chat/Message (I6–I7) checked by callers that have chats. */
export function validateConfig(snapshot: ConfigSnapshot): ValidationIssue[] {
  const issues: ValidationIssue[] = [];
  const providers = indexById(snapshot.providers, "providers", issues);
  const models = indexById(snapshot.models, "models", issues);
  const groups = indexById(snapshot.groups, "groups", issues);
  const assistants = indexById(snapshot.assistants, "assistants", issues);
  const skills = indexById(snapshot.skills, "skills", issues);
  const plugins = indexById(snapshot.plugins, "plugins", issues);

  // I2: Model.providerId + unique (providerId, wireId)
  const wireKeys = new Set<string>();
  for (const m of snapshot.models) {
    if (!providers.has(m.providerId)) {
      issues.push({
        code: "E_REF_MISSING",
        path: `models/${m.id}/providerId`,
        message: `provider ${m.providerId} not found`,
      });
    }
    const wk = `${m.providerId}::${m.wireId}`;
    if (wireKeys.has(wk)) {
      issues.push({
        code: "E_DUP_WIRE",
        path: `models/${m.id}/wireId`,
        message: `duplicate (providerId, wireId) ${wk}`,
      });
    }
    wireKeys.add(wk);
  }

  // I9: unique slug
  const slugs = new Set<string>();
  for (const g of snapshot.groups) {
    if (slugs.has(g.slug)) {
      issues.push({
        code: "E_DUP_SLUG",
        path: `groups/${g.id}/slug`,
        message: `duplicate slug ${g.slug}`,
      });
    }
    slugs.add(g.slug);

    if (g.members.length === 0) {
      issues.push({
        code: "E_EMPTY_GROUP",
        path: `groups/${g.id}/members`,
        message: "group has no members",
      });
    }

    // I3 + I4 nesting
    for (const m of g.members) {
      if (m.ref.type === "model") {
        if (!models.has(m.ref.modelId)) {
          issues.push({
            code: "E_REF_MISSING",
            path: `groups/${g.id}/members/${m.id}`,
            message: `model ${m.ref.modelId} not found`,
          });
        }
      } else {
        assertGroupNesting(
          groups,
          g.id,
          m.ref.groupId,
          1,
          new Set([g.id]),
          issues,
          `groups/${g.id}/members/${m.id}`,
        );
      }
    }
  }

  for (const a of snapshot.assistants) {
    if (a.defaultTarget.type === "model") {
      if (!models.has(a.defaultTarget.modelId)) {
        issues.push({
          code: "E_REF_MISSING",
          path: `assistants/${a.id}/defaultTarget`,
          message: `model ${a.defaultTarget.modelId} not found`,
        });
      }
    } else if (!groups.has(a.defaultTarget.groupId)) {
      issues.push({
        code: "E_REF_MISSING",
        path: `assistants/${a.id}/defaultTarget`,
        message: `group ${a.defaultTarget.groupId} not found`,
      });
    }
    for (const sid of a.enabledSkillIds) {
      if (!skills.has(sid)) {
        issues.push({
          code: "E_REF_MISSING",
          path: `assistants/${a.id}/enabledSkillIds`,
          message: `skill ${sid} not found`,
        });
      }
    }
    for (const pid of a.enabledPluginIds) {
      if (!plugins.has(pid)) {
        issues.push({
          code: "E_REF_MISSING",
          path: `assistants/${a.id}/enabledPluginIds`,
          message: `plugin ${pid} not found`,
        });
      }
    }
  }

  // silence unused maps when empty
  void assistants;

  return issues;
}

export function validateSyncPackage(pkg: SyncPackage): ValidationIssue[] {
  return validateConfig(pkg.payload);
}

/** High-confidence secret patterns (sync-mvp §3.3). Hit → block. */
const SECRET_BLOCK: RegExp[] = [
  /\bsk-[A-Za-z0-9]{20,}\b/,
  /\bsk-ant-[A-Za-z0-9-]{20,}\b/,
  /\bAIza[0-9A-Za-z\-_]{20,}\b/,
  /\bxoxb-[0-9A-Za-z-]{20,}\b/,
  /\bghp_[A-Za-z0-9]{20,}\b/,
  /\bgithub_pat_[A-Za-z0-9_]{20,}\b/,
  /\bBearer\s+[A-Za-z0-9\-._~+/]+=*/,
  /(?:api[_-]?key|token|secret)=(?!REDACTED)[^&\s"']{8,}/i,
];

export function scanSecrets(value: unknown, path = "$"): ValidationIssue[] {
  const issues: ValidationIssue[] = [];
  walk(value, path, issues);
  return issues;
}

function walk(value: unknown, path: string, issues: ValidationIssue[]): void {
  if (typeof value === "string") {
    for (const re of SECRET_BLOCK) {
      if (re.test(value)) {
        issues.push({
          code: "E_SECRET_LEAK",
          path,
          message: `possible secret matched ${re.source}`,
        });
        break;
      }
    }
    return;
  }
  if (Array.isArray(value)) {
    for (let i = 0; i < value.length; i++) {
      walk(value[i], `${path}[${i}]`, issues);
    }
    return;
  }
  if (value && typeof value === "object") {
    for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
      walk(v, `${path}.${k}`, issues);
    }
  }
}
