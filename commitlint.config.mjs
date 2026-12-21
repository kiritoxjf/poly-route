// 提交格式：<type>(<scope>): <subject>，scope 可选；subject 精炼，不超过 50 字符。
// Commit format: <type>(<scope>): <subject>, optional scope; keep the subject concise (<= 50 chars).
// 合法示例：feat(provider): 新增远程 magpie 供应商接入 / feat(provider): add remote magpie provider。
// Valid example: feat(provider): add remote magpie provider / feat(provider): 新增远程 magpie 供应商接入。
// 非法示例：更新代码、fix bug、Feature: Add admin。
// Invalid examples: 更新代码, fix bug, Feature: Add admin.
const config = {
  extends: ["@commitlint/config-conventional"],
  rules: {
    "body-max-line-length": [2, "always", 120],
    "header-max-length": [2, "always", 100],
    "subject-case": [0],
    "subject-empty": [2, "never"],
    "subject-full-stop": [2, "never", "."],
    "subject-max-length": [2, "always", 50],
    "subject-min-length": [2, "always", 2],
    "type-case": [2, "always", "lower-case"],
    "type-empty": [2, "never"],
    "type-enum": [
      2,
      "always",
      [
        "feat",
        "fix",
        "docs",
        "style",
        "refactor",
        "perf",
        "test",
        "build",
        "ci",
        "chore",
        "revert",
      ],
    ],
  },
}

export default config
