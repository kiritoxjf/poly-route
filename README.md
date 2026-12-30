# PolyRoute

**English** | [简体中文](./README.zh-CN.md)

[![Status](https://img.shields.io/badge/status-M2%20in%20progress-blue)](#current-status)
[![Platforms](https://img.shields.io/badge/platform-iOS%20%7C%20Android-black)](#tech-stack)
[![Core](https://img.shields.io/badge/core-Rust-orange)](#tech-stack)
[![UI](https://img.shields.io/badge/UI-Flutter-02569B)](#tech-stack)
[![License](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](#license)

> **Mobile-first multi-model routing and on-device agent workspace.**

PolyRoute unifies every model source a user pays for — API keys, coding plans, subscription accounts, and remote magpie gateways — into a single routable, failover-capable, quota-aware model pool, and provides an on-device agent chat experience with MCP tool calling on phones and tablets.

> [!NOTE]
> **Current status: M2 — Provider & Chat MVP in progress.** M0 design and the M1 skeleton are done.
> The landed slice is an encrypted vault, SQLite, experimental Cursor sign-in, model catalog, and Cursor streaming chat.
> Multi-provider routing and quota windows are not done.
> This README is the product and architecture baseline. Engineering rules live in [AGENTS.md](./AGENTS.md).

## Table of Contents

- [Current Status](#current-status)
- [Overview](#overview)
- [Relationship with magpie](#relationship-with-magpie)
- [Design Principles](#design-principles)
- [Scope](#scope)
- [Features](#features)
  - [Provider & Credential Management](#provider--credential-management)
  - [Subscription Account Pools on Mobile](#subscription-account-pools-on-mobile)
  - [Routing Groups & Failover](#routing-groups--failover)
  - [Remote magpie Integration](#remote-magpie-integration)
  - [On-Device Agent Chat](#on-device-agent-chat)
  - [MCP & Built-in Tools](#mcp--built-in-tools)
  - [Usage, Quotas & Cost](#usage-quotas--cost)
  - [Privacy Masking (Phased)](#privacy-masking-phased)
  - [Backup, Sync & Import](#backup-sync--import)
- [Architecture](#architecture)
- [Key Design](#key-design)
- [Tech Stack](#tech-stack)
- [Project Structure](#project-structure)
- [Getting Started](#getting-started)
- [Roadmap](#roadmap)
- [Testing](#testing)
- [Risks & Open Questions](#risks--open-questions)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [License](#license)

## Current Status

- **Milestone:** M2 — Provider & Chat MVP in progress. M0 and M1 are done.
- **Repository contents:** `README.md`, `README.zh-CN.md`, `AGENTS.md`, `DESIGN.md`, `docs/` (design, specs, ADRs), Rust workspace (`rust/`), Flutter app (`app/`, with the 5-tab themed navigation shell, startup handshake and blocking error screen, diagnostics echo, and About/open-source licenses page), FRB bridge + dev CLI, CI workflow (`.github/workflows/`), Husky/commitlint (`package.json`, `.husky/`), tooling scripts (`tools/`)
- **Landed M2 slice:** SQLite schema v12 + AES-256-GCM encrypted vault, Core init with data dir/master key from platform secure storage, experimental Cursor subscription sign-in (system-browser PKCE + polling), encrypted token storage, remote model catalog fetch/cache, model enable/disable, default model selection, custom API-key providers (OpenAI Chat, OpenAI Responses, Anthropic Messages, Gemini) and built-in API-key presets (ChatGPT, OpenAI, Anthropic, Gemini, DeepSeek, Kimi, GLM, MiniMax, Qwen, OpenRouter, Ollama, LM Studio) with save-then-fetch models and manual model IDs on fetch failure, models.dev metadata enrichment with a 24-hour cache and an offline seed, and streaming chat for Cursor and API-key providers with persisted conversations/messages, Cursor multi-turn context, stream cancel, collapsed reasoning, per-turn model, duration, and upstream token counts, and a usage ledger with today / 7-day / 30-day totals, cache reads, a daily token trend, provider/model/account breakdown, and recent requests. Remaining M2 items are listed under [Roadmap](#roadmap). Cursor limits are recorded in [docs/compat/cursor.md](./docs/compat/cursor.md).
- Add providers from **+ Add provider** at the top-right of the main content. That opens Add provider, split into Subscription and API sections. The Subscription section lists Cursor and starts subscription sign-in. The API section lists built-in presets (ChatGPT, OpenAI, Anthropic, Gemini, DeepSeek, Kimi, GLM, MiniMax, Qwen, OpenRouter, Ollama, LM Studio). **+ Custom provider** stays at the top-right of the page. Choosing a preset prefills the name, protocol, and Base URL; the user enters an API key (optional for Ollama and LM Studio) before models are fetched. ChatGPT is an OpenAI API-key preset, not a ChatGPT subscription sign-in. Each preset shows its official logo for identification only. Custom provider opens an API-key form (name, protocol, Base URL, masked key, model IDs). Keys go only into the vault. Public endpoints must use HTTPS; HTTP is allowed only for an explicitly confirmed local/LAN address. Each provider card has an enable switch, then a chevron, on the right. Each provider card uses two text lines. A subscription provider shows a Subscription tag after its name and the plan name at the end of the first line; the second line is the account email or username and the model count. API-key providers show the masked key at the end of the first line. Tap a provider card to open its detail page, where you can add or remove accounts (at least one account remains), see each subscription account's usage and remaining balance inside that account row, and enable or disable model groups with a Switch. Different context windows appear as separate model rows named like `Grok 4.7 @ 256k`, a multiplier tag follows the name when Cursor provides it, and API-key models show the models.dev USD price per million tokens when that price is known. Choose the default model from the enabled list in Chat, where labels include the provider name. See the [model selection rules](./docs/design/screens-and-flows.md#37-对话与流式回复).
- **Next milestone:** Complete M2 Provider & Chat MVP

## Overview

PolyRoute sits where a mobile AI client, a multi-provider router, and an agent runtime meet:

- **One pool for every model source:** vendor API keys, coding plans sold as keys, OAuth subscription accounts (where feasible on mobile), local/LAN endpoints, and remote magpie gateways.
- **Routing that keeps working:** routing groups, quota-aware selection, cooldowns, session affinity, and failover — so an exhausted account or rate limit does not interrupt the agent.
- **Agent on the device:** streaming chat, reasoning display, tool-calling loops, MCP tools, approval prompts, cancellation, context compaction, and durable local sessions.
- **Mobile-safe by design:** no daemon assumptions, secrets in OS secure storage, explicit consent for cleartext LAN traffic and side-effectful tools.

## Relationship with magpie

[magpie](https://github.com/yetone/magpie) by yetone is a desktop/server AI agent gateway: it pools Claude, ChatGPT, Copilot, GLM Coding Plan, Kimi Code, API keys, and local models behind a local gateway (`127.0.0.1:3425`), and provides routing groups, failover, quota tracking, privacy masking, and MCP routing for dozens of CLI agents.

PolyRoute aims for comparable provider management, account-pool, and routing capabilities while adding **mobile on-device agent chat**. It is **not a fork or secondary development of magpie**:

- magpie is a Go desktop/server app that relies on local `claude`/`codex` binaries, OS keychains, a Bun plugin runtime, a persistent localhost gateway, and rewriting desktop agent config files — assumptions that do not hold on iOS/Android.
- PolyRoute is an independent implementation built with **Flutter + Rust Core**, following a clean-room approach: it references public documentation, protocols, and behavioral semantics only, without copying magpie's Go code, UI copy, or brand assets.
- Compatibility lives at the **protocol and data layers**:
  - PolyRoute can consume a **remote magpie** instance as an upstream provider (OpenAI/Anthropic/Gemini-compatible endpoints plus optional management APIs).
  - Provider, model catalog, and routing-group concepts stay aligned with magpie; importing magpie's encrypted backups is planned in phases.
  - PolyRoute's own core interfaces follow compatible protocols so they can be exposed to other clients if needed later.

PolyRoute is not affiliated with the yetone/magpie project or its author. "magpie" is used only to describe the compatibility target.

## Design Principles

1. **Mobile-first** — the core runs as a library inside the app process; no persistent daemon or localhost gateway is assumed.
2. **Single source of truth in Rust** — business logic, state machines, networking, and storage live in Rust Core; Flutter handles UI, platform capabilities, and lifecycle adaptation only.
3. **Streaming and cancellation everywhere** — every model request, agent loop, and tool call supports streaming, cancellation, timeouts, and incremental persistence.
4. **Least exposure for secrets** — credentials live only in OS secure storage or an encrypted vault; never in logs, crash reports, plaintext SQLite, or Flutter business state.
5. **Secure defaults** — tool calls require confirmation by default; `web_fetch`/MCP block SSRF by default; cleartext HTTP is allowed only for explicitly enabled LAN scenarios.
6. **Compatible, not copied** — behavior is aligned with magpie through protocol documentation and compatibility tests, never by copying its source.
7. **Honest capability boundaries** — subscription support varies by vendor; unsupported or high-risk paths are clearly labeled and isolated rather than presented as official support.

## Scope

### Goals (v1)

- Manage diverse model sources: preset/custom API-key providers, multiple keys, subscription accounts (per-vendor feasibility), local/LAN endpoints, and remote magpie.
- magpie-comparable provider management: model-list fetching and refresh, `models.dev` metadata enrichment, model exposure selection, fallbacks, multiple keys/accounts, proxies, weights and caps, enable/disable, connectivity tests.
- Routing groups and failover: `order` / `rotate` / `usage` / `smart` modes, `stays` affinity, quotas and cooldowns, nested groups.
- On-device agent chat: multi-turn sessions, streaming replies, reasoning display, tool-calling loops, context compaction, attachments (images/text/files via picker).
- MCP tools over Streamable HTTP (and legacy HTTP+SSE), OAuth sign-in, tool approval policies, namespaced tools.
- Built-in mobile tools: web search, web fetch, file reading via picker, clipboard, system share, notifications.
- Usage and quotas: token/cost accounting, request logs, routing decision traces, subscription quota windows.
- Remote magpie integration: model discovery and chat as a provider; optional remote quota/usage reads, remote MCP Hub, and read-only management API.
- Encrypted backup/restore; phased WebDAV/S3/GitHub sync and magpie backup import.
- Phased privacy masking (rule-based, then optional on-device model).

### Non-goals (v1)

- No forking, embedding, or translating magpie source code.
- No desktop agent config rewriting (Claude Code/Codex/OpenCode CLI configs), WSL, Docker, menu-bar app, or terminal session restore.
- No Bun plugin runtime; mobile extensions use **MCP + native tool adapters** only.
- No long-lived localhost gateway exposed from the phone (the core interface is in-process FFI; a dev CLI or future optional foreground gateway will be evaluated separately).
- No on-device local LLM inference (a local inference server can still be added as a provider later).
- No bypassing vendor quotas, rate limits, or paywalls; no subscription credential export or account sharing.
- No team collaboration, multi-tenancy, or hosted cloud service.

## Features

### Provider & Credential Management

PolyRoute mirrors magpie's provider-management mental model and adapts it to mobile UX.

| Capability | Design |
| --- | --- |
| Provider types | `api_key` (presets/custom OpenAI- or Anthropic-compatible, Gemini, etc.), `subscription` (OAuth/device flow per vendor), `magpie_remote` (remote magpie gateway), `local_endpoint` (LAN/self-hosted OpenAI-compatible server) |
| Presets & custom | Built-in presets (Anthropic, OpenAI, Gemini, DeepSeek, Kimi, GLM, MiniMax, Qwen, OpenRouter, Ollama, LM Studio, etc.); custom `base_url`, protocol shape, extra headers, icon |
| Multiple keys | Multiple keys/accounts per provider with labels, enable/disable, ordering, weights, per-key proxy, spend/quota caps, status, and last error |
| Model catalog | Prefer fetching from vendor APIs; enrich with [models.dev](https://models.dev) for display names, reasoning levels, context window, max output, modalities, and pricing; manual refresh, cache, offline seed; selectable exposed models and fallback lists |
| Connectivity tests | Test auth/connectivity by model or lightweight endpoint; classify errors (auth, network, rate limit, insufficient balance) |
| Proxy & network | HTTP/SOCKS proxy per provider/account; TLS on by default; cleartext LAN requires explicit opt-in |
| Import | Phased support for importing providers/settings from magpie encrypted backups (no subscription sign-ins) and importing remote magpie connection info via deep link/QR code |
| Sensitive operations | Keys written only to the encrypted vault; UI shows masked values; exports exclude keys unless the user explicitly chooses an encrypted backup with keys |

Model identifiers use `provider/model` (remote magpie model IDs are stored as returned by magpie); routing groups are addressed as `group/<id>`.

### Subscription Account Pools on Mobile

This is the biggest mobile-specific difference. The rule: **isolated adapters + capability matrix + risk disclosure + remote bridge fallback**.

| Type | Mobile strategy | Notes and risks |
| --- | --- | --- |
| API keys / coding plans (GLM, Kimi Code, MiniMax Coding Plan, etc.) | Native support | Managed per key; display vendor usage/quota windows when official APIs exist, otherwise local token/cost estimates with a clear label |
| ChatGPT / Codex subscription | Native OAuth adapter (experimental) | Sign in via system browser, supporting manual code paste or device-code flow; calls ChatGPT backend Responses API. Unofficial client usage; requires explicit risk disclosure and a feature flag |
| GitHub Copilot | Native GitHub Device Flow + Copilot token exchange (experimental) | Multi-account support; respects the user's own Copilot plan limits |
| Claude Pro/Max | **Not native; provided via remote magpie** | magpie documents that Anthropic classifies third-party agent system prompts as third-party traffic, so magpie drives the real local `claude` binary and bridges tools over MCP. Mobile cannot reliably run that binary; PolyRoute will not spoof or bypass it. Users run magpie on a desktop/NAS and use its Claude pool through remote magpie |
| Gemini Code Assist / Antigravity | Deferred / experimental; prefer remote magpie | Depends on Google Cloud projects and account restrictions; native OAuth on mobile carries high compliance risk |
| Grok / Qoder / Devin / Cursor, etc. | Adapter-by-adapter as needed; prefer remote magpie | Vendor APIs and sign-in flows differ widely; kept as pluggable, experimental-by-default adapters |
| Remote magpie | Native support | One remote magpie exposes its subscription accounts, routing groups, and model pool; optional reads of quotas and accounts via gateway APIs |

Shared account-pool design:

- **Unified `Account` abstraction:** belongs to a `Provider`; credential type is `api_key` or `oauth`; carries label, enabled state, proxy, weight/cap, cooldown state, and last-used time.
- **Sign-in flows:**
  - Prefer the system browser (iOS `ASWebAuthenticationSession` / Android Custom Tabs) or device-code flow; never collect vendor passwords in an embedded WebView.
  - Because iOS may suspend an app's loopback listener in the background, default to "open authorization page in browser + paste code back into the app" or device-code flows (similar to magpie's management API sign-in design).
  - OAuth token refresh is serialized in Rust Core (single-flight per account); refreshed tokens are written back to secure storage; refresh failures mark an account as needing re-login without deleting it automatically.
- **Account selection and quotas:**
  - Support 5-hour/daily/weekly/monthly quota windows (from vendor usage APIs or local estimates), recording reset times.
  - Support 90%/98% thresholds, cooldowns (rate limit/failure), account affinity (keep a conversation on the account that answered), and manual pinning.
  - Remote magpie: display remote accounts and quotas via `GET /v1/magpie/accounts?models=1` and `GET /v1/magpie/quotas`, and target an account with `X-Magpie-Account: <pin>`; write-side management is disabled by default and only enabled when the user explicitly grants an admin key.
- **Compliance and app-store risk:** unofficial subscription adapters must be independently disableable/hideable and show a risk notice on first enable; no quota bypass, client spoofing, or account-sharing logic. Vendor terms and App Store/Play review impact must be evaluated separately when each adapter is proposed.

### Routing Groups & Failover

A routing group combines multiple models/accounts into one logical model for the on-device agent.

| Mode | Semantics | Phase |
| --- | --- | --- |
| `order` | Use in order; switch to the next on failure/exhaustion | M4 (first wave) |
| `rotate` | Move to the next member on each turn | M4 (first wave) |
| `usage` | Prefer the least-used member/account | M4 (first wave) |
| `smart` (quota-first) | Among accounts with remaining quota, prefer the one closest to reset to avoid wasting quota | M4/M5 |
| `pace` | Select by remaining weekly quota per hour until reset | M5 |
| `weight` | Smoothly distribute requests by weight | M5 |
| `fast` | Prefer members that recently had faster first-token and output speed | M5 |

Other semantics aligned with magpie:

- `stays`: `auto` / `session` / `turn` / `off` / `strict`; `strict` never switches automatically and returns errors directly.
- Routing groups can be nested; members can be `provider/model` or `provider/model#<account>`.
- `listed=no` hides underlying models represented by a group (only when client/agent model lists need it).
- Fallback models come after the provider's accounts and before resting accounts; resting accounts are never dropped and are retried only when they are the sole option.
- **Failover boundary:** automatically switch accounts/models **only before any visible delta has been emitted**. Once visible output or a tool call has started, a stream interruption saves partial output and surfaces an error/retry option instead of risking duplicate output. Tools with side effects are never automatically replayed after execution.
- Every request records its routing decision (candidates, exclusion reasons, actual attempts, latency, error class) in a "routing trace" view.
- Quotas/usage use integer units (tokens as `u64`, cost as micro-USD `i64`) to avoid floating-point drift; prices come from the model catalog and can be overridden.

### Remote magpie Integration

Remote magpie is a first-class provider type that reuses its gateway protocols:

- **Connection config:** name, base URL (`http(s)://host:3425`), gateway key (stored in the vault), optional proxy, TLS verification options; import connection info via QR code/deep link.
- **Model discovery:** `GET /v1/models` (including `display_name`, `owned_by`, reasoning levels, `context_window`, `max_output_tokens`, `modalities`); use `/v1/models?kind=...` when non-chat models are needed.
- **Chat requests:** prefer the endpoint matching the target model's native protocol (`/v1/chat/completions`, `/v1/responses`, `/v1/messages`, `/v1beta/models/...`) to minimize translation loss; fall back to the unified adapter when needed.
- **Observability (optional):**
  - `GET /api/hello` probes whether the peer is magpie and its version.
  - Send `X-Magpie-Session`; `GET /v1/magpie/route?session=<id>` retrieves routing decisions.
  - `GET /v1/magpie/quotas` and `GET /v1/magpie/accounts?models=1` display remote subscription quotas/accounts; `X-Magpie-Account: <pin>` pins an account.
  - `GET /v1/magpie/usage` / `/v1/magpie/usage/requests` display remote usage (subject to gateway-key permissions).
- **MCP Hub:** add remote magpie's `/mcp/magpie/hub` (or per-agent `/mcp/magpie/hub/{agent}`) as an MCP server to reuse tools from its Library (requires magpie's MCP router).
- **Management API (optional, read-only by default):** `/v1/magpie/admin/...` requires an admin gateway key (`local`/`any`). PolyRoute may read providers, routing groups, and account groups for display; writes and sign-in actions are disabled by default to avoid mobile misoperation and key sprawl.
- **Network & security:** LAN connections require magpie's "Share on local network" and a gateway key; an HTTPS reverse proxy is recommended; cleartext HTTP is enabled only for explicitly added private addresses; the gateway key is never sent to other hosts.

### On-Device Agent Chat

The agent runs locally on the phone/tablet (Rust Core); model requests can use local providers, subscription accounts, or remote magpie.

Core loop:

1. Assemble context: agent profile (system prompt/instructions, model or routing group, tool policy, MCP list, reasoning effort, max steps, compaction settings), session history, and attachments.
2. Send a streaming request through the routing layer and push canonical events to Flutter in real time (text deltas, reasoning deltas, tool-call argument deltas, usage, routing decisions, errors).
3. When the model returns tool calls: validate against tool policy (auto-allow / ask user / deny), run read-only tools in parallel, run side-effectful tools serially or after confirmation, append tool results to the message, and continue the loop.
4. Finish on final answer, max steps, user cancellation, or unrecoverable error; persist messages and events throughout so interrupted sessions can resume after process restart.

Key design points:

- **Agent profiles:** save multiple configurations (e.g. "Daily assistant", "Research", "Code Q&A") with instructions, default model/group, tool and MCP toggles, approval policy, and generation parameters.
- **Tool approval:** non-read-only or unannotated tools require confirmation by default; the approval UI shows tool name, argument summary, and source (built-in/MCP server); options include "allow once / always allow this tool / deny"; pending approvals survive backgrounding.
- **Cancellation & timeouts:** each run has a `run_id` and cancellation token; cancellation stops streams, aborts unstarted tools, and saves partial output; network timeouts are tiered (connect / first token / idle / total).
- **Context management:** estimate tokens against the model's context window; compact by policy as thresholds approach (summarize old messages / keep recent turns and tool results); pass image attachments only for vision-capable models or OCR/describe first. The single continuous chat keeps a recent verbatim window. Older turns are folded into expandable summaries before refinement. Refinement, cold archive, memory expiry, and skill management are specified in [docs/design/conversation-memory.md](./docs/design/conversation-memory.md) and are not part of M2. Compaction lands in M3; refinement lands after M3.
- **Persistence:** store messages as parts (text, reasoning, tool call, tool result, attachment reference) with incremental writes during streaming; support session search (FTS5), rename, pin, delete/trash, and export to Markdown/JSON. Until the post-M3 refinement work lands, the single chat keeps its full message history.
- **Error experience:** distinguish retryable errors (rate limit/network/5xx, with retry and model-switch actions), user-action errors (re-login, insufficient balance, MCP auth), and request errors (context overflow, invalid parameters/content policy).

### MCP & Built-in Tools

- **Transport:** mobile supports remote transports only — Streamable HTTP (preferred) and legacy HTTP+SSE; `stdio` MCP is unsupported on mobile (allowed only in the dev CLI for testing).
- **Protocol capabilities:** initialize/version negotiation, `tools/list`, `tools/call`; later resources/prompts and sampling/elicitation as needed (if client capabilities allow). Tools are namespaced for the model as `mcp__<server>__<tool>` to avoid collisions.
- **Auth:** Bearer token / custom headers and MCP OAuth (PKCE, dynamic client registration when supported); tokens live in the vault; servers must be explicitly added, and LAN/self-signed certificates require user confirmation.
- **Tool policy:** per-server and per-tool allow/ask/deny; MCP tool annotations (`readOnlyHint`/`destructiveHint`) are considered but untrusted — unannotated tools default to `ask`.
- **Results:** limit response size, timeouts, and cancellation; untrusted tool output is clearly marked in the prompt to reduce prompt-injection risk.
- **Built-in tools (phased):**
  - `web_search`: configurable search APIs (Tavily, Brave, Exa, Firecrawl, SearXNG, etc.) with multiple-key rotation; without a search API, route to models with native search or remote magpie's search tools.
  - `web_fetch`: HTML-to-Markdown, size/type/timeout limits; blocks localhost, private ranges, link-local addresses, and cloud metadata endpoints by default (SSRF protection), validating each redirect hop.
  - `file_read`: reads user-selected file copies via the system picker only; no direct access outside the iOS sandbox.
  - `clipboard` / `share` / `notification`: require user action or explicit permission.
  - Later: image generation/understanding and speech transcription via remote magpie or vendor APIs.

### Usage, Quotas & Cost

- Record per request: session/run ID, provider, model, account/key, input/output/cache/reasoning tokens, cost (micro-USD), latency, time-to-first-token, status, error class, and routing attempts.
- Quota snapshots: subscription account windows (used/limit/reset time/source); API-key balance or local estimates; history retained for charts and alerts.
- Cost calculation: model catalog pricing (per million tokens, split by input/output/cache read-write/reasoning) plus user overrides; unknown pricing is labeled unknown rather than shown as a misleading 0.
- Alerts: quota window about to reset with much unused, low balance, repeated account failures/needs re-login (local notifications, disableable).

### Privacy Masking (Phased)

Aligned with magpie's Privacy Masking idea, delivered in steps on mobile:

- Off by default. When enabled, before a request leaves the device, replace API keys, private keys, tokens, emails, and card/ID numbers with verifiable checksums by deterministic placeholders (e.g. `{{API_KEY_xxxx}}`), then restore them in streamed text and tool-call arguments; placeholder mappings stay in memory only and are never persisted.
- Policies support Mask / Warn / Block; custom user words and regexes; example emails at `example.com`/`.test`/`.invalid` are left untouched.
- Optional local NER model (downloaded on demand; CoreML/ONNX/llama.cpp, etc.) for names, addresses, and other non-rule-based sensitive data as a later enhancement, considering app size and performance.
- Masking runs before routing/protocol translation; logs and routing traces keep only placeholders and statistics.

### Backup, Sync & Import

- **Native encrypted backup:** AES-256-GCM with a key derived from the user's passphrase via Argon2id (or PBKDF2 where compatibility requires it); includes providers, settings, agent profiles, MCP config, optional keys, optional sessions/usage; clearly distinguishes "with keys" vs "without keys".
- **Sync (later):** WebDAV / S3 / private GitHub repositories, with conditional writes and merge strategies; files are encrypted locally before upload; device conflicts merge at field level to avoid loss.
- **magpie backup import (later):** magpie backups use AES-256-GCM + PBKDF2-SHA256 and contain providers (optionally with keys), settings, profiles, library, and optional usage, excluding subscription sign-ins. PolyRoute can independently implement a read-only parser for that format and import mappable fields; marked experimental until format validation completes, with no source copied.
- Subscription credentials are never exported or synced; moving devices requires signing in again or using remote magpie.

## Architecture

```
┌──────────────────────────────────────────────────────────────┐
│ Flutter App (UI + platform capabilities)                      │
│  Chat / Agents / Providers / Accounts / Routing / MCP / Usage │
│  Riverpod + go_router + system-browser OAuth + picker/share/  │
│  notifications                                                │
└───────────────▲──────────────────────────────┬───────────────┘
                │ flutter_rust_bridge v2        │ platform services
                │ typed commands + streams      │ (secure vault, lifecycle)
┌───────────────┴──────────────────────────────▼───────────────┐
│ Rust Core (in-process library, tokio runtime)                 │
│                                                              │
│  ffi ── agent ── mcp ── routing ── provider ── protocol        │
│             │          │            │                         │
│          storage    masking      sync                         │
│                                                              │
│  SQLite (config/sessions/usage)   Secret Vault (OS secure)    │
└───────────┬───────────────────────┬──────────────────────────┘
            │ HTTPS/SSE/WebSocket   │ Streamable HTTP / SSE
            ▼                       ▼
   LLM vendor APIs / remote magpie  MCP Servers
```

### Rust Crates

| Crate | Responsibility | Out of scope |
| --- | --- | --- |
| `polyroute-core` | Domain models, IDs, error types, config structures, shared traits (Clock/Rng/SecretStore, etc.), platform-independent utilities | Networking, database, FFI |
| `polyroute-protocol` | Canonical message/content/stream-event model; OpenAI Chat/Responses, Anthropic Messages, Gemini request/response/SSE codecs and translation | Account selection, routing, persistence |
| `polyroute-provider` | Provider presets, model catalog (vendor + models.dev), auth/OAuth adapters, quota reads, request execution | Routing policy, session storage |
| `polyroute-routing` | Routing groups, account/key selection, failover, affinity, cooldowns, caps, decision traces | Protocol parsing, UI |
| `polyroute-agent` | Agent loop, context assembly/compaction, tool registry/execution, approval state machine, run control | Concrete transports |
| `polyroute-mcp` | MCP client (Streamable HTTP/SSE), JSON-RPC, OAuth, tool discovery/calls | General agent decisions |
| `polyroute-storage` | SQLite schema/migrations/queries, FTS, usage ledger, session persistence | Plaintext secret storage |
| `polyroute-masking` | Masking rules, placeholder mapping, streaming restoration, policies | Routing decisions |
| `polyroute-sync` | Encrypted backup format, WebDAV/S3/GitHub sync, magpie backup import | Credential export |
| `polyroute-ffi` | FRB-exposed commands, event streams, error mapping, cancellation tokens | Business logic |
| `polyroute-cli` (dev) | Desktop/CI test harness, mock server, scripted chat, optional local debug gateway | Mobile release artifact |

Dependencies stay one-directional: `core` ← `protocol` ← `provider` ← `routing` ← `agent`; upper layers compose `storage`/`mcp`/`masking`/`sync`; `ffi` is a thin wrapper. Circular dependencies are forbidden, and `core`/`protocol` must not depend on IO or platform APIs.

### Flutter Layers

- `lib/core/`: FRB-generated binding wrappers, platform services (master-key secure storage, OAuth browser, file picker, sharing, notifications, lifecycle), theme, and localization.
- `lib/features/<feature>/`: feature-scoped `presentation` / `application` (Riverpod controllers) / `data` (FFI calls only; never sends model requests directly).
- Dart never stores long-lived secrets, maintains a second business database, or parses vendor protocols.

## Key Design

### Protocol Adaptation & Streaming

- A canonical internal model represents messages, content blocks (text/image/tool_use/tool_result/reasoning), tool definitions, generation parameters, and stream events (`TextDelta`, `ReasoningDelta`, `ToolCallStart/ArgsDelta/End`, `Usage`, `Stop`, `Error`).
- Each protocol adapter handles request encoding, response/SSE decoding, tool-call delta assembly, error body parsing, usage extraction, reasoning-field mapping, and stop-reason normalization.
- SSE parsing must handle CRLF/LF, multi-line `data:`, comment lines, UTF-8 multibyte characters and JSON split across chunks, `[DONE]`, empty events, interrupted streams, and trailing usage chunks.
- Translation only maps semantics with clear equivalence; capabilities that cannot be represented (such as provider-specific fields) are passed through as extension fields inside the provider adapter or explicitly degraded and recorded.
- Non-streaming requests can be served by consuming and aggregating the same stream; request cancellation uses tokio cancellation plus closing the HTTP body.

### Secrets & Vault

- A random master key is generated on first launch and stored in iOS Keychain / Android Keystore (via `flutter_secure_storage` or native channels); Rust obtains it at startup to decrypt the local encrypted vault (or per-entry encrypted columns in SQLite).
- Credentials are referenced by `secret_ref`; plaintext exists briefly in Rust memory only when making a request; `secrecy`/`zeroize` reduce residue.
- Logs, error messages, routing traces, and crash reports are uniformly redacted; never print Authorization headers or sensitive query parameters; test fixtures use fake keys only.
- Token refresh is locked per account (single-flight) to avoid concurrent rotation invalidation; results are written back atomically.
- Remote magpie gateway keys, MCP tokens, and sync/backup passphrases follow the same storage model; sync/backup passphrases are never stored in plaintext.

### Agent Runtime & Lifecycle

- Agent state machine: `Idle -> Streaming -> AwaitingApproval -> ExecutingTool -> Streaming -> ... -> Completed | Cancelled | Failed`.
- Every run persists state and emitted events; if the app is suspended or killed, restarting marks the run as `interrupted` and offers retry/resume instead of pretending it is still running.
- iOS: foreground by default; on backgrounding, request brief wrap-up time via `beginBackgroundTask`, then pause and persist on expiry; long tasks are never promised to complete in the background.
- Android: same default as iOS; an optional long-running foreground service (with persistent notification) for agent sessions that need it will be evaluated in M2/M3, respecting battery optimization and notification permissions.
- Tool execution has timeouts and cancellation in Rust; side-effectful tools require approval bound to a specific `tool_call_id` to prevent replay/mismatch.

### Data Model (SQLite Overview)

| Table | Key contents |
| --- | --- |
| `providers` | id, name, type, preset, base_url, protocol shape, enabled, proxy, headers, model exposure/fallback config, icon |
| `credentials` | id, provider_id, type, label, secret_ref, enabled, order/weight, caps, cooldown/status, last error, proxy override |
| `models` | provider_id, remote model id, display name, capabilities, context, max output, reasoning levels, pricing, source, visibility, refreshed_at |
| `routing_groups` | id, name, members, mode, stays, listed, enabled, nesting/context config |
| `agent_profiles` | id, name, instructions, model/group ref, tool policy, MCP bindings, generation params, max steps, compaction config |
| `mcp_servers` | id, name, URL, transport, auth_ref, headers, enabled, tool policy, last status |
| `sessions` / `messages` / `parts` | session metadata, messages, content parts (reasoning/tool call/tool result/attachment refs) |
| `usage_records` | request/session/model/account, token breakdowns, cost in micro-USD, latency, status, error class, timestamp |
| `quota_snapshots` | account, window type, used/limit, reset time, source, fetched_at |
| `affinity` | session-to-account/key affinity records and conditions |
| `route_attempts` | request routing decision, attempt order, exclusion reasons, results |
| `settings` / `sync_state` | app settings, sync cursor, conflict state |
| memory, skills, refinement receipts, cold archive | planned after M3; see [docs/design/conversation-memory.md](./docs/design/conversation-memory.md). `USER` / `MEMORY` are view and export forms only; SQLite remains the source of truth |

Migrations are append-only and forward-only with version numbers; foreign keys and WAL are enabled; timestamps use UTC ISO-8601/Unix milliseconds. Session content can later add SQLCipher or application-level encryption (initially relying on OS sandbox/file protection plus a biometric lock).

### Mobile Constraints & Mitigations

| Constraint | Mitigation |
| --- | --- |
| iOS cannot run a persistent local gateway/daemon | Core runs as a library; no daemon assumptions; foreground-first with brief background wrap-up |
| Local CLI/Keychain subscription discovery unavailable | No CLI bridging; Claude etc. via remote magpie; native support only for portable OAuth/device-code adapters |
| Bun plugin runtime unavailable | MCP + native Rust tool adapters instead |
| File-system sandbox | Import copies via file picker + share/export; never access other apps' files beyond permissions |
| Background network/streaming limits | Persist events incrementally; backgrounding marks runs interrupted; optional Android foreground service |
| LAN/cleartext HTTP restrictions | iOS ATS/Android network security config exceptions only for explicitly allowed hosts; HTTPS recommended |
| App size and local models | No large bundled models; optional downloads (e.g. masking NER) that can be removed |
| System-browser OAuth callbacks | Manual code paste / device code preferred; foreground loopback as fallback if needed |

### Security & Privacy Checklist

- Threat model covers: malicious/compromised MCP servers, prompt-injected tool calls from model output, malicious web pages (SSRF/large responses), LAN man-in-the-middle, device loss, leaked backups, and log/crash leaks.
- `web_fetch` and the MCP HTTP client must validate DNS/IPs (including post-redirect targets), allow only http/https, and enforce response-size and timeout limits; block cloud metadata and private ranges (except explicitly user-approved LAN MCP servers).
- Tool approval is strict by default; MCP servers may be marked trusted but can be revoked at any time; tool output is treated as untrusted content.
- Remote magpie/sync use least-privilege gateway keys/tokens; never request admin permissions unless the user explicitly enables the read-only management view.
- Release builds disable debug logging; crash reports are redacted before upload; no analytics/telemetry enabled by default (any stats must be opt-in).

## Tech Stack

| Layer | Choice | Notes |
| --- | --- | --- |
| Mobile UI | Flutter (Dart 3, stable) | Single codebase for iOS/Android; mature ecosystem |
| State/routing | Riverpod + go_router | Clear layering, testable |
| Bridge | flutter_rust_bridge v2 | Type-safe commands, async, streaming events; generated code committed and verified in CI |
| Core language | Rust (stable, edition 2021+) | Performance, memory safety, cross-platform reuse; static/dynamic libraries on mobile |
| Async/network | tokio + reqwest (rustls, HTTP/2, stream, socks proxy) | Avoids OpenSSL cross-compilation issues |
| Serialization | serde / serde_json | Protocols and config |
| Errors/logging | thiserror (libraries) / anyhow (CLI) + tracing (redaction layer) | Structured logs; no sensitive fields |
| Storage | SQLite (rusqlite bundled) + versioned migrations + FTS5 | Reliable transactions, offline-first |
| Crypto | aes-gcm, argon2, pbkdf2, zeroize, secrecy, sha2 | Vault/backups; PBKDF2-SHA256 needed for magpie backup compatibility reader |
| Platform plugins | flutter_secure_storage, local_auth, url_launcher, file_picker, share_plus, flutter_local_notifications, etc. | Versions pinned during scaffolding |
| Testing | cargo test, wiremock/axum mocks, Flutter widget/integration tests | Protocol golden fixtures, routing simulation, end-to-end mocks |

Exact versions will be pinned in `rust-toolchain.toml`, `Cargo.lock`, `pubspec.lock`, and CI config during M1 scaffolding.

## Project Structure

```
polyroute/
├── README.md                  # English README (canonical)
├── README.zh-CN.md            # Simplified Chinese README
├── AGENTS.md                  # Engineering rules for coding agents
├── DESIGN.md                  # Visual design system (dark / tech / information-dense)
├── LICENSE                    # Apache License 2.0
├── .editorconfig              # Formatting & whitespace rules
├── .gitattributes             # LF normalization, binary/generated markers
├── .gitignore                 # Build artifacts, secrets, local config
├── commitlint.config.mjs      # Commit message rules
├── package.json               # Commit hooks tooling (Husky + commitlint)
├── .husky/commit-msg          # Git commit-msg hook
├── rust-toolchain.toml        # Pinned Rust toolchain (1.100.1)
├── docs/
│   ├── design/                # Screen inventory, navigation & core user flows
│   ├── spec/                  # Flutter–Rust FFI contract & error model
│   ├── adr/                   # Architecture Decision Records (0000 template, 0001–0005)
│   ├── compat/                # magpie protocol/backup compatibility notes & vectors
│   └── subsystems/            # Detailed subsystem designs (added with implementation)
├── rust/                      # Cargo workspace
│   ├── Cargo.toml
│   ├── crates/
│   │   ├── core/
│   │   ├── protocol/
│   │   ├── provider/
│   │   ├── routing/
│   │   ├── agent/
│   │   ├── mcp/
│   │   ├── storage/
│   │   ├── masking/
│   │   ├── sync/
│   │   └── ffi/
│   └── cli/                   # Dev/test CLI (not shipped on mobile)
├── app/                       # Flutter application
│   ├── lib/{core,features,l10n}/
│   ├── test/
│   ├── rust_builder/          # FRB cargokit plugin (Android/iOS/Windows)
│   ├── windows/
│   ├── ios/
│   └── android/
├── tools/                     # Build/codegen/check scripts (Windows junction helper)
└── .github/workflows/         # CI and tag-triggered GitHub Release builds
```

## Getting Started

Prerequisites: Flutter 3.50.3 (Dart 3.14.3), Rust 1.100.1 (pinned by `rust-toolchain.toml`), `flutter_rust_bridge_codegen` 2.13.0, and JDK 17 + Android SDK for Android builds.

```sh
# Rust workspace
cd rust
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# CLI smoke check
cargo run -p polyroute-cli -- handshake
cargo run -p polyroute-cli -- echo "你好，PolyRoute 👋" --chunk-size 3

# Flutter app
cd ../app
flutter pub get
flutter gen-l10n
flutter analyze --no-pub
flutter test --no-pub

# Run the M1 echo skeleton (Windows desktop or Android device/emulator)
flutter run -d windows

# Publish a GitHub Release from a version tag. The workflow builds the Android APK
# and Windows zip, then creates a prerelease. The Android APK is debug-signed.
# The Android job refreshes the release plugin registrant before the APK build.
git tag v0.1.0
git push origin v0.1.0

# Regenerate bridge bindings after changing the FFI surface
flutter_rust_bridge_codegen generate
```

Windows notes:

- If `flutter build windows` or `flutter run -d windows` reports `Building with plugins requires symlink support`, enable Developer Mode or create directory junctions without elevation:

  ```powershell
  pwsh -File tools/ensure_windows_plugin_junctions.ps1
  ```

- iOS builds require macOS + Xcode. Chrome/Web is not a supported target for the Rust Core/FRB path.

Android notes:

- The first Android build downloads Gradle 9.5.0, AGP/Kotlin dependencies, Android SDK Build-Tools 36, and Rust Android targets (via Cargokit). Ensure Maven/Gradle and Rust dist servers are reachable, or configure mirrors in your local environment (do not commit machine-specific mirror config).

See [AGENTS.md](./AGENTS.md) for the full engineering workflow, architecture boundaries, and security requirements.

## Roadmap

| Milestone | Scope | Acceptance |
| --- | --- | --- |
| **M0 Design** (done) | `README.md`, `README.zh-CN.md`, `AGENTS.md`, commit rules, design specs, ADRs | Architecture and boundaries agreed |
| **M1 Skeleton** (done) | Rust workspace + Flutter app + FRB bridge + CLI harness + CI | Both platforms build; `cargo test` / `flutter test` pass; minimal streaming echo channel works |
| **M2 Provider & Chat MVP** (current) | Encrypted vault, SQLite, API-key presets/custom providers, models.dev catalog, OpenAI Chat + Anthropic + Gemini adapters, streaming chat UI, session persistence, usage ledger. Landed: vault, SQLite, Cursor chat slice, custom API-key providers with four protocol adapters, built-in API-key presets, and models.dev catalog enrichment. Landed usage ledger: finished turns, range totals, cache reads, daily token trend, provider/model/account breakdown, and recent requests. Custom dates and quota windows are not done. | Add provider → fetch models → pick model → streaming chat → history survives restart |
| **M3 On-Device Agent + MCP** | Agent loop, tool approval, MCP Streamable HTTP/OAuth, built-in web_search/web_fetch/file_read/share, context compaction, cancellation/recovery | Model can complete a multi-step task via MCP tools; approval/cancel/error paths tested; folded history can be expanded and the source text remains |
| **M4 Routing & Account Pools** | Routing groups (order/rotate/usage/smart), multiple keys/accounts, failover, affinity, quota display, subscription adapters (ChatGPT/Copilot experimental), remote magpie provider | Auto-switch on quota exhaustion; routing trace visible; remote magpie models usable in chat |
| **M5 Sync & Enhancements** | Encrypted backup/restore, WebDAV/S3/GitHub sync, magpie backup import, pace/weight/fast modes, masking rules, remote magpie quotas/usage/MCP Hub/read-only admin | Backup restores across devices; compatibility tests pass; streaming masking restoration works |
| **M6 Polish** | Local NER masking, more subscription adapters, Android foreground service, Library/instructions, performance & accessibility, store compliance review | Release candidate |

After M3, conversation refinement, the 3-day cold archive, memory expiry, and skill management follow [docs/design/conversation-memory.md](./docs/design/conversation-memory.md). That work is not assigned to a later milestone yet.

Priority within every milestone: **never lose data, never leak secrets, keep streaming cancellable, make errors understandable.**

## Testing

- **Protocol layer:** sanitized SSE/JSON golden fixtures for OpenAI Chat/Responses, Anthropic Messages, and Gemini covering tool-call deltas, reasoning, usage, error streams, multibyte splits, and interrupted streams; adapter round-trip tests.
- **Providers/routing:** local mock HTTP servers; deterministic routing tests with injected fake clock/RNG/quota sources; simulate 429/5xx/timeout/auth failures/stream interruptions to verify failover boundaries and affinity.
- **Storage/security:** migration upgrades, backup encrypt/decrypt round-trips, magpie backup compatibility vectors (once format is confirmed), secret redaction tests, vault lock/unlock, concurrent token refresh single-flight.
- **Agent/MCP:** scripted model responses drive the agent loop; mock MCP servers cover Streamable HTTP/OAuth/tool approval/cancellation/timeouts/oversized responses; prompt-injection and SSRF cases.
- **Flutter:** widget tests for streaming rendering, approval dialogs, provider forms, errors, and empty states; integration tests on simulators/devices for secure storage, OAuth return, and foreground/background transitions.
- **Contract tests (optional, manual/scheduled):** verify `/v1/models`, streaming chat, quota/usage APIs, and MCP Hub against a real remote magpie instance; default CI never touches the network or uses real credentials.
- **CI gates:** `cargo fmt --check`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo test --workspace`, `flutter analyze`, `flutter test`, and FRB generated-code drift check.

## Risks & Open Questions

1. **Native subscription adapter feasibility and compliance:** OAuth availability, callback flows, vendor terms, and app-store review for ChatGPT/Codex, Copilot, etc. must be validated per adapter; adapters must be independently disableable.
2. **Claude subscriptions:** confirmed to go through remote magpie; users without a desktop/NAS cannot use Claude subscriptions, which must be clearly explained in-product.
3. **Remote magpie management API permissions:** whether read-only display requires an admin key and how to avoid over-privileged keys; least privilege by default.
4. **magpie backup format compatibility:** format versions and stable test vectors must be confirmed; full compatibility is not promised until verified.
5. **iOS background long-running tasks:** decide before M3 whether the product is foreground-first or adds background refresh/notification wrap-up for specific flows.
6. **Local masking model:** model choice, app-size/memory footprint, download and update strategy need evaluation.

## Documentation

- [README.md](./README.md) — English product & architecture overview (canonical)
- [README.zh-CN.md](./README.zh-CN.md) — Simplified Chinese translation
- [AGENTS.md](./AGENTS.md) — engineering constraints, architecture rules, testing, security, and commit conventions
- [DESIGN.md](./DESIGN.md) — visual and interaction design system (v1 dark-only, technical, information-dense; tokens, motion, data visualization, icons, UX writing, accessibility)
- [docs/design/screens-and-flows.md](./docs/design/screens-and-flows.md) — information architecture, page inventory, core user flows, and state conventions
- [docs/design/conversation-memory.md](./docs/design/conversation-memory.md) — single-chat folding, refinement, cold archive, memory, and skills; compaction in M3, refinement after M3
- [docs/spec/ffi-contract.md](./docs/spec/ffi-contract.md) — Flutter–Rust FFI contract: commands, streams, DTOs, versioning, backpressure, secrets boundary
- [docs/spec/error-model.md](./docs/spec/error-model.md) — error categories, stable codes, retry semantics, suggested actions, sanitized details, l10n mapping
- [docs/adr/](./docs/adr/) — architecture decision records (0001 tech stack & clean-room, 0002 local storage & vault, 0003 routing & failover, 0004 remote magpie compatibility, 0005 license, 0006 conversation memory lifecycle)
- `docs/compat/` — magpie protocol/data compatibility notes and test vectors
- `docs/subsystems/` — detailed subsystem designs (added with implementation)

When the English and Chinese READMEs diverge, `README.md` is authoritative; please keep both in sync in the same change.

## Contributing

- Read [AGENTS.md](./AGENTS.md) before making changes.
- Follow the commit format defined in [commitlint.config.mjs](./commitlint.config.mjs): `<type>(<scope>): <subject>`; keep subjects concise (≤ 50 characters), one logical change per commit, and use Chinese or English freely.
- Keep the repository clean-room: do not copy code, UI copy, or assets from yetone/magpie.
- Update documentation and tests together with behavior changes; keep default tests offline and free of real credentials.
- Do not use `--no-verify` to bypass commit checks once hooks/CI are in place.

## License

PolyRoute is licensed under the **Apache License 2.0**. See [LICENSE](./LICENSE) for the full text.

Unless otherwise stated, contributions submitted to this repository are licensed under Apache-2.0. Third-party dependencies remain under their own licenses; Apache-2.0 does not grant trademark rights to the PolyRoute name or logo.

[magpie](https://github.com/yetone/magpie) is licensed under MIT. PolyRoute is an independent implementation and does not copy its source code or assets. PolyRoute is not affiliated with or endorsed by the magpie project or its author.
