/** Node FileAdapter for gateway-stub / smoke (pure ESM, no TS). */

import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";

/**
 * @param {string} rootDir
 * @returns {import("@polyroute/core").FileAdapter}
 */
export function createNodeFileAdapter(rootDir) {
  function resolveUnder(rel) {
    const abs = join(rootDir, rel);
    if (!abs.startsWith(rootDir)) {
      throw new Error(`path escapes root: ${rel}`);
    }
    return abs;
  }

  return {
    async readText(path) {
      try {
        return await readFile(resolveUnder(path), "utf8");
      } catch (err) {
        if (err && /** @type {NodeJS.ErrnoException} */ (err).code === "ENOENT") {
          return null;
        }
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
