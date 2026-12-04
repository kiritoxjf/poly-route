/** Local JSON config store — file-adapter interface (Android/RN-safe). */

import {
  AppConfig,
  type Assistant,
  AssistantsFile,
  GroupsFile,
  type Model,
  ModelsFile,
  type Plugin,
  PluginsFile,
  type Provider,
  ProvidersFile,
  type RoutingGroup,
  RoutingStatePersisted,
  type RoutingStatePersisted as RoutingStatePersistedT,
  SCHEMA_VERSION,
  type Skill,
  SkillsFile,
  SyncPackage,
} from "./schema.js";
import {
  type ConfigSnapshot,
  scanSecrets,
  type ValidationIssue,
  validateConfig,
  validateSyncPackage,
} from "./validate.js";

export type FileAdapter = {
  readText(path: string): Promise<string | null>;
  writeText(path: string, content: string): Promise<void>;
  /** Atomic write: write temp then rename. Desktop should implement properly. */
  writeAtomic?(path: string, content: string): Promise<void>;
  mkdir?(path: string): Promise<void>;
  list?(path: string): Promise<string[]>;
};

export type StorePaths = {
  config: string;
  providers: string;
  models: string;
  groups: string;
  assistants: string;
  skills: string;
  plugins: string;
  routingState: string;
};

export const DEFAULT_STORE_FILES: StorePaths = {
  config: "config.json",
  providers: "providers.json",
  models: "models.json",
  groups: "groups.json",
  assistants: "assistants.json",
  skills: "skills.json",
  plugins: "plugins.json",
  routingState: "state/routing.json",
};

async function writeJson(fs: FileAdapter, path: string, value: unknown): Promise<void> {
  const text = JSON.stringify(value, null, 2);
  if (fs.writeAtomic) {
    await fs.writeAtomic(path, text);
  } else {
    await fs.writeText(path, text);
  }
}

async function readJson<T>(
  fs: FileAdapter,
  path: string,
  schema: { parse: (v: unknown) => T },
): Promise<T | null> {
  const raw = await fs.readText(path);
  if (raw == null) return null;
  return schema.parse(JSON.parse(raw));
}

function emptyEntityFile<T>() {
  return { schemaVersion: SCHEMA_VERSION, items: [] as T[] };
}

export class ConfigStore {
  private providers: Provider[] = [];
  private models: Model[] = [];
  private groups: RoutingGroup[] = [];
  private assistants: Assistant[] = [];
  private skills: Skill[] = [];
  private plugins: Plugin[] = [];
  private routingState: RoutingStatePersistedT = {
    schemaVersion: SCHEMA_VERSION,
    memberCooldown: {},
    keyCooldown: {},
    sticky: {},
  };
  private config: AppConfig | null = null;

  constructor(
    private readonly fs: FileAdapter,
    private readonly paths: StorePaths = DEFAULT_STORE_FILES,
  ) {}

  async load(): Promise<ValidationIssue[]> {
    const cfg = await readJson(this.fs, this.paths.config, AppConfig);
    this.config = cfg;

    this.providers = (await readJson(this.fs, this.paths.providers, ProvidersFile))?.items ?? [];
    this.models = (await readJson(this.fs, this.paths.models, ModelsFile))?.items ?? [];
    this.groups = (await readJson(this.fs, this.paths.groups, GroupsFile))?.items ?? [];
    this.assistants = (await readJson(this.fs, this.paths.assistants, AssistantsFile))?.items ?? [];
    this.skills = (await readJson(this.fs, this.paths.skills, SkillsFile))?.items ?? [];
    this.plugins = (await readJson(this.fs, this.paths.plugins, PluginsFile))?.items ?? [];

    const rs = await readJson(this.fs, this.paths.routingState, RoutingStatePersisted);
    if (rs) this.routingState = rs;

    return validateConfig(this.snapshot());
  }

  snapshot(): ConfigSnapshot {
    return {
      providers: this.providers,
      models: this.models,
      groups: this.groups,
      assistants: this.assistants,
      skills: this.skills,
      plugins: this.plugins,
    };
  }

  getRoutingState(): RoutingStatePersistedT {
    return this.routingState;
  }

  async saveAll(): Promise<ValidationIssue[]> {
    const issues = validateConfig(this.snapshot());
    if (issues.length > 0) return issues;

    const now = new Date().toISOString();
    if (!this.config) {
      this.config = {
        schemaVersion: SCHEMA_VERSION,
        createdAt: now,
        updatedAt: now,
      };
    } else {
      this.config = { ...this.config, updatedAt: now };
    }

    await writeJson(this.fs, this.paths.config, this.config);
    await writeJson(this.fs, this.paths.providers, {
      ...emptyEntityFile<Provider>(),
      items: this.providers,
    });
    await writeJson(this.fs, this.paths.models, {
      ...emptyEntityFile<Model>(),
      items: this.models,
    });
    await writeJson(this.fs, this.paths.groups, {
      ...emptyEntityFile<RoutingGroup>(),
      items: this.groups,
    });
    await writeJson(this.fs, this.paths.assistants, {
      ...emptyEntityFile<Assistant>(),
      items: this.assistants,
    });
    await writeJson(this.fs, this.paths.skills, {
      ...emptyEntityFile<Skill>(),
      items: this.skills,
    });
    await writeJson(this.fs, this.paths.plugins, {
      ...emptyEntityFile<Plugin>(),
      items: this.plugins,
    });
    await writeJson(this.fs, this.paths.routingState, this.routingState);
    return [];
  }

  setSnapshot(snap: ConfigSnapshot): ValidationIssue[] {
    this.providers = snap.providers;
    this.models = snap.models;
    this.groups = snap.groups;
    this.assistants = snap.assistants;
    this.skills = snap.skills;
    this.plugins = snap.plugins;
    return validateConfig(this.snapshot());
  }

  setRoutingState(state: RoutingStatePersistedT): void {
    this.routingState = RoutingStatePersisted.parse(state);
  }

  /** Build SyncPackage for export (MVP: no secrets). */
  exportPackage(sourceDeviceId?: string): {
    pkg: SyncPackage;
    issues: ValidationIssue[];
  } {
    const pkg: SyncPackage = {
      schemaVersion: SCHEMA_VERSION,
      exportedAt: new Date().toISOString(),
      sourceDeviceId: sourceDeviceId as SyncPackage["sourceDeviceId"],
      payload: {
        providers: this.providers,
        models: this.models,
        groups: this.groups,
        assistants: this.assistants,
        skills: this.skills,
        plugins: this.plugins,
      },
    };
    const parsed = SyncPackage.parse(pkg);
    const issues = [...validateSyncPackage(parsed), ...scanSecrets(parsed.payload)];
    return { pkg: parsed, issues };
  }

  /** Replace config from SyncPackage after validation. */
  importPackage(raw: unknown): ValidationIssue[] {
    const pkg = SyncPackage.parse(raw);
    const issues = [...validateSyncPackage(pkg), ...scanSecrets(pkg.payload)];
    if (issues.length > 0) return issues;
    return this.setSnapshot(pkg.payload);
  }
}

/** In-memory FileAdapter for tests / RN preview. */
export function memoryAdapter(
  initial: Record<string, string> = {},
): FileAdapter & { files: Map<string, string> } {
  const files = new Map(Object.entries(initial));
  return {
    files,
    async readText(path) {
      return files.get(path) ?? null;
    },
    async writeText(path, content) {
      files.set(path, content);
    },
    async writeAtomic(path, content) {
      files.set(path, content);
    },
  };
}
