# Contributing

Thank you for contributing to DeepSeek Code.

## Before You Start

1. Read [README.md](./README.md) and [ATTRIBUTION.md](./ATTRIBUTION.md).
2. Open `DeepSeekCode.xcodeproj` in Xcode 15+ on macOS 14+.
3. Build and run the **DeepSeekCode** scheme (⌘R).
4. Run tests before opening a PR:

```bash
xcodebuild test -scheme DeepSeekCode -destination 'platform=macOS'
```

## What We Welcome

- Bug fixes with a clear reproduction path
- UI/UX polish that matches existing `Theme` patterns
- New tools, MCP transports, or integrations behind explicit user consent
- Documentation and test coverage
- Performance improvements to the agent loop or token economy

## What to Avoid

- Committing API keys, OAuth secrets, or personal paths
- Large unrelated refactors bundled with a small fix
- Copying proprietary source from other projects — reimplement and attribute instead
- Breaking changes to persistence formats without a migration note

## Code Style

Match the surrounding Swift code:

- Use existing service/view naming (`*Service`, `*PanelView`, `AppState` patterns)
- Prefer `@Observable` / SwiftUI patterns already in the project
- Keep diffs focused — one feature or fix per PR when possible
- Add unit tests for non-UI logic (`Services/`, parsers, safety classifiers)
- UI-only changes: include a short screen recording or before/after screenshots in the PR

## Branch & PR Flow

Until a release branch strategy is published:

1. Fork the repository (once public) or branch from `main`.
2. Make focused commits with imperative messages (`fix:`, `feat:`, `docs:`).
3. Open a PR with:
   - **What** changed
   - **Why** it was needed
   - **How** you tested it
4. Ensure CI passes (macOS `xcodebuild test`).

## Security-Sensitive Changes

Changes touching any of these need extra review:

- `CommandSafety`, `ToolApproval`, `WorkspaceAccess`
- `run_command` / shell execution paths
- Keychain storage (`Keychain.swift`)
- Local HTTP servers (`ScheduleHTTPServer`, `ClawWebhookServer`)
- WeChat / Feishu / OpenClaw credential flows

See [SECURITY.md](./SECURITY.md) for vulnerability reporting.

## Inspiration from DeepSeek GUI

This project drew product ideas from [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI) (MIT).
When porting a workflow from that Electron app:

1. Reimplement in Swift — do not vendor TypeScript sources.
2. Update [ATTRIBUTION.md](./ATTRIBUTION.md) if the integration is user-visible and novel.
3. Document any new third-party ToS risks in README or ATTRIBUTION.

## Questions

Open a GitHub Discussion or Issue once the repository is public. For security issues, follow [SECURITY.md](./SECURITY.md).
