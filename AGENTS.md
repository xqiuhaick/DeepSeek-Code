# Agent instructions (DeepSeek Code)

Native macOS SwiftUI app — a coding agent that talks to the DeepSeek API and runs local tools.

## Architecture

- `AppState.swift` — central `@Observable` state: threads, approvals, panels, persistence hooks
- `AgentRunner.swift` — agent loop: stream API, dispatch tool calls, handle approvals
- `DeepSeekClient.swift` — streaming chat completions against DeepSeek API
- `ToolExecutor.swift` / `ExtendedToolExecutor.swift` — read, write, grep, shell, git, web tools
- `CommandSafety.swift` — classifies shell commands for approval requirements
- `MCPService.swift` / `MCPTransport.swift` — MCP server lifecycle and tool proxying
- `SkillRuntime.swift` / `SkillDiscovery.swift` — disk-based agent skills
- `Persistence.swift` — JSON persistence for threads, settings, schedules

## Conventions

- Swift 6, macOS 14+, no App Sandbox (developer tool)
- API keys in Keychain (`Keychain.swift`), never in UserDefaults plaintext
- UI components live under `Views/`; shared chrome in `Views/Shared/Theme.swift`
- Prefer minimal diffs; match existing naming and patterns
- Tests in `DeepSeekCodeTests/` — run with `xcodebuild test -scheme DeepSeekCode -destination 'platform=macOS'`

## Prior art

Product ideas for schedule, phone/IM bridges, MCP, and plan mode were inspired by [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI) (MIT). This repo is a separate Swift reimplementation — see `ATTRIBUTION.md`.

## Security-sensitive paths

- `ToolApproval.swift`, `WorkspaceAccess.swift`, `CommandSafety.swift`
- `ScheduleHTTPServer.swift`, `ClawWebhookServer.swift`
- `WeixinLoginService.swift`, `PhoneConnectionService.swift`

Do not weaken approval defaults or broaden shell execution without explicit user intent.
