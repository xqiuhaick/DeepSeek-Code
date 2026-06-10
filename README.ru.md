# DeepSeek Code

**Нативная macOS IDE в стиле Codex для DeepSeek**

[English](./README.md) | [简体中文](./README.zh-CN.md) | Русский

DeepSeek Code — это **нативная macOS IDE с агентом для программирования**, написанная с нуля на **Swift/SwiftUI**. Проект следует рабочему процессу агента в духе **Cursor Codex** и заимствует идеи продукта у [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI) (**DeepseekIDE**) — но реализован нативно, без Electron.

> **Отказ от ответственности:** это независимый неофициальный проект. Он не связан с DeepSeek, не одобрен и не спонсируется компанией DeepSeek. См. [ATTRIBUTION.md](./ATTRIBUTION.md).

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

## Что это за проект?

### Связь с DeepseekIDE

| | [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI) (DeepseekIDE) | **DeepSeek Code** (этот репозиторий) |
|---|---|---|
| **Стек** | Electron + Web UI | Нативный SwiftUI |
| **Платформы** | macOS / Windows / Linux | macOS 26 (рекомендуется) |
| **Модель агента** | Цикл инструментов в стиле Codex + рабочая область | Тот же подход, переписан на Swift |
| **Лицензия** | MIT | MIT (отдельный репозиторий) |

DeepSeek Code **не является** форком DeepseekIDE. Это **DeepSeek IDE в стиле Codex**, переписанная на Swift: вызов инструментов, политики одобрения, режим планирования, MCP/skills, запланированные задачи, мосты телефон/IM и просмотр изменений — с нативной производительностью и интерфейсом macOS.

### Где проявляется UX в стиле Codex

- **Боковая панель** — новый чат, поиск, плагины, автоматизация, подключение телефона; иконка + подпись, как в оболочке Codex
- **Плавающая карточка ввода** — модель, режим одобрения и контекст рабочей области внутри поля ввода
- **Карточки одобрения команд** — «да / всегда разрешать / нет и указать агенту» — интерактивный выбор вместо системных диалогов
- **Правая панель инструментов** — план, изменения, браузер и терминал для каждого потока
- **⌘K поиск диалогов** — быстрый переключатель в стиле Codex
- **Тепловая карта токенов** — видимость расхода на длинных задачах агента

## Скриншоты

<p align="center">
  <img src="docs/screenshots/00-hero.png" width="400" alt="Главный экран (светлая тема)">
  <img src="docs/screenshots/00-hero-dark.png" width="400" alt="Главный экран (тёмная тема)">
</p>
<p align="center"><em>Главный экран в светлой и тёмной теме: быстрые действия, тепловая карта за 90 дней и контекст рабочей области.</em></p>

<p align="center">
  <img src="docs/screenshots/01-browser.png" width="400" alt="Встроенный браузер">
  <img src="docs/screenshots/05-terminal.png" width="400" alt="Встроенный терминал">
</p>
<p align="center"><em>Встроенный браузер для локальных dev-серверов; терминал рядом с чатом.</em></p>

<p align="center">
  <img src="docs/screenshots/02-phone-connection.png" width="400" alt="Подключение телефона">
  <img src="docs/screenshots/04-schedule.png" width="400" alt="Запланированные задачи">
</p>
<p align="center"><em>Feishu / Lark / WeChat / OpenClaw; автоматизация по расписанию.</em></p>

<p align="center">
  <img src="docs/screenshots/03-plugins.png" width="400" alt="Плагины и права инструментов">
  <img src="docs/screenshots/06-settings.png" width="400" alt="Права рабочей области">
</p>
<p align="center"><em>Встроенные инструменты и маркетплейс плагинов; доступ и одобрения.</em></p>

<p align="center">
  <img src="docs/screenshots/07-approval.png" width="520" alt="Одобрение команды">
</p>
<p align="center"><em>Карточка одобрения: разрешить раз, всегда разрешать похожие команды или отклонить и направить агента.</em></p>

## Возможности

| Область | Что включено |
|------|----------------|
| **Цикл агента** | Потоковый чат, вызов инструментов, таймлайн ходов, slash-команды, боковые диалоги |
| **Рабочая область** | Только чтение / запись в workspace / полный доступ с ограничениями путей |
| **Одобрения** | Авто, правки+команды или всё вручную; опасные shell-паттерны всегда блокируются |
| **План и задачи** | Панель плана, markdown-файлы, цели, todo на поток |
| **Изменения** | Diff-панель, code review, дерево файлов и превью |
| **MCP** | Настройка серверов, stdio/SSE, прогрессивный `mcp_search` |
| **Skills** | Обнаружение с диска, runtime, панель настроек |
| **Расписание** | Cron-подобные задачи, HTTP tick, фоновый планировщик |
| **Телефон / IM** | Feishu, Lark, WeChat QR, шлюз OpenClaw |
| **Встроенные инструменты** | Браузер, терминал, веб-поиск, git |
| **Плагины** | Маркетплейс с областями прав |
| **Экономия токенов** | Тепловая карта сессии, cache hit/miss |

## Требования

- **macOS 26** (рекомендуется) — разработка и тесты на macOS 26; UI под нативный стиль macOS 26 (`Theme.swift`). Более старые версии не гарантируются.
- Xcode 15+ (Swift 6)
- [Ключ API DeepSeek](https://platform.deepseek.com/)

Опционально:

- [OpenClaw CLI](https://openclaw.ai) — шлюз / телефон
- MCP-серверы в настройках
- OAuth Feishu / Lark

## Сборка и запуск

1. Откройте `DeepSeekCode.xcodeproj` в Xcode.
2. Выберите схему **DeepSeekCode** и Mac как цель.
3. Нажмите **⌘R**.

```bash
xcodebuild -scheme DeepSeekCode -configuration Debug build
```

## API-ключ

1. Запустите приложение → **Настройки** (⌘,).
2. Вставьте ключ DeepSeek API. Он хранится в **связке ключей macOS**.
3. Выберите модель:
   - **DeepSeek V4 Flash** — с вызовом инструментов (режим агента).
   - **DeepSeek V4 Pro** — рассуждение без инструментов.

## Рабочая область и права

| Режим | Поведение |
|------|----------|
| **Только чтение** | Чтение, list, grep — без записи и shell |
| **Запись в workspace** | Чтение/запись только в выбранной папке проекта |
| **Полный доступ** | Абсолютные пути; используйте осторожно |

**Политика одобрения:**

- **Авто** — быстрее, менее безопасно
- **Правки и команды** — чтение автоматически; запись и shell требуют одобрения
- **Всё вручную** — каждый вызов инструмента

Опасные команды (`rm`, `sudo`, `git push` и т.д.) всегда требуют одобрения. См. скриншот карточки одобрения выше.

## MCP и Skills

- **MCP:** Настройки → MCP. stdio и HTTP/SSE. Прогрессивное обнаружение инструментов.
- **Skills:** Папки skills на диске; приложение регистрирует их автоматически.

## Расписание и телефон

- **Расписание:** Панель автоматизации. Локальный HTTP-сервер для tick-событий.
- **Телефон / IM:** Feishu, Lark, WeChat или OpenClaw. WeChat — экспериментальный iLink QR. См. [ATTRIBUTION.md](./ATTRIBUTION.md).

## Тесты

```bash
xcodebuild test -scheme DeepSeekCode -destination 'platform=macOS'
```

| Набор | Покрытие |
|-------|--------|
| `CommandSafetyTests` | Классификация риска shell-команд |
| `WorkspacePathResolverTests` | Разрешение путей workspace |
| `MCPServiceTests` | Парсинг конфигурации MCP |
| `SkillRuntimeTests` | Загрузка skills |
| `OpenClawServiceTests` | Обнаружение OpenClaw CLI |
| `PhoneConnectionServiceTests` | Парсинг URL dashboard |

### Дымовой тест API (опционально)

```bash
DEEPSEEK_API_KEY=sk-your-key xcodebuild test \
  -scheme DeepSeekCode \
  -destination 'platform=macOS' \
  -only-testing:DeepSeekCodeTests/AgentLoopIntegrationTests
```

## Сеть (ATS)

HTTPS к `api.deepseek.com` разрешён по умолчанию. `localhost` / `127.0.0.1` могут использовать HTTP.

## Структура проекта

```
DeepSeekCode/
  AppState.swift
  Models/
  Services/       # AgentRunner, DeepSeekClient, ToolExecutor, MCP, Skills, ...
  Views/          # SwiftUI
DeepSeekCodeTests/
```

## Безопасность

- **App Sandbox отключён** — как у инструмента разработчика.
- `run_command` — эвристики (`CommandSafety`), не настоящая песочница.
- Ключи только в Keychain.
- Уязвимости — [SECURITY.md](./SECURITY.md), email: qiuhaiarg@outlook.com

## Участие

См. [CONTRIBUTING.md](./CONTRIBUTING.md). Issue и Pull Request приветствуются.

## Лицензия

MIT — [LICENSE](./LICENSE).

**Нативная реализация в стиле Codex**, вдохновлённая [DeepSeek GUI](https://github.com/XingYu-Zhong/DeepSeek-GUI) (DeepseekIDE). Подробнее: [ATTRIBUTION.md](./ATTRIBUTION.md).
