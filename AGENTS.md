# PolyRoute — agent notes

Read first:

1. [`docs/HANDOFF.md`](docs/HANDOFF.md) — current status & next step
2. [`docs/conventions.md`](docs/conventions.md) — project / code / docs standards (confirmed)

Rules of thumb:

- Minimal diffs; don't re-litigate locked decisions in HANDOFF.
- `packages/core` must stay RN-safe (no direct `node:fs`).
- `rotateCursor` is memory-only; persist only cooldowns + sticky.
- Docs: Chinese. Code identifiers / comments / commits: English.
- Format & lint with Biome (`pnpm check`).
- Commits: Conventional Commits (EN); Husky + commitlint enforce on `commit-msg`.
