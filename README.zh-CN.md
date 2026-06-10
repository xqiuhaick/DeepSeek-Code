# DeepSeek Code

**Codex 风格的原生 macOS DeepSeek IDE**

[English](./README.md) | [简体中文](./README.zh-CN.md) | [Русский](./README.ru.md)

DeepSeek Code 是用 **Swift/SwiftUI** 从零编写的原生 macOS 编程智能体 IDE。产品形态对标 **Cursor Codex** 式的 agent 工作流，功能与交互借鉴自 [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI)（**DeepseekIDE**）—— 但不再依赖 Electron，而是完全原生落地。

> **免责声明：** 本项目为独立、非官方作品，与 DeepSeek 无任何隶属、背书或赞助关系。借鉴来源与第三方集成说明见 [ATTRIBUTION.md](./ATTRIBUTION.md)。

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

## 项目定位

### 与 DeepseekIDE 的关系

| | [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI)（DeepseekIDE） | **DeepSeek Code**（本项目） |
|---|---|---|
| **技术栈** | Electron + Web UI | 原生 SwiftUI |
| **平台** | macOS / Windows / Linux | macOS 26（推荐） |
| **Agent 范式** | Codex 式工具循环 + 工作区 | 同款思路，Swift 独立重写 |
| **源码** | MIT 开源 | MIT 开源（本仓库） |

DeepSeek Code **不是** DeepseekIDE 的 fork，而是用 Swift 重新实现的 **Codex 风格 DeepSeek IDE**：保留 agent 读写信令、审批策略、计划模式、MCP/Skills、定时任务、手机桥接等核心体验，同时获得原生 macOS 的性能与界面质感。

### Codex 风格体现在哪

- **侧栏导航** — 新对话、搜索、插件、自动化、连接手机；单列图标 + 标签，类似 Codex 工作区切换
- **浮动输入卡片** — 模型、审批模式、工作区上下文收在输入框内，而非散落菜单
- **命令审批卡片** — 「是 / 始终允许 / 否并指导」交互式选项，而非生硬系统弹窗
- **右侧工具轨** — 计划、变更、浏览器、终端可按会话并排切换
- **⌘K 会话搜索** — Codex 式 quick switcher，快速跳转历史对话
- **Token 用量热力图** — 会话级成本可视化，方便观察长任务 ROI

## 界面预览

<p align="center">
  <img src="docs/screenshots/00-hero.png" width="400" alt="新对话主界面（浅色）">
  <img src="docs/screenshots/00-hero-dark.png" width="400" alt="新对话主界面（深色）">
</p>
<p align="center"><em>新对话主界面，支持浅色 / 深色模式：快捷入口、90 天用量热力图与工作区上下文。</em></p>

<p align="center">
  <img src="docs/screenshots/01-browser.png" width="400" alt="内置浏览器">
  <img src="docs/screenshots/05-terminal.png" width="400" alt="内置终端">
</p>
<p align="center"><em>右侧内置浏览器预览本地 dev server；内置终端与对话并排。</em></p>

<p align="center">
  <img src="docs/screenshots/02-phone-connection.png" width="400" alt="手机连接">
  <img src="docs/screenshots/04-schedule.png" width="400" alt="定时任务">
</p>
<p align="center"><em>飞书 / Lark / 微信 / OpenClaw 手机连接；自动化定时任务。</em></p>

<p align="center">
  <img src="docs/screenshots/03-plugins.png" width="400" alt="插件与工具权限">
  <img src="docs/screenshots/06-settings.png" width="400" alt="权限与审批设置">
</p>
<p align="center"><em>内置工具与插件市场；工作区权限与审批策略。</em></p>

<p align="center">
  <img src="docs/screenshots/07-approval.png" width="520" alt="命令审批交互">
</p>
<p align="center"><em>命令审批卡片：允许一次、始终允许同类命令，或拒绝并指导 Agent 调整。</em></p>

## 功能概览

| 模块 | 能力 |
|------|------|
| **智能体循环** | 流式对话、工具调用、轮次时间线、斜杠命令、侧对话 |
| **工作区** | 只读 / 工作区写入 / 完全访问 三种模式，带路径护栏 |
| **审批策略** | 自动批准、编辑+命令需批、全部需批；危险 Shell 模式始终拦截 |
| **计划与待办** | 计划面板、Markdown 计划文件、目标追踪、会话级 Todo |
| **变更审查** | Diff 审查侧栏、代码审查发现、文件树与预览面板 |
| **MCP** | 服务端配置界面，stdio/SSE 传输，渐进式 `mcp_search` 工具发现 |
| **Skills** | 从磁盘自动发现、运行时加载、设置面板管理 |
| **定时任务** | 类 Cron 调度、HTTP tick 服务、后台调度辅助 |
| **手机 / IM** | 飞书、Lark、微信扫码登录、OpenClaw 网关连接 |
| **内置工具** | 浏览器面板、终端面板、网页搜索/抓取、Git 辅助 |
| **插件** | 按权限范围管理的插件市场 |
| **Token 经济** | 会话用量热力图、缓存命中/未命中追踪 |

## 环境要求

- **macOS 26**（推荐）— 本项目在此环境下开发与测试，UI 按 macOS 26 原生风格调校（见 `Theme.swift`）。更低版本的 macOS 未做兼容性保证。
- Xcode 15+（Swift 6）
- [DeepSeek API Key](https://platform.deepseek.com/)

可选集成：

- [OpenClaw CLI](https://openclaw.ai) — 网关 / 手机连接
- 在设置中自行配置的 MCP 服务器
- 飞书 / Lark OAuth 应用凭据（用于手机桥接）

## 构建与运行

1. 用 Xcode 打开 `DeepSeekCode.xcodeproj`。
2. 选择 **DeepSeekCode** scheme，运行目标选你的 Mac。
3. 按 **⌘R** 构建并运行。

命令行构建（需要完整 Xcode，不能只有 Command Line Tools）：

```bash
xcodebuild -scheme DeepSeekCode -configuration Debug build
```

## API Key 配置

1. 启动应用，打开 **设置**（⌘,）。
2. 粘贴 DeepSeek API Key。密钥保存在 **系统钥匙串** 中，不会以明文写入偏好设置。
3. 选择模型：
   - **DeepSeek V4 Flash** — 支持工具调用（智能体模式）。
   - **DeepSeek V4 Pro** — 深度推理，仅对话（不支持工具）。

## 工作区与权限

| 模式 | 行为 |
|------|------|
| **只读** | 可读文件、列目录、grep — 不可写入或执行 Shell |
| **工作区写入** | 只能在所选项目文件夹内读写；工作区外路径会被拦截 |
| **完全访问** | 允许绝对路径；请谨慎使用 |

**审批策略** 决定工具调用何时暂停等待你确认：

- **自动批准** — 最快，安全性最低
- **编辑与命令需批** — 读取自动执行；写入和 Shell 命令需审批（`git status` 等安全命令可能自动通过）
- **全部需批** — 每次工具调用都需要审批

无论策略如何，危险 Shell 模式（`rm`、`sudo`、`git push` 等）始终需要审批。交互样式见上文「命令审批卡片」截图。

## MCP 与 Skills

- **MCP：** 在 设置 → MCP 中添加服务器。支持 stdio 和 HTTP/SSE 传输。工具目录较大时采用渐进式发现，避免每轮把完整工具列表塞进 prompt。
- **Skills：** 将 skill 文件夹放在磁盘上，应用会自动发现并注册。在 设置 → Skills 中管理启用状态。

## 定时任务与手机连接

- **定时任务：** 在自动化面板创建周期性任务。本地 HTTP 服务接收 tick 事件；应用打开时，后台辅助脚本可触发执行。
- **手机 / IM：** 在手机连接面板接入飞书、Lark、微信或 OpenClaw。微信使用实验性 iLink 扫码流程 — 详见 [ATTRIBUTION.md](./ATTRIBUTION.md)。

## 测试

```bash
xcodebuild test -scheme DeepSeekCode -destination 'platform=macOS'
```

测试套件：

| 套件 | 覆盖范围 |
|------|----------|
| `CommandSafetyTests` | Shell 命令风险分类 |
| `WorkspacePathResolverTests` | 工作区路径解析 |
| `MCPServiceTests` | MCP 配置解析 |
| `SkillRuntimeTests` | Skill 加载 |
| `OpenClawServiceTests` | OpenClaw CLI 检测 |
| `PhoneConnectionServiceTests` | Dashboard URL 解析 |

### 在线 API 冒烟测试（可选）

验证与真实 DeepSeek 端点的流式连接：

```bash
DEEPSEEK_API_KEY=sk-your-key xcodebuild test \
  -scheme DeepSeekCode \
  -destination 'platform=macOS' \
  -only-testing:DeepSeekCodeTests/AgentLoopIntegrationTests
```

## 网络（App Transport Security）

默认允许访问 `api.deepseek.com` 的 HTTPS。本地开发端点（`localhost`、`127.0.0.1`）可使用 HTTP。若在设置中自定义 API 基础 URL 到其他主机，请在 `Info.plist` 中添加 ATS 例外，或改用 HTTPS。

## 项目结构

```
DeepSeekCode/
  AppState.swift              # 全局状态、审批、持久化
  Models/                     # 对话、智能体、调度、用量模型
  Services/
    AgentRunner.swift         # 智能体循环
    DeepSeekClient.swift      # 流式 API 客户端
    ToolExecutor.swift        # 本地工具
    MCPService.swift          # MCP 服务管理
    SkillRuntime.swift        # Skills 发现与执行
    PhoneConnectionService.swift
    BackgroundScheduleService.swift
    ...
  Views/                      # SwiftUI 界面
DeepSeekCodeTests/            # 单元测试与集成测试
```

## 安全说明

- 应用 **未启用 App Sandbox**，以便像开发者工具一样运行构建、测试和 Git 命令。
- `run_command` 使用启发式护栏（`CommandSafety`），并非真正的沙箱。在 **完全访问** 模式下请仔细审查审批。
- API Key 仅保存在钥匙串中，切勿将密钥提交到仓库。
- 漏洞请私下报告 — 见 [SECURITY.md](./SECURITY.md)。

## 参与贡献

详见 [CONTRIBUTING.md](./CONTRIBUTING.md)。欢迎提交 Issue 和 Pull Request。

## 许可证

MIT — 见 [LICENSE](./LICENSE)。

**Codex 风格原生重写**的 DeepSeek IDE，产品设计灵感来自 [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI)（DeepseekIDE）。详情见 [ATTRIBUTION.md](./ATTRIBUTION.md)。
