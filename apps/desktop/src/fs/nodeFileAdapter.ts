/** Node.js FileAdapter — atomic write via temp + rename. Desktop only. */

import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import type { FileAdapter } from "@polyroute/core";

export type NodeFileAdapterOptions = {
  /** Absolute directory that relative store paths resolve against. */
  rootDir: string;
};

function resolveUnder(rootDir: string, rel: string): string {
  const abs = join(rootDir, rel);
  if (!abs.startsWith(rootDir)) {
    throw new Error(`path escapes root: ${rel}`);
  }
  return abs;
}

export function createNodeFileAdapter(opts: NodeFileAdapterOptions): FileAdapter {
  const { rootDir } = opts;

  return {
    async readText(path) {
      try {
        return await readFile(resolveUnder(rootDir, path), "utf8");
      } catch (err) {
        const e = err as NodeJS.ErrnoException;
        if (e.code === "ENOENT") return null;
        throw err;
      }
    },

    async writeText(path, content) {
      const abs = resolveUnder(rootDir, path);
      await mkdir(dirname(abs), { recursive: true });
      await writeFile(abs, content, "utf8");
    },

    async writeAtomic(path, content) {
      const abs = resolveUnder(rootDir, path);
      await mkdir(dirname(abs), { recursive: true });
      const tmp = `${abs}.${process.pid}.${Date.now()}.tmp`;
      await writeFile(tmp, content, "utf8");
      await rename(tmp, abs);
    },

    async mkdir(path) {
      await mkdir(resolveUnder(rootDir, path), { recursive: true });
    },
  };
}
