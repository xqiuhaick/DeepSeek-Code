# DeepSeek Code

Native macOS coding agent built with SwiftUI. Connects to the DeepSeek API, runs local tools (read/write files, grep, shell commands), and supports plan mode, scheduled tasks, change review, and plugin permissions.

## Requirements

- macOS 14.0 or later
- Xcode 15+ (Swift 6)
- A [DeepSeek API key](https://platform.deepseek.com/)

## Build & Run

1. Open `DeepSeekCode.xcodeproj` in Xcode.
2. Select the **DeepSeekCode** scheme and your Mac as the run destination.
3. Press **⌘R** to build and run.

From the command line (with full Xcode installed):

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

Dangerous shell patterns (`rm`, `sudo`, `git push`, etc.) always require approval regardless of policy.

## Tests

Unit tests cover command safety classification and workspace path resolution:

```bash
xcodebuild test -scheme DeepSeekCode -destination 'platform=macOS'
```

### Live API smoke test (optional)

Verifies streaming against the real DeepSeek endpoint:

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
  AppState.swift          # Global state, approvals, persistence
  Services/
    AgentRunner.swift     # Agent loop
    DeepSeekClient.swift  # Streaming API client
    ToolExecutor.swift    # Local tools
    CommandSafety.swift   # Shell command risk classification
  Views/                  # SwiftUI UI
DeepSeekCodeTests/        # Unit & integration tests
```

## Security Notes

- The app **does not use the App Sandbox** so it can run builds, tests, and git like a developer tool.
- `run_command` is a guardrail (heuristic), not a sandbox. Review approvals carefully in **Full access** mode.
- Never commit API keys. The key lives only in your Keychain.
