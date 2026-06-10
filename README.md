# DeepSeek Code

**A Codex-style native macOS DeepSeek IDE**

[English](./README.md) | [简体中文](./README.zh-CN.md) | [Русский](./README.ru.md)

DeepSeek Code is a **native macOS coding-agent IDE** built from scratch in **Swift/SwiftUI**. It follows a **Cursor Codex–style** agent workflow and draws product ideas from [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI) (**DeepseekIDE**) — reimplemented natively without Electron.

> **Disclaimer:** This is an independent, unofficial project. It is not affiliated with, endorsed by, or sponsored by DeepSeek. See [ATTRIBUTION.md](./ATTRIBUTION.md) for inspiration credits and third-party integration notes.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

## What is this?

### Relationship to DeepseekIDE

| | [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI) (DeepseekIDE) | **DeepSeek Code** (this repo) |
|---|---|---|
| **Stack** | Electron + Web UI | Native SwiftUI |
| **Platforms** | macOS / Windows / Linux | macOS 26 (recommended) |
| **Agent model** | Codex-style tool loop + workspace | Same paradigm, rewritten in Swift |
| **License** | MIT | MIT (separate repository) |

DeepSeek Code is **not** a fork of DeepseekIDE. It is a **Codex-style DeepSeek IDE** reimplemented in Swift: agent tool calling, approval policies, plan mode, MCP/skills, scheduled tasks, phone/IM bridges, and change review — with native macOS performance and polish.

### Where the Codex-style UX shows up

- **Sidebar navigation** — New chat, search, plugins, automation, phone connection; icon + label rows like a Codex workspace shell
- **Floating composer card** — Model, approval mode, and workspace context live inside the input area
- **Command approval cards** — Yes / always allow / no and guide the agent — interactive choices, not blunt system alerts
- **Right tool rail** — Plan, changes, browser, and terminal panels per thread
- **⌘K conversation search** — Codex-style quick switcher across chat history
- **Token usage heatmap** — Per-session cost visibility for long-running agent tasks

## Screenshots

<p align="center">
  <img src="docs/screenshots/00-hero.png" width="400" alt="New chat home (light)">
  <img src="docs/screenshots/00-hero-dark.png" width="400" alt="New chat home (dark)">
</p>
<p align="center"><em>New chat home in light and dark mode: quick starters, 90-day usage heatmap, and workspace context.</em></p>

<p align="center">
  <img src="docs/screenshots/01-browser.png" width="400" alt="Built-in browser">
  <img src="docs/screenshots/05-terminal.png" width="400" alt="Built-in terminal">
</p>
<p align="center"><em>In-app browser for local dev servers; terminal alongside chat.</em></p>

<p align="center">
  <img src="docs/screenshots/02-phone-connection.png" width="400" alt="Phone connection">
  <img src="docs/screenshots/04-schedule.png" width="400" alt="Scheduled tasks">
</p>
<p align="center"><em>Feishu / Lark / WeChat / OpenClaw bridges; cron-like automation.</em></p>

<p align="center">
  <img src="docs/screenshots/03-plugins.png" width="400" alt="Plugins and tool permissions">
  <img src="docs/screenshots/06-settings.png" width="400" alt="Workspace permissions">
</p>
<p align="center"><em>Built-in tools and plugin marketplace; workspace access and approvals.</em></p>

<p align="center">
  <img src="docs/screenshots/07-approval.png" width="520" alt="Command approval prompt">
</p>
<p align="center"><em>Command approval card: allow once, always allow similar commands, or deny and guide the agent.</em></p>

## Features

| Area | What you get |
|------|----------------|
| **Agent loop** | Streaming chat, tool calling, turn timeline, slash commands, side conversations |
| **Workspace** | Read-only / workspace-write / full-access modes with path guardrails |
| **Approvals** | Auto-approve, edits+commands, or approve-everything; dangerous shell patterns always blocked |
| **Plan & todos** | Plan panel, markdown plan files, goal tracking, per-thread todos |
| **Changes** | Diff review rail, code review findings, file tree + preview panels |
| **MCP** | Server config UI, stdio/SSE transport, progressive `mcp_search` tool discovery |
| **Skills** | Discovery from disk, runtime loading, settings panel |
| **Schedule** | Cron-like tasks, HTTP tick server, background schedule service |
| **Phone / IM** | Feishu, Lark, WeChat QR login, OpenClaw gateway connection |
| **Built-in tools** | Browser panel, terminal panel, web search/fetch, git helpers |
| **Plugins** | Permission-scoped plugin marketplace |
| **Token economy** | Session usage heatmap, cache hit/miss tracking |

## Requirements

- **macOS 26** (recommended) — developed and tested on macOS 26; UI is tuned for native macOS 26 styling (see `Theme.swift`). Older macOS releases are not supported or guaranteed.
- Xcode 15+ (Swift 6)
- A [DeepSeek API key](https://platform.deepseek.com/)

Optional integrations:

- [OpenClaw CLI](https://openclaw.ai) for gateway / phone connection
- MCP servers you configure in Settings
- Feishu / Lark OAuth app credentials (for phone bridge)

## Build & Run

1. Open `DeepSeekCode.xcodeproj` in Xcode.
2. Select the **DeepSeekCode** scheme and your Mac as the run destination.
3. Press **⌘R** to build and run.

From the command line (requires full Xcode, not Command Line Tools only):

```bash
xcodebuild -scheme DeepSeekCode -configuration Debug build
```

## API Key

1. Launch the app and open **Settings** (⌘,).
2. Paste your DeepSeek API key. It is stored in the **system Keychain**, not in plaintext preferences.
3. Choose a model:
   - **DeepSeek V4 Flash** — supports tool calling (agent mode).
   - **DeepSeek V4 Pro** — deeper reasoning, chat only (no tools).

## Workspace & Permissions

| Mode | Behavior |
|------|----------|
| **Read only** | Read files, list, grep — no writes or shell |
| **Workspace write** | Read/write inside the chosen project folder; paths outside the workspace are blocked |
| **Full access** | Absolute paths allowed; use with care |

**Approval policy** controls when tool calls pause for your confirmation:

- **Auto-approve** — fastest, least safe
- **Approve edits & commands** — reads auto-run; writes and shell commands need approval (safe commands like `git status` may auto-run)
- **Approve everything** — every tool call requires approval

Dangerous shell patterns (`rm`, `sudo`, `git push`, etc.) always require approval regardless of policy. See the command approval card screenshot above.

## MCP & Skills

- **MCP:** Add servers in Settings → MCP. Supports stdio and HTTP/SSE transports. Large tool catalogs use progressive discovery so prompts stay lean.
- **Skills:** Place skill folders on disk; the app discovers and registers them automatically. Manage enablement in Settings → Skills.

## Schedule & Phone Connection

- **Schedule:** Create recurring tasks in the Automation panel. A local HTTP server receives tick events; background helper scripts can trigger runs while the app is open.
- **Phone / IM:** Connect Feishu, Lark, WeChat, or OpenClaw from the phone connection panel. WeChat uses an experimental iLink QR flow — see [ATTRIBUTION.md](./ATTRIBUTION.md).

## Tests

```bash
xcodebuild test -scheme DeepSeekCode -destination 'platform=macOS'
```

Test targets:

| Suite | Covers |
|-------|--------|
| `CommandSafetyTests` | Shell command risk classification |
| `WorkspacePathResolverTests` | Workspace path resolution |
| `MCPServiceTests` | MCP config parsing |
| `SkillRuntimeTests` | Skill loading |
| `OpenClawServiceTests` | OpenClaw CLI detection |
| `PhoneConnectionServiceTests` | Dashboard URL parsing |

### Live API smoke test (optional)

```bash
DEEPSEEK_API_KEY=sk-your-key xcodebuild test \
  -scheme DeepSeekCode \
  -destination 'platform=macOS' \
  -only-testing:DeepSeekCodeTests/AgentLoopIntegrationTests
```

## Network (App Transport Security)

HTTPS to `api.deepseek.com` is allowed by default. Local development endpoints (`localhost`, `127.0.0.1`) may use HTTP. If you set a custom API base URL in Settings to another host, add an ATS exception in `Info.plist` or use HTTPS.

## Project Layout

```
DeepSeekCode/
  AppState.swift              # Global state, approvals, persistence
  Models/                     # Chat, agent, schedule, usage models
  Services/
    AgentRunner.swift         # Agent loop
    DeepSeekClient.swift      # Streaming API client
    ToolExecutor.swift        # Local tools
    MCPService.swift          # MCP server management
    SkillRuntime.swift        # Skills discovery & execution
    ...
  Views/                      # SwiftUI UI
DeepSeekCodeTests/            # Unit & integration tests
```

## Security

- The app **does not use the App Sandbox** so it can run builds, tests, and git like a developer tool.
- `run_command` uses heuristic guardrails (`CommandSafety`), not a true sandbox. Review approvals carefully in **Full access** mode.
- API keys live only in Keychain. Never commit secrets.
- Report vulnerabilities privately — see [SECURITY.md](./SECURITY.md).

## Contributing

See [CONTRIBUTING.md](./CONTRIBUTING.md). Bug reports and pull requests are welcome.

## License

MIT — see [LICENSE](./LICENSE).

A **Codex-style native reimplementation** inspired by [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI) (DeepseekIDE). Details in [ATTRIBUTION.md](./ATTRIBUTION.md).
