# Security Policy

Thank you for helping keep DeepSeek Code and its users safe.

## Supported Versions

Security fixes are applied to the latest code on the default branch and the latest published release when practical. Older releases may not receive patches.

## Reporting a Vulnerability

**Do not open public issues for security-sensitive bugs.**

Report vulnerabilities privately via one of:

- **GitHub Security Advisories** — use the repository's "Report a vulnerability" flow once the repo is public
- **Maintainer contact** — add a private security contact email or GitHub handle here before publishing

When reporting, please include:

- A clear description of the issue
- Affected version, commit, or release tag
- Reproduction steps or proof of concept
- Impact assessment (data exposure, RCE, privilege escalation, etc.)
- Suggested mitigation if you have one

## Response Expectations

Maintainers aim to:

- Acknowledge new reports within a few business days
- Confirm whether the issue is in scope
- Keep the reporter informed during triage
- Ship a fix or mitigation as quickly as responsibly possible

## In Scope

Please report issues such as:

- Remote code execution or unintended command execution
- Workspace sandbox bypass or unsafe path traversal
- Credential, token, or API key leakage (Keychain, logs, crash reports)
- Unsafe defaults in approval policies or tool auto-execution
- Vulnerabilities in bundled local HTTP servers (schedule tick, claw webhook)
- MCP / skill loading paths that allow arbitrary code execution without user consent

## Out of Scope

- Social engineering or phishing against third-party APIs (DeepSeek, WeChat, Feishu, etc.)
- Issues requiring physical access to an unlocked Mac
- Bugs in third-party services this app integrates with

## Safe Usage Reminders

- DeepSeek Code is **not sandboxed** by design — it runs shell commands and edits files like a developer tool.
- Use **workspace-write** or stricter approval policies unless you fully trust the agent and workspace.
- Treat **Full access** mode and **auto-approve** as high-risk configurations.
- Never paste API keys into issues, screenshots, or chat logs you plan to share publicly.

Please avoid public disclosure until a fix or mitigation is available and maintainers have had reasonable time to respond.
