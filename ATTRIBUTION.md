# Attribution

DeepSeek Code is an independent native macOS reimplementation written in Swift/SwiftUI.
It is **not** affiliated with, endorsed by, or sponsored by DeepSeek.

## Inspiration & prior art

Several workflows and integration ideas were inspired by [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI) (local folder: DeepseekIDE), an Electron desktop app also licensed under MIT.

Areas where this project drew product and UX inspiration from DeepSeek GUI include:

- Agent chat with tool calling, approval policies, and workspace-scoped file access
- Plan mode, todo tracking, and change review panels
- Scheduled tasks and background tick handling
- Phone / IM connection flows (Feishu, Lark, WeChat iLink QR login, OpenClaw gateway)
- MCP server management and progressive tool discovery
- Skills discovery and runtime integration
- Token economy visibility and session usage tracking

DeepSeek Code reimplements these capabilities in Swift for a native macOS experience.
No Electron/TypeScript source from DeepSeek GUI is vendored into this repository.

## Third-party services

Using these integrations may require separate accounts, API keys, or compliance with each provider's terms:

| Service | Notes |
|---------|-------|
| DeepSeek API | User-supplied API key; stored in macOS Keychain |
| Feishu / Lark | OAuth device flow; configure your own app credentials |
| WeChat iLink | Experimental, unofficial API surface — use at your own risk |
| OpenClaw | Requires separately installed `openclaw` CLI |

## Trademarks

"DeepSeek" is a trademark of its respective owner. "Feishu", "Lark", "WeChat", and "OpenClaw" are trademarks of their respective owners. This project uses these names only to describe compatible integrations.
