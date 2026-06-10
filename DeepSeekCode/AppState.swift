import SwiftUI
import Observation
import AppKit

// MARK: - Approval

enum ApprovalDecision { case approve, approveAlways, deny }

@MainActor
struct MainNavigationSnapshot: Equatable {
    var selectedThreadId: UUID?
    var showSettingsPanel: Bool
    var showPluginsPanel: Bool
    var showAutomationPanel: Bool
    var showPhoneConnectionPanel: Bool

    init(from state: AppState) {
        selectedThreadId = state.selectedThreadId
        showSettingsPanel = state.showSettingsPanel
        showPluginsPanel = state.showPluginsPanel
        showAutomationPanel = state.showAutomationPanel
        showPhoneConnectionPanel = state.showPhoneConnectionPanel
    }

    func apply(to state: AppState) {
        state.selectedThreadId = selectedThreadId
        state.showSettingsPanel = showSettingsPanel
        state.showPluginsPanel = showPluginsPanel
        state.showAutomationPanel = showAutomationPanel
        state.showPhoneConnectionPanel = showPhoneConnectionPanel
    }
}

/// Usage snapshot taken when a task run starts, so the run reports only its own delta.
struct TaskRunBaseline {
    var prompt: Int
    var completion: Int
    var cacheHit: Int
    var cacheMiss: Int
    var startedAt: Date
}

// MARK: - AppState

@Observable
@MainActor
final class AppState {

    // MARK: Threads

    var threads: [ChatThread] = []
    var archivedThreads: [ChatThread] = []
    var selectedThreadId: UUID?

    /// Persisted project folders, including ones that have no conversations yet.
    var projectPaths: [String] = []
    /// Pinned threads shown in the sidebar "置顶" section (order preserved).
    var pinnedThreadIds: [UUID] = []
    /// Custom display labels for project folders (path → alias).
    var projectLabels: [String: String] = [:]
    /// Projects removed from the sidebar; threads may still reference these paths.
    var hiddenProjectPaths: Set<String> = []

    /// Right-hand plan/tasks panel visibility (toggled from the toolbar).
    var showPlanPanel: Bool = false
    /// Right-hand "本轮变更" change-review panel visibility (mutually exclusive with the plan panel).
    var showChangesPanel: Bool = false
    /// Right-hand in-app browser for previewing local dev servers and HTML.
    var showBrowserPanel: Bool = false
    /// Left file tree panel in chat view.
    var showFileTreePanel: Bool = false
    /// Right-hand file preview panel.
    var showFilePreviewPanel: Bool = false
    var showSidePanel: Bool = false
    var showTerminalPanel: Bool = false
    var showGoalPanel: Bool = false
    var showReviewPanel: Bool = false
    var showPlanMarkdownPanel: Bool = false
    var selectedPreviewPath: String?
    var activeSideThreadId: UUID?
    var pendingBrowserURL: String?
    /// Settings page visibility in the main detail column.
    var showSettingsPanel: Bool = false
    /// Plugins management page visibility (full-window, like settings).
    var showPluginsPanel: Bool = false
    /// Automation / schedule page visibility (full-window, like settings).
    var showAutomationPanel: Bool = false
    /// Phone connection page visibility (full-window, like settings).
    var showPhoneConnectionPanel: Bool = false
    /// Left sidebar visibility (toggled from the single toolbar control).
    var showSidebar: Bool = true
    /// Card-based right tool rail (files / side chat / browser / review / terminal).
    var showRightToolRail: Bool = true
    /// Centered conversation search overlay (Codex-style quick switcher).
    var showConversationSearch: Bool = false

    @ObservationIgnored private var navigationBackStack: [MainNavigationSnapshot] = []
    @ObservationIgnored private var navigationForwardStack: [MainNavigationSnapshot] = []

    var canNavigateBack: Bool { !navigationBackStack.isEmpty }
    var canNavigateForward: Bool { !navigationForwardStack.isEmpty }

    var isMainPanelOpen: Bool {
        showSettingsPanel || showPluginsPanel || showAutomationPanel || showPhoneConnectionPanel
    }

    private func closeAllMainPanels(in snap: inout MainNavigationSnapshot) {
        snap.showSettingsPanel = false
        snap.showPluginsPanel = false
        snap.showAutomationPanel = false
        snap.showPhoneConnectionPanel = false
    }

    func openSettingsPanel() {
        navigateMain { snap in
            closeAllMainPanels(in: &snap)
            snap.showSettingsPanel = true
        }
    }

    func openPluginsPanel() {
        navigateMain { snap in
            closeAllMainPanels(in: &snap)
            snap.showPluginsPanel = true
        }
    }

    func openAutomationPanel() {
        navigateMain { snap in
            closeAllMainPanels(in: &snap)
            snap.showAutomationPanel = true
        }
    }

    func openPhoneConnectionPanel() {
        navigateMain { snap in
            closeAllMainPanels(in: &snap)
            snap.showPhoneConnectionPanel = true
        }
    }

    func openConversationSearch() {
        showConversationSearch = true
    }

    func selectThread(_ id: UUID) {
        if isMainPanelOpen {
            navigateMain { snap in
                snap.selectedThreadId = id
                closeAllMainPanels(in: &snap)
            }
        } else {
            selectedThreadId = id
        }
        if let thread = threads.first(where: { $0.id == id }) {
            thread.hasUnread = false
            if thread.mode == .plan { revealPlanPanel() }
        }
    }

    func closeMainPanels() {
        guard isMainPanelOpen else { return }
        navigateMain { snap in
            closeAllMainPanels(in: &snap)
        }
    }

    func navigateBack() {
        guard let previous = navigationBackStack.popLast() else { return }
        navigationForwardStack.append(MainNavigationSnapshot(from: self))
        previous.apply(to: self)
    }

    func navigateForward() {
        guard let next = navigationForwardStack.popLast() else { return }
        navigationBackStack.append(MainNavigationSnapshot(from: self))
        next.apply(to: self)
    }

    private func navigateMain(_ transform: (inout MainNavigationSnapshot) -> Void) {
        let current = MainNavigationSnapshot(from: self)
        var next = current
        transform(&next)
        guard current != next else { return }
        navigationBackStack.append(current)
        navigationForwardStack.removeAll()
        next.apply(to: self)
    }
    /// Left sidebar width — clamped to `Theme.sidebarMinWidth`…`Theme.sidebarMaxWidth`.
    var sidebarWidth: CGFloat = Theme.sidebarDefaultWidth
    /// Right tool rail width — clamped to `Theme.rightToolRailMinWidth`…`Theme.rightToolRailMaxWidth`.
    var rightToolRailWidth: CGFloat = Theme.rightToolRailDefaultWidth

    @ObservationIgnored private var persistTask: Task<Void, Never>?
    @ObservationIgnored private var cachedAllProjectPaths: [String]?
    @ObservationIgnored private var allProjectPathsDirty = true

    /// Open the goal panel (includes the task plan) and hide other right-hand panels.
    func revealPlanPanel() {
        showBrowserPanel = false
        showChangesPanel = false
        showFileTreePanel = false
        showFilePreviewPanel = false
        showRightToolRail = true
        showGoalPanel = true
    }

    /// Show the plan panel while the agent is working when the thread is in plan mode
    /// or already has tracked todos.
    func revealPlanPanelForAgent(in thread: ChatThread) {
        if thread.mode == .plan || !thread.todos.isEmpty {
            revealPlanPanel()
        }
    }

    /// Show one right-hand panel; closing the active panel if tapped again.
    func toggleRightPanel(browser: Bool = false, changes: Bool = false, plan: Bool = false,
                          review: Bool = false, goal: Bool = false, planDoc: Bool = false, side: Bool = false,
                          files: Bool = false, preview: Bool = false, terminal: Bool = false) {
        func closeOthers(except: Set<String> = []) {
            if !except.contains("browser") { showBrowserPanel = false }
            if !except.contains("changes") { showChangesPanel = false }
            if !except.contains("plan") { showPlanPanel = false }
            if !except.contains("review") { showReviewPanel = false }
            if !except.contains("goal") { showGoalPanel = false }
            if !except.contains("planDoc") { showPlanMarkdownPanel = false }
            if !except.contains("side") { showSidePanel = false }
            if !except.contains("terminal") { showTerminalPanel = false }
            if !except.contains("files") { showFileTreePanel = false }
            if !except.contains("preview") { showFilePreviewPanel = false }
        }
        if browser {
            let opening = !showBrowserPanel
            closeOthers(except: opening ? ["browser"] : [])
            showBrowserPanel = opening
        } else if changes {
            let opening = !showChangesPanel
            closeOthers(except: opening ? ["changes"] : [])
            showChangesPanel = opening
        } else if plan {
            let opening = !showPlanPanel
            closeOthers(except: opening ? ["plan"] : [])
            showPlanPanel = opening
        } else if review {
            let opening = !showReviewPanel
            closeOthers(except: opening ? ["review"] : [])
            showReviewPanel = opening
        } else if goal {
            let opening = !showGoalPanel
            closeOthers(except: opening ? ["goal"] : [])
            showGoalPanel = opening
        } else if planDoc {
            let opening = !showPlanMarkdownPanel
            closeOthers(except: opening ? ["planDoc"] : [])
            showPlanMarkdownPanel = opening
        } else if side {
            let opening = !showSidePanel
            closeOthers(except: opening ? ["side"] : [])
            showSidePanel = opening
        } else if files {
            let opening = !showFileTreePanel
            closeOthers(except: opening ? ["files", "preview"] : [])
            showFileTreePanel = opening
        } else if preview {
            let opening = !showFilePreviewPanel
            closeOthers(except: opening ? ["files", "preview"] : [])
            showFilePreviewPanel = opening
        } else if terminal {
            let opening = !showTerminalPanel
            closeOthers(except: opening ? ["terminal"] : [])
            showTerminalPanel = opening
        }
    }

    /// Card-based right tool rail — toggles the matching panel in-place on the rail.
    func toggleRightTool(_ tool: RightToolKind, in thread: ChatThread) {
        let opening = !isRightToolActive(tool)
        withAnimation(.easeOut(duration: 0.18)) {
            if opening { showRightToolRail = true }
            switch tool {
            case .files:
                toggleRightPanel(files: true)
            case .browser:
                toggleRightPanel(browser: true)
            case .review:
                if opening {
                    if !thread.reviewFindings.isEmpty && thread.changedFileCount == 0 {
                        toggleRightPanel(review: true)
                    } else {
                        toggleRightPanel(changes: true)
                    }
                } else {
                    showChangesPanel = false
                    showReviewPanel = false
                }
            case .goal:
                toggleRightPanel(goal: true)
            case .terminal:
                toggleRightPanel(terminal: true)
            }
        }
    }

    func isRightToolActive(_ tool: RightToolKind) -> Bool {
        switch tool {
        case .files:     return showFileTreePanel || showFilePreviewPanel
        case .browser:   return showBrowserPanel
        case .review:    return showChangesPanel || showReviewPanel
        case .goal:        return showGoalPanel
        case .terminal:  return showTerminalPanel
        }
    }

    /// Panels opened from the title bar (plan / plan doc).
    var isTitleBarRightPanelOpen: Bool {
        showPlanMarkdownPanel || showPlanPanel
    }

    /// Tool currently expanded inside the right rail.
    var activeRightTool: RightToolKind? {
        if showTerminalPanel { return .terminal }
        if showBrowserPanel { return .browser }
        if showChangesPanel || showReviewPanel { return .review }
        if showGoalPanel { return .goal }
        if showFileTreePanel || showFilePreviewPanel { return .files }
        return nil
    }

    func closeActiveRightTool() {
        guard activeRightTool != nil else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            showFileTreePanel = false
            showFilePreviewPanel = false
            showSidePanel = false
            showBrowserPanel = false
            showChangesPanel = false
            showReviewPanel = false
            showGoalPanel = false
            showTerminalPanel = false
            selectedPreviewPath = nil
        }
    }

    // MARK: Phone connection

    var phoneConnectionStatus = PhoneConnectionStatus.idle
    var isCheckingPhoneConnection = false
    var phoneInstallQR = PhoneInstallQRSession()
    var phoneImBindingLabel: String? {
        get {
            let value = UserDefaults.standard.string(forKey: "ds_phoneImBinding") ?? ""
            return value.isEmpty ? nil : value
        }
        set {
            if let newValue, !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: "ds_phoneImBinding")
            } else {
                UserDefaults.standard.removeObject(forKey: "ds_phoneImBinding")
            }
        }
    }

    @ObservationIgnored private var phoneInstallPollTask: Task<Void, Never>?
    @ObservationIgnored private var phoneInstallSession: PhoneInstallStart?
    @ObservationIgnored private var weixinThreadIds: [String: UUID] = AppState.loadWeixinThreadIds()

    // MARK: Schedule

    var scheduledTasks: [ScheduledTask] = []
    /// Automation task run history, newest-last. Persisted.
    var taskRuns: [TaskRun] = []

    // MARK: Agent config

    let agentSettings = AgentSettings()
    let usageStore = UsageStore()
    let pluginManager = PluginManager()
    let clawService = ClawService()
    let messageQueue = MessageQueue()
    let scheduleServer = ScheduleHTTPServer()
    @ObservationIgnored private let runner = AgentRunner()
    @ObservationIgnored private let scheduleEngine = ScheduleEngine()
    @ObservationIgnored private let toolHost = LocalToolHost()
    @ObservationIgnored private var readTracker = ReadTracker()

    /// Tools the user chose to "always allow" for this session.
    @ObservationIgnored private var sessionAutoApprove: Set<ToolKind> = []
    @ObservationIgnored private var pendingApprovals: [UUID: CheckedContinuation<Bool, Never>] = [:]

    /// Per-run usage baselines, so a finished task run can report only its own token delta.
    @ObservationIgnored private var taskRunBaselines: [UUID: TaskRunBaseline] = [:]

    // MARK: Settings (persisted)

    /// Keychain account under which the DeepSeek API key is stored.
    static let apiKeyAccount = "deepseek_api_key"

    /// In-memory cache — keychain is read once at launch, not on every API call.
    @ObservationIgnored private var cachedAPIKey: String = ""

    /// API key, stored securely in the system keychain (never in UserDefaults).
    var apiKey: String {
        get { cachedAPIKey }
        set {
            cachedAPIKey = newValue
            Keychain.save(newValue, account: Self.apiKeyAccount)
        }
    }

    /// One-time migration: move any API key previously stored as plaintext in
    /// UserDefaults into the keychain, then scrub the old value.
    private static func migrateAPIKeyToKeychainIfNeeded() {
        let legacyKey = "ds_apiKey"
        guard let legacy = UserDefaults.standard.string(forKey: legacyKey), !legacy.isEmpty else { return }
        if Keychain.read(apiKeyAccount) == nil {
            Keychain.save(legacy, account: apiKeyAccount)
        }
        UserDefaults.standard.removeObject(forKey: legacyKey)
    }

    var selectedModel: DeepSeekModel = .flash {
        didSet { UserDefaults.standard.set(selectedModel.rawValue, forKey: "ds_model") }
    }

    private static func loadPersistedModel() -> DeepSeekModel {
        let raw = UserDefaults.standard.string(forKey: "ds_model") ?? DeepSeekModel.flash.rawValue
        if let model = DeepSeekModel(rawValue: raw) { return model }
        switch raw {
        case "deepseek-v4-flash", "deepseek-chat": return .flash
        case "deepseek-v4-pro", "deepseek-reasoner": return .pro
        default: return .flash
        }
    }

    // MARK: Init

    init() {
        Self.migrateAPIKeyToKeychainIfNeeded()
        selectedModel = Self.loadPersistedModel()
        cachedAPIKey = Keychain.read(Self.apiKeyAccount) ?? ""
        let loaded = Persistence.loadThreads()
        threads = loaded.filter { !$0.isArchived }
        archivedThreads = loaded.filter { $0.isArchived }
        scheduledTasks = Persistence.loadTasks()
        taskRuns = Persistence.loadTaskRuns()
        projectPaths = Persistence.loadProjects()
        let sidebarState = Persistence.loadSidebarState()
        pinnedThreadIds = sidebarState.pinnedThreadIds
        projectLabels = sidebarState.projectLabels
        hiddenProjectPaths = Set(sidebarState.hiddenProjectPaths)
        let storedSidebarWidth = UserDefaults.standard.double(forKey: "ds_sidebarWidth")
        if storedSidebarWidth > 0 {
            sidebarWidth = clampSidebarWidth(CGFloat(storedSidebarWidth))
        }
        let storedRightRailWidth = UserDefaults.standard.double(forKey: "ds_rightToolRailWidth")
        if storedRightRailWidth > 0 {
            rightToolRailWidth = clampRightToolRailWidth(CGFloat(storedRightRailWidth))
        }
        selectedThreadId = threads.first?.id
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.persist(debounced: false)
                self?.usageStore.flushSave()
            }
        }
        scheduleEngine.start { [weak self] task in
            self?.runScheduledTask(task)
        } tasks: { [weak self] in
            self?.scheduledTasks ?? []
        }
        WeixinMessageService.shared.attach(appState: self)
        TurnNotificationService.requestPermission()
        startScheduleInfrastructure()
        startClawWebhook()
    }

    func startScheduleInfrastructure() {
        let secret = UserDefaults.standard.string(forKey: "ds_scheduleSecret") ?? UUID().uuidString
        UserDefaults.standard.set(secret, forKey: "ds_scheduleSecret")
        scheduleServer.start(port: 8788, secret: secret) { [weak self] in
            self?.backgroundScheduleTick()
        }
        if agentSettings.backgroundScheduleEnabled {
            try? BackgroundScheduleService.install(secret: secret)
        }
        if scheduledTasks.contains(where: \.enabled) {
            PowerSaveBlocker.acquire()
        }
    }

    private func backgroundScheduleTick() {
        let now = Date()
        for task in scheduledTasks where task.enabled {
            if let next = task.nextRun, next <= now {
                runScheduledTask(task)
            }
        }
    }

    func startClawWebhook() {
        ClawWebhookServer.shared.start { [weak self] channel, text in
            guard let self else { return }
            self.clawService.mirror(channel: nil, userId: channel, text: text, direction: .inbound)
            if let detected = ClawTaskDetector.detect(in: text, channelLabel: channel) {
                var task = ScheduledTask(name: detected.name, prompt: detected.prompt, recurrence: .daily(hour: 9, minute: 0))
                task.reschedule()
                addScheduledTask(task)
            }
        }
    }

    func onTurnCompleted(thread: ChatThread, summary: String) {
        if selectedThreadId != thread.id {
            thread.hasUnread = true
        }
        TurnNotificationService.notifyTurnComplete(threadTitle: thread.title, summary: summary)
    }

    func maybeFollowDevURL(from text: String, thread: ChatThread) {
        guard UserDefaults.standard.object(forKey: "ds_autoFollowDevURL") as? Bool ?? true,
              let url = DevURLDetector.firstURL(in: text) else { return }
        pendingBrowserURL = url.absoluteString
        showRightToolRail = true
        showBrowserPanel = true
        showFilePreviewPanel = false
        showChangesPanel = false
        showPlanPanel = false
    }

    func closeSidePanel() {
        showSidePanel = false
    }

    func clawDebugThread(for channel: ClawChannel) -> ChatThread {
        if let id = channel.debugThreadId, let existing = threads.first(where: { $0.id == id }) {
            return existing
        }
        let t = ChatThread(title: "Claw · \(channel.label)", mode: .code, workspacePath: channel.workspacePath)
        t.clawChannelId = channel.id
        threads.insert(t, at: 0)
        if let idx = clawService.channels.firstIndex(where: { $0.id == channel.id }) {
            clawService.channels[idx].debugThreadId = t.id
            clawService.save()
        }
        persist()
        return t
    }

    // MARK: Computed

    var selectedThread: ChatThread? {
        threads.first { $0.id == selectedThreadId }
    }

    // MARK: - Thread actions

    @discardableResult
    func newThread(mode: ThreadMode = .code, workspacePath: String? = nil) -> ChatThread {
        showSettingsPanel = false
        showPluginsPanel = false
        showAutomationPanel = false
        showPhoneConnectionPanel = false
        let thread = ChatThread(mode: mode, workspacePath: workspacePath ?? selectedThread?.workspacePath)
        threads.insert(thread, at: 0)
        selectedThreadId = thread.id
        if mode == .plan {
            revealPlanPanel()
        }
        usageStore.incrementSession()
        persist()
        return thread
    }

    func deleteThread(_ thread: ChatThread) {
        thread.cancelStreaming()
        threads.removeAll { $0.id == thread.id }
        archivedThreads.removeAll { $0.id == thread.id }
        unpinThread(thread)
        if selectedThreadId == thread.id {
            selectedThreadId = threads.first?.id
        }
        persist()
    }

    func setWorkspace(_ path: String?, for thread: ChatThread) {
        thread.workspacePath = path
        if let path, !path.isEmpty, !projectPaths.contains(path) {
            projectPaths.insert(path, at: 0)
            hiddenProjectPaths.remove(path)
            markProjectPathsDirty()
            persistProjects()
            persistSidebarState()
        } else {
            markProjectPathsDirty()
        }
        persist()
    }

    func clampSidebarWidth(_ width: CGFloat) -> CGFloat {
        min(Theme.sidebarMaxWidth, max(Theme.sidebarMinWidth, width))
    }

    func setSidebarWidth(_ width: CGFloat, persistToDisk: Bool = true) {
        sidebarWidth = clampSidebarWidth(width)
        if persistToDisk {
            UserDefaults.standard.set(Double(sidebarWidth), forKey: "ds_sidebarWidth")
        }
    }

    func persistSidebarWidth() {
        UserDefaults.standard.set(Double(sidebarWidth), forKey: "ds_sidebarWidth")
    }

    func clampRightToolRailWidth(_ width: CGFloat) -> CGFloat {
        min(Theme.rightToolRailMaxWidth, max(Theme.rightToolRailMinWidth, width))
    }

    func setRightToolRailWidth(_ width: CGFloat, persistToDisk: Bool = true) {
        rightToolRailWidth = clampRightToolRailWidth(width)
        if persistToDisk {
            UserDefaults.standard.set(Double(rightToolRailWidth), forKey: "ds_rightToolRailWidth")
        }
    }

    func persistRightToolRailWidth() {
        UserDefaults.standard.set(Double(rightToolRailWidth), forKey: "ds_rightToolRailWidth")
    }

    private func markProjectPathsDirty() {
        allProjectPathsDirty = true
    }

    // MARK: - Projects

    /// Every project folder to show in the sidebar: persisted projects first, then
    /// any folder referenced by a thread. De-duplicated, order preserved.
    var allProjectPaths: [String] {
        if allProjectPathsDirty || cachedAllProjectPaths == nil {
            var seen = Set<String>()
            var ordered: [String] = []
            for path in projectPaths where !path.isEmpty && !hiddenProjectPaths.contains(path) {
                if seen.insert(path).inserted { ordered.append(path) }
            }
            for thread in threads {
                if let path = thread.workspacePath,
                   !path.isEmpty,
                   !hiddenProjectPaths.contains(path),
                   seen.insert(path).inserted {
                    ordered.append(path)
                }
            }
            cachedAllProjectPaths = ordered
            allProjectPathsDirty = false
        }
        return cachedAllProjectPaths ?? []
    }

    func isProjectHidden(_ path: String?) -> Bool {
        guard let path, !path.isEmpty else { return false }
        return hiddenProjectPaths.contains(path)
    }

    /// Present a folder picker and register the chosen folder as a project.
    func addProject() {
        guard let path = WorkspaceAccess.pickFolder() else { return }
        hiddenProjectPaths.remove(path)
        if !projectPaths.contains(path) {
            projectPaths.insert(path, at: 0)
            persistProjects()
        }
        markProjectPathsDirty()
        persistSidebarState()
    }

    /// Remove a project from the sidebar list. Threads keep their workspace.
    func removeProject(_ path: String) {
        projectPaths.removeAll { $0 == path }
        projectLabels.removeValue(forKey: path)
        hiddenProjectPaths.insert(path)
        markProjectPathsDirty()
        persistProjects()
        persistSidebarState()
    }

    func projectDisplayName(for path: String) -> String {
        if let custom = projectLabels[path], !custom.isEmpty { return custom }
        return WorkspaceAccess.label(for: path)
    }

    func setProjectLabel(_ label: String, for path: String) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == WorkspaceAccess.label(for: path) {
            projectLabels.removeValue(forKey: path)
        } else {
            projectLabels[path] = trimmed
        }
        persistSidebarState()
    }

    func isPinned(_ thread: ChatThread) -> Bool {
        pinnedThreadIds.contains(thread.id)
    }

    func togglePinThread(_ thread: ChatThread) {
        if let index = pinnedThreadIds.firstIndex(of: thread.id) {
            pinnedThreadIds.remove(at: index)
        } else {
            pinnedThreadIds.insert(thread.id, at: 0)
        }
        persistSidebarState()
    }

    func unpinThread(_ thread: ChatThread) {
        pinnedThreadIds.removeAll { $0 == thread.id }
        persistSidebarState()
    }

    func pinnedThreads(from candidates: [ChatThread]) -> [ChatThread] {
        let byId = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0) })
        return pinnedThreadIds.compactMap { byId[$0] }
    }

    func persistSidebarState() {
        Persistence.saveSidebarState(
            Persistence.SidebarState(
                pinnedThreadIds: pinnedThreadIds,
                projectLabels: projectLabels,
                hiddenProjectPaths: Array(hiddenProjectPaths)
            )
        )
    }

    /// Start a new conversation that belongs to the given project folder.
    @discardableResult
    func newThreadInProject(_ path: String, mode: ThreadMode = .code) -> ChatThread {
        hiddenProjectPaths.remove(path)
        if !projectPaths.contains(path) {
            projectPaths.insert(path, at: 0)
            persistProjects()
        }
        markProjectPathsDirty()
        persistSidebarState()
        closeMainPanels()
        return newThread(mode: mode, workspacePath: path)
    }

    func persistProjects() {
        Persistence.saveProjects(projectPaths)
    }

    // MARK: - Sending / agent loop

    func sendMessage(_ text: String, attachments: [ComposerAttachment] = [], in thread: ChatThread) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return }

        if let slash = SlashCommand.match(trimmed) {
            if handleSlashCommand(slash.command, args: slash.args, in: thread) { return }
        }
        if trimmed.hasPrefix("/skill:") {
            let name = String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            if let prompt = SkillDiscovery.loadSkillPrompt(
                name: name, workspacePath: thread.workspacePath, extraRoots: agentSettings.skillExtraRoots
            ) {
                sendMessage("请按以下 Skill 执行：\n\n\(prompt)", in: thread)
                return
            }
        }
        if let detected = ScheduleDetector.detect(in: trimmed) {
            var task = ScheduledTask(name: detected.name, prompt: detected.prompt, recurrence: detected.recurrence,
                                     workspacePath: thread.workspacePath)
            task.reschedule()
            addScheduledTask(task)
            let note = ChatMessage(role: .assistant, content: "已创建自动化任务：\(task.name)（\(task.recurrence.label)）")
            thread.messages.append(note)
            thread.refreshTimeline()
            persist()
            return
        }

        if thread.isStreaming {
            messageQueue.enqueue(threadID: thread.id, text: trimmed, attachments: attachments)
            return
        }

        // Inline file references into the message; collect images for the API.
        var content = trimmed
        var images: [MessageImage] = []
        for attachment in attachments {
            switch attachment {
            case .file(let path):
                if let fileText = try? String(contentsOfFile: path, encoding: .utf8) {
                    let name = (path as NSString).lastPathComponent
                    content += "\n\n引用文件 `\(name)`：\n```\n\(fileText.prefix(8000))\n```"
                }
            case .image(_, let data, let name):
                let mime = name.lowercased().hasSuffix(".png") ? "image/png" : "image/jpeg"
                images.append(MessageImage(base64: data.base64EncodedString(), mime: mime, name: name))
            }
        }

        let userMsg = ChatMessage(role: .user, content: content, images: images)
        thread.messages.append(userMsg)
        thread.refreshTimeline()
        usageStore.incrementMessage()

        if thread.title == "新对话" || thread.title == "New Chat" || thread.messages.filter({ $0.role == .user }).count == 1 {
            let titleSource = trimmed.isEmpty ? (attachments.first?.displayName ?? "新对话") : trimmed
            let preview = titleSource.prefix(40)
            thread.title = preview.count < titleSource.count ? "\(preview)…" : String(preview)
        }

        revealPlanPanelForAgent(in: thread)

        thread.streamingTask = Task { [weak self, weak thread] in
            guard let self, let thread else { return }
            self.readTracker.reset()
            await self.runner.run(thread: thread, appState: self, toolHost: self.toolHost, readTracker: self.readTracker)
            self.finalizeTaskRunIfNeeded(thread)
            self.persist(debounced: false)
        }
    }

    // MARK: - WeChat IM replies

    func isWeixinThread(_ thread: ChatThread) -> Bool {
        weixinThreadIds.values.contains(thread.id)
    }

    func clearWeixinThread(for userId: String) {
        if let id = weixinThreadIds[userId], let thread = threads.first(where: { $0.id == id }) {
            thread.messages.removeAll()
            thread.events.removeAll()
            thread.turns.removeAll()
            thread.todos.removeAll()
            thread.compactionSummary = nil
            thread.compactedThroughIndex = 0
            persist()
        }
    }

    func replyToWeixinMessage(_ text: String, from userId: String) async -> String {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "请先在设置中配置 DeepSeek API Key，我才能回复你的消息。"
        }

        let thread = weixinThread(for: userId)
        if let channel = clawService.channel(for: .wechat) {
            if let ws = channel.workspacePath { thread.workspacePath = ws }
            if let modelRaw = channel.modelRaw, let m = DeepSeekModel(rawValue: modelRaw) {
                selectedModel = m
            }
        }
        while thread.isStreaming {
            try? await Task.sleep(for: .milliseconds(300))
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let userMsg = ChatMessage(role: .user, content: trimmed)
        thread.messages.append(userMsg)
        thread.refreshTimeline()

        if thread.title == "新对话" || thread.title == "New Chat" {
            let preview = trimmed.prefix(32)
            thread.title = "微信 \(userId.prefix(8)) · \(preview)"
        }

        readTracker.reset()
        await runner.run(thread: thread, appState: self, toolHost: toolHost, readTracker: readTracker)
        persist()

        let reply = thread.messages.reversed().first {
            $0.role == .assistant && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }?.content ?? ""
        return reply.isEmpty ? "处理完成，但没有文字回复。" : reply
    }

    private func weixinThread(for userId: String) -> ChatThread {
        if let id = weixinThreadIds[userId], let existing = threads.first(where: { $0.id == id }) {
            return existing
        }
        let thread = ChatThread(mode: .code)
        thread.title = "微信 \(userId.prefix(8))"
        threads.insert(thread, at: 0)
        weixinThreadIds[userId] = thread.id
        persistWeixinThreadIds()
        persist()
        return thread
    }

    private static func loadWeixinThreadIds() -> [String: UUID] {
        guard let data = UserDefaults.standard.data(forKey: "ds_weixinThreadIds"),
              let raw = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return raw.compactMapValues { UUID(uuidString: $0) }
    }

    private func persistWeixinThreadIds() {
        let raw = weixinThreadIds.mapValues(\.uuidString)
        if let data = try? JSONEncoder().encode(raw) {
            UserDefaults.standard.set(data, forKey: "ds_weixinThreadIds")
        }
    }

    func cancelStreaming(in thread: ChatThread) {
        // Resolve any outstanding approvals as denial so the loop can unwind.
        for (_, cont) in pendingApprovals { cont.resume(returning: false) }
        pendingApprovals.removeAll()
        thread.cancelStreaming()
    }

    func sessionAutoApproves(_ kind: ToolKind?) -> Bool {
        guard let kind else { return false }
        return sessionAutoApprove.contains(kind)
    }

    /// Tools the user chose to "always allow" for this session (for ToolHost policy).
    func sessionAutoApprovedKinds() -> Set<ToolKind> {
        sessionAutoApprove
    }

    func currentTurnID(for thread: ChatThread) -> UUID {
        thread.latestTurnID() ?? UUID()
    }

    func interruptThread(_ thread: ChatThread) {
        thread.interruptTurn()
        cancelStreaming(in: thread)
        persist()
    }

    func forkThread(_ thread: ChatThread) -> ChatThread {
        let fork = ChatThread(title: "\(thread.title) (fork)", mode: thread.mode, workspacePath: thread.workspacePath)
        fork.forkParentId = thread.id
        fork.messages = thread.messages
        fork.events = thread.events
        fork.turns = thread.turns
        fork.todos = thread.todos
        threads.insert(fork, at: 0)
        selectedThreadId = fork.id
        persist()
        return fork
    }

    func archiveThread(_ thread: ChatThread) {
        thread.interruptTurn()
        thread.cancelStreaming()
        thread.isArchived = true
        threads.removeAll { $0.id == thread.id }
        archivedThreads.insert(thread, at: 0)
        if selectedThreadId == thread.id {
            selectedThreadId = threads.first?.id
        }
        persist()
    }

    func restoreThread(_ thread: ChatThread) {
        thread.isArchived = false
        archivedThreads.removeAll { $0.id == thread.id }
        threads.insert(thread, at: 0)
        selectedThreadId = thread.id
        persist()
    }

    func steerThread(_ thread: ChatThread, instruction: String) {
        thread.steerInstruction = instruction
    }

    func flushQueuedMessages(for thread: ChatThread) {
        let queued = messageQueue.dequeueAll(for: thread.id)
        guard !queued.isEmpty else { return }
        for item in queued {
            sendMessage(item.text, in: thread)
        }
    }

    @discardableResult
    func handleSlashCommand(_ command: SlashCommand, args: String, in thread: ChatThread) -> Bool {
        switch command {
        case .plan:
            thread.mode = .plan
            revealPlanPanel()
            if !args.isEmpty { sendMessage(args, in: thread); return true }
            return true
        case .goal:
            let trimmed = args.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased() == "clear" { thread.goal = nil }
            else if !trimmed.isEmpty { thread.goal = trimmed }
            persist()
            return true
        case .review:
            runCodeReview(scope: args.isEmpty ? "uncommitted" : args, in: thread)
            return true
        case .compact:
            thread.isCompactionDue = true
            Task { await runner.runCompactionOnly(thread: thread, appState: self) }
            return true
        case .fork:
            _ = forkThread(thread)
            return true
        case .archive:
            archiveThread(thread)
            return true
        case .restore:
            if let id = UUID(uuidString: args),
               let archived = archivedThreads.first(where: { $0.id == id }) {
                restoreThread(archived)
            } else if let archived = archivedThreads.first {
                restoreThread(archived)
            }
            return true
        case .interrupt:
            interruptThread(thread)
            return true
        case .btw:
            openSideConversation(from: thread, initialMessage: args)
            return true
        }
    }

    func openSideConversation(from parent: ChatThread, initialMessage: String = "") {
        let child = ChatThread(title: "\(parent.title) (btw)", mode: parent.mode, workspacePath: parent.workspacePath)
        child.sideConversationParentId = parent.id
        child.messages = parent.messages
        child.compactionSummary = parent.compactionSummary
        child.compactedThroughIndex = parent.compactedThroughIndex
        child.goal = parent.goal
        threads.insert(child, at: 0)
        activeSideThreadId = child.id
        selectedThreadId = child.id
        persist()
        if !initialMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sendMessage(initialMessage, in: child)
        }
    }

    func runCodeReview(scope: String, in thread: ChatThread) {
        thread.reviewFindings = []
        var prompt = """
        请对以下范围做代码审查。以 JSON 数组返回 findings，每项含 severity(critical|major|minor|suggestion)、title、detail、file、line。
        也在正文中简要总结。

        """
        if scope.lowercased().contains("uncommitted") || scope.isEmpty,
           let ws = thread.workspacePath,
           let diff = GitService.diffUncommitted(workspace: ws) {
            prompt += "\n```diff\n\(diff)\n```"
        } else {
            prompt += scope
        }
        showReviewPanel = true
        showRightToolRail = true
        showChangesPanel = false
        showPlanPanel = false
        sendMessage(prompt, in: thread)
    }

    // MARK: - API message assembly

    func buildAPIMessages(for thread: ChatThread) -> [APIMessage] {
        var result: [APIMessage] = []

        // ── Cached prefix ───────────────────────────────────────────────────────────
        // System prompt + static execution rules. Byte-stable across every turn AND every
        // conversation, so DeepSeek's prefix cache reuses it. No per-turn facts here.
        result.append(APIMessage(role: "system", content: thread.mode.systemPrompt))
        result.append(APIMessage(role: "system", content: Self.executionRules))
        // Frozen compaction summary: replaces the folded earlier history. Stable until the next
        // compaction, so it joins the cached prefix while the verbatim tail grows append-only.
        if let summary = thread.compactionSummary, !summary.isEmpty {
            result.append(APIMessage(
                role: "system",
                content: "Summary of earlier conversation (compacted to save context):\n\n\(summary)"))
        }

        // ── Append-only conversation body ───────────────────────────────────────────
        // Every retained message is emitted verbatim, in order, with byte-stable content. Nothing
        // is rewritten between turns, so each new turn's request shares the ENTIRE prior history as
        // a cache prefix and only the freshly appended tail is a cache miss. (Previously the runtime
        // facts were prepended to the latest user message; because "latest" moves forward each turn,
        // that mutated an early-prefix message every turn and reduced the cross-turn cache hit to
        // just the system prompt. Facts now ride the trailing suffix below instead.)
        let tailStart = min(max(thread.compactedThroughIndex, 0), thread.messages.count)
        for message in thread.messages[tailStart...] {
            switch message.role {
            case .system:
                continue
            case .user:
                let urls = message.images.isEmpty ? nil : message.images.map { $0.dataURL }
                result.append(APIMessage(role: "user", content: message.content, imageURLs: urls))
            case .assistant:
                if message.content.isEmpty && message.toolCalls.isEmpty { continue }
                let apiCalls = message.toolCalls.map {
                    APIToolCall(id: $0.id, name: $0.name, arguments: $0.arguments)
                }
                result.append(APIMessage(
                    role: "assistant",
                    content: message.content.isEmpty ? nil : message.content,
                    toolCalls: apiCalls.isEmpty ? nil : apiCalls))
            case .tool:
                result.append(APIMessage(
                    role: "tool",
                    content: message.content.isEmpty ? "(no output)" : message.content,
                    toolCallId: message.toolCallId))
            }
        }

        // ── Skill injection (variable suffix) ─────────────────────────────────────
        if agentSettings.skillsEnabled {
            let lastUser = thread.messages.last(where: { $0.role == .user })?.content ?? ""
            let roots = SkillDiscovery.configuredRoots(
                workspacePath: thread.workspacePath,
                extraRoots: agentSettings.skillExtraRoots
            )
            SkillRuntime.shared.refresh(roots: roots)
            let resolution = SkillRuntime.shared.resolveTurn(
                prompt: lastUser,
                workspace: thread.workspacePath,
                enabled: agentSettings.skillsEnabled
            )
            if !resolution.instructions.isEmpty {
                let skillBlock = resolution.instructions.joined(separator: "\n\n---\n\n")
                result.append(APIMessage(role: "system", content: "Active skills for this turn:\n\n\(skillBlock)"))
            }
            if let allowed = resolution.allowedToolNames, !allowed.isEmpty {
                result.append(APIMessage(
                    role: "system",
                    content: "Skill tool whitelist (prefer these when skill is active): \(allowed.joined(separator: ", "))"
                ))
            }
        }

        // ── Variable suffix ─────────────────────────────────────────────────────────
        // Per-turn runtime facts (workspace, mode, permissions) ride as a single trailing system
        // message — the only part recomputed each turn. Because it sits AFTER the whole body,
        // changing any setting mid-conversation costs ~one block of miss tokens and never
        // invalidates the cached prefix or the append-only body.
        result.append(APIMessage(role: "system", content: runtimeFacts(for: thread)))
        return result
    }

    /// Static execution guidance. Byte-stable across every request AND every conversation, so it
    /// stays in DeepSeek's cached prefix (system prompt + these rules). Contains no per-turn facts —
    /// those live in `runtimeFacts`, appended as a trailing system message (the variable suffix).
    static let executionRules = """
    Execution rules:
    - Treat the user request, workspace state, and tool results as mutable runtime facts. The current turn's runtime context (mode, workspace root, permission mode, approval policy, reasoning effort) is provided in the latest user message; do not assume it stays constant across turns.
    - Inspect the repository with read_file, list_dir, and grep before editing when the change depends on current code. Do not assume files, symbols, or UI state exist unless verified through tools or already shown in the conversation.
    - Keep changes local and coherent unless the user explicitly asks for a broader refactor. Preserve unrelated user work and edit the smallest set of files that correctly implements the request.
    - If you change a contract shared by the models and the SwiftUI views or mappers, update both sides and the affected tests together.
    - If you change agent runtime behavior, check the agent loop, tool handling, event mapping, usage telemetry, and persistence impact where relevant.
    - If you cannot run a build or tests in this environment, say so and state the exact verification gap.

    Output expectations:
    - Implementation: summarize changed files, behavior changed, verification performed, and remaining risk.
    - Debugging: identify the likely cause, the evidence, the fix, and the verification path.
    - Planning: provide concrete steps mapped to files, modules, and tests.
    - Writing: produce directly usable text in the requested language and style.
    """

    /// Minimal per-turn facts that genuinely vary (workspace, mode, permissions). Appended as a
    /// single trailing system message — the variable suffix — so changing any of them never
    /// invalidates the cached prefix (system prompt + static rules + summary + the append-only body).
    /// The tool list is intentionally omitted: tools are already advertised via the API `tools`
    /// field and named in the system prompt.
    func runtimeFacts(for thread: ChatThread) -> String {
        let workspaceLine: String
        if let ws = thread.workspacePath, !ws.isEmpty {
            workspaceLine = "- Workspace root: \(ws)"
        } else {
            workspaceLine = "- Workspace root: none. No folder is set yet. If the user asks for file operations, tell them to pick a workspace folder first."
        }

        var lines = """
        [Runtime context for this turn — mutable; do not assume it stays constant across turns]
        - Mode: \(thread.mode.rawValue)
        - Host platform: macOS (native SwiftUI app)
        \(workspaceLine)
        - Permission mode: \(agentSettings.permissionMode.rawValue)
        - Approval policy: \(agentSettings.approvalPolicy.rawValue)
        - Reasoning effort: \(agentSettings.reasoningEffort.rawValue)
        """
        if thread.mode == .plan {
            let todoCount = thread.todos.count
            if todoCount == 0 {
                lines += "\n- Plan panel: empty (0 todos). You MUST call update_plan with the full ordered list before finishing when presenting any multi-step plan or roadmap."
            } else {
                let done = thread.todos.filter { $0.status == .completed }.count
                lines += "\n- Plan panel: \(done)/\(todoCount) todos done. Keep update_plan in sync as work proceeds."
            }
        }
        if let goal = thread.goal, !goal.isEmpty {
            lines += "\n- Thread goal: \(goal)\(thread.goalPaused ? " (paused)" : "")"
        }
        if let branch = GitService.currentBranch(workspace: thread.workspacePath) {
            lines += "\n- Git branch: \(branch)"
        }
        if let channel = clawService.channel(for: .wechat) {
            lines += "\n" + channel.systemPersona
        }
        return lines
    }

    // MARK: - Compaction

    /// Summarizer instruction used to compact a long conversation so the task can continue
    /// with less context. Kept stable so a compaction request can reuse the agent's cached prefix.
    static let compactionInstruction = """
    You are compacting a DeepSeek Code conversation so the task can continue with less context. The stable system prompt above is unchanged; do not rewrite, reorder, or duplicate it. Produce only the summary described below.

    Write a compact but operational summary so the next turn can continue without losing important state.

    The summary must include:
    - User objective: the concrete goal the user is trying to achieve.
    - Hard constraints: especially negative constraints such as do not, never, avoid, keep, preserve, remove, only, must, or no.
    - Decisions already made: architecture, SwiftUI and UI, runtime, provider, cache, or persistence decisions.
    - Current repository facts: files inspected, symbols found, event names, item kinds, tests, commands, and relevant code behavior.
    - Changes already made: exact files changed and what changed in each.
    - Verification status: builds, tests, commands, manual checks, runtime checks, and their results.
    - Failures or blockers: failing tests, errors, missing tools, ambiguous requirements, unavailable files, or unverified assumptions.
    - Remaining tasks: the next concrete steps, ordered.
    - User preferences: language, tone, UI style, naming, and formatting preferences relevant to this task.
    - Tool evidence: important tool results that must stay available after compaction.

    Do not include:
    - Large code blocks unless the exact code is necessary to continue.
    - Unstable timestamps unless they are required for the task.
    - Redundant chat filler or speculation presented as fact.
    - Secret values, API keys, tokens, credentials, or private environment data.

    When uncertain, say what is uncertain and why. When a claim depends on a tool result, name the file, command, or result that supports it. Keep the output concise, factual, and directly useful for resuming the task.
    """

    /// Q1 trigger: true when the most recent request's context size crosses the configured
    /// fraction of the model window. Token-based (not message-count) and evaluated only between
    /// turns, so compaction runs as rarely and as late as possible to preserve the cache prefix.
    func shouldCompact(_ thread: ChatThread) -> Bool {
        guard agentSettings.compactionEnabled else { return false }
        let window = agentSettings.compactionContextTokens
        guard window > 0, thread.lastPromptTokens > 0 else { return false }
        let threshold = Double(window) * agentSettings.compactionThresholdRatio
        return Double(thread.lastPromptTokens) >= threshold
    }

    /// Evaluated at the end of a turn. Flags the thread when compaction is due; the apply step
    /// (`AgentRunner.performCompaction`) consumes `isCompactionDue` and runs automatically.
    func compactIfNeeded(_ thread: ChatThread) {
        guard shouldCompact(thread) else { return }
        thread.isCompactionDue = true
    }

    /// The index in `thread.messages` where the verbatim recent tail should begin. Keeps whole
    /// turns intact (the boundary lands on a user message) so a tool result is never orphaned
    /// from its preceding tool call. Returns nil when there is not enough new history to fold.
    func compactionBoundary(for thread: ChatThread) -> Int? {
        let keep = max(2, agentSettings.compactionKeepRecentMessages)
        let start = max(thread.compactedThroughIndex, 0)
        let count = thread.messages.count
        guard count - start > keep else { return nil }
        var boundary = count - keep
        while boundary > start, thread.messages[boundary].role != .user {
            boundary -= 1
        }
        return boundary > start ? boundary : nil
    }

    /// Builds the request that folds `messages` (and any `priorSummary`) into a fresh summary.
    /// Pure and side-effect free. Reuses the stable system prompt as the first message so the
    /// compaction request shares cached bytes with the main agent.
    func buildCompactionMessages(folding messages: ArraySlice<ChatMessage>,
                                 priorSummary: String?,
                                 mode: ThreadMode) -> [APIMessage] {
        var result: [APIMessage] = []
        result.append(APIMessage(role: "system", content: mode.systemPrompt))
        result.append(APIMessage(role: "system", content: Self.compactionInstruction))

        var transcript = ""
        if let priorSummary, !priorSummary.isEmpty {
            transcript += "Previous summary of earlier conversation:\n\(priorSummary)\n\n---\n\n"
        }
        transcript += messages.compactMap { message -> String? in
            switch message.role {
            case .system:
                return nil
            case .user:
                return message.content.isEmpty ? nil : "User: \(message.content)"
            case .assistant:
                var parts: [String] = []
                if !message.content.isEmpty { parts.append("Assistant: \(message.content)") }
                for call in message.toolCalls {
                    parts.append("Assistant tool call: \(call.name) \(call.arguments)")
                }
                return parts.isEmpty ? nil : parts.joined(separator: "\n")
            case .tool:
                let out = message.content.isEmpty ? "(no output)" : message.content
                return "Tool result: \(out)"
            }
        }.joined(separator: "\n\n")

        result.append(APIMessage(role: "user", content: "Conversation to compact:\n\n\(transcript)"))
        return result
    }

    // MARK: - Approvals

    func requiresApproval(for call: ToolCall) -> Bool {
        guard let kind = call.kind else { return true }

        if kind == .computerUse { return true }

        // run_command is gated by command *risk*, not the blanket "is mutating" rule.
        if kind == .runCommand {
            let risk = CommandSafety.classify(call.string("command"))
            // Destructive commands always pause for approval — they intentionally
            // ignore both auto-approve and any session "always allow".
            if risk == .dangerous { return true }
            if sessionAutoApprove.contains(kind) { return false }
            switch agentSettings.approvalPolicy {
            case .autoApprove:  return false            // safe + unknown auto-run
            case .approveEdits: return risk != .safe    // only recognised-safe auto-runs
            case .approveAll:   return true
            }
        }

        if sessionAutoApprove.contains(kind) { return false }
        switch agentSettings.approvalPolicy {
        case .autoApprove:  return false
        case .approveEdits: return kind.isMutating
        case .approveAll:   return true
        }
    }

    func requestApproval(_ invocation: ToolInvocation) async -> Bool {
        await withCheckedContinuation { continuation in
            pendingApprovals[invocation.id] = continuation
        }
    }

    func respond(to invocation: ToolInvocation, decision: ApprovalDecision) {
        guard let continuation = pendingApprovals.removeValue(forKey: invocation.id) else { return }
        if decision == .approveAlways, let kind = invocation.kind {
            sessionAutoApprove.insert(kind)
        }
        continuation.resume(returning: decision != .deny)
    }

    // MARK: - update_plan tool

    func applyUpdatePlan(_ call: ToolCall, thread: ChatThread) -> ToolResult {
        guard let todos = call.argumentDict["todos"] as? [[String: Any]] else {
            return ToolResult(success: false, llmText: "update_plan: missing todos array.",
                              summary: "Invalid plan", detail: nil, diffText: nil)
        }
        var rebuilt: [TodoItem] = []
        for entry in todos {
            let title = (entry["title"] as? String) ?? ""
            guard !title.isEmpty else { continue }
            let status = TodoStatus(rawValue: (entry["status"] as? String) ?? "pending") ?? .pending
            rebuilt.append(TodoItem(title: title, status: status, threadId: thread.id))
        }
        thread.todos = rebuilt
        thread.refreshTimeline()
        PlanFileService.syncFromTodos(rebuilt, workspace: thread.workspacePath, threadId: thread.id)
        if !rebuilt.isEmpty {
            revealPlanPanel()
        }
        persist()
        let done = rebuilt.filter { $0.status == .completed }.count
        let lines = rebuilt.map { "- [\($0.status == .completed ? "x" : " ")] \($0.title)" }.joined(separator: "\n")
        return ToolResult(success: true,
                          llmText: "Plan updated (\(done)/\(rebuilt.count) done):\n\(lines)",
                          summary: "\(done)/\(rebuilt.count) done",
                          detail: lines, diffText: nil)
    }

    // MARK: - Manual todo editing

    func addTodo(_ title: String, to thread: ChatThread) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        thread.todos.append(TodoItem(title: t, threadId: thread.id))
        persist()
    }

    func deleteTodo(_ item: TodoItem, from thread: ChatThread) {
        thread.todos.removeAll { $0.id == item.id }
        persist()
    }

    // MARK: - Schedule

    func addScheduledTask(_ task: ScheduledTask) {
        var t = task
        t.reschedule()
        scheduledTasks.append(t)
        Persistence.saveTasks(scheduledTasks)
        if t.enabled { PowerSaveBlocker.acquire() }
    }

    func updateScheduledTask(_ task: ScheduledTask) {
        guard let idx = scheduledTasks.firstIndex(where: { $0.id == task.id }) else { return }
        var t = task
        t.reschedule()
        scheduledTasks[idx] = t
        Persistence.saveTasks(scheduledTasks)
    }

    func deleteScheduledTask(_ task: ScheduledTask) {
        scheduledTasks.removeAll { $0.id == task.id }
        Persistence.saveTasks(scheduledTasks)
    }

    func runScheduledTask(_ task: ScheduledTask, trigger: TaskRunTrigger = .schedule, attempt: Int = 1) {
        if trigger == .schedule, let idx = scheduledTasks.firstIndex(where: { $0.id == task.id }) {
            scheduledTasks[idx].lastRun = Date()
            if scheduledTasks[idx].recurrence.isOneShot {
                scheduledTasks[idx].enabled = false
                scheduledTasks[idx].nextRun = nil
            } else {
                scheduledTasks[idx].reschedule(from: Date())
            }
            Persistence.saveTasks(scheduledTasks)
        }
        let thread = ChatThread(title: "⏱ \(task.name)", mode: .code, workspacePath: task.workspacePath)
        threads.insert(thread, at: 0)
        selectedThreadId = thread.id

        // Open a run-log entry and remember the usage baseline so the run reports its own delta.
        let run = TaskRun(taskID: task.id, taskName: task.name, threadID: thread.id,
                          trigger: trigger, attempt: attempt)
        thread.activeTaskRunID = run.id
        taskRunBaselines[run.id] = TaskRunBaseline(
            prompt: thread.usagePromptTokens, completion: thread.usageCompletionTokens,
            cacheHit: thread.usageCacheHitTokens, cacheMiss: thread.usageCacheMissTokens,
            startedAt: run.startedAt)
        taskRuns.append(run)
        Persistence.saveTaskRuns(taskRuns)

        sendMessage(task.prompt, in: thread)
    }

    /// Manually re-run a task now (button in the run-history UI).
    func rerunTask(_ task: ScheduledTask) {
        runScheduledTask(task, trigger: .manual)
    }

    /// Close out the in-flight TaskRun for a thread once its agent loop finishes:
    /// record status, error, token/cost delta, and which files changed. Retries on failure.
    func finalizeTaskRunIfNeeded(_ thread: ChatThread) {
        guard let runID = thread.activeTaskRunID,
              let idx = taskRuns.firstIndex(where: { $0.id == runID }) else { return }
        thread.activeTaskRunID = nil

        let baseline = taskRunBaselines.removeValue(forKey: runID)
        let since = baseline?.startedAt ?? taskRuns[idx].startedAt

        // Did the run fail? A turn that errored or was interrupted marks the run failed.
        let failedEvent = thread.events.last { $0.kind == .turnCompleted && $0.success == false }
        let interrupted = thread.events.contains { $0.kind == .turnInterrupted }
        let failed = interrupted || failedEvent != nil

        var run = taskRuns[idx]
        run.endedAt = Date()
        run.status = failed ? .failed : .success
        run.error = interrupted ? "运行被中断" : failedEvent?.summary
        run.promptTokens = thread.usagePromptTokens - (baseline?.prompt ?? 0)
        run.completionTokens = thread.usageCompletionTokens - (baseline?.completion ?? 0)
        let dHit = thread.usageCacheHitTokens - (baseline?.cacheHit ?? 0)
        let dMiss = thread.usageCacheMissTokens - (baseline?.cacheMiss ?? 0)
        run.cost = ModelPricing.forModel(selectedModel)
            .cost(cacheHit: dHit, cacheMiss: dMiss, output: run.completionTokens)
        run.changedFiles = thread.changedFilePaths(since: since)
        taskRuns[idx] = run
        Persistence.saveTaskRuns(taskRuns)

        // Failure-retry policy.
        if failed, let task = scheduledTasks.first(where: { $0.id == run.taskID }),
           task.maxRetries > 0, run.attempt <= task.maxRetries {
            let delay = Double(max(1, task.retryDelayMinutes)) * 60
            let nextAttempt = run.attempt + 1
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard let self else { return }
                if let fresh = self.scheduledTasks.first(where: { $0.id == task.id }) {
                    self.runScheduledTask(fresh, trigger: .retry, attempt: nextAttempt)
                }
            }
        }
    }

    func deleteTaskRuns(for taskID: UUID) {
        taskRuns.removeAll { $0.taskID == taskID }
        Persistence.saveTaskRuns(taskRuns)
    }

    func runs(for taskID: UUID) -> [TaskRun] {
        taskRuns.filter { $0.taskID == taskID }.sorted { $0.startedAt > $1.startedAt }
    }

    // MARK: - Plugin integration

    /// The plugin layer's gate for a tool (disabled plugin / per-tool permission level).
    func pluginGate(for kind: ToolKind) -> PluginGate {
        pluginManager.gate(for: kind)
    }

    func recordPluginRun(kind: ToolKind, success: Bool, summary: String, durationMs: Int?, threadID: UUID?) {
        pluginManager.record(kind: kind, success: success, summary: summary,
                             durationMs: durationMs, threadID: threadID)
    }

    /// Record the outcome of a finished tool call: a change-review entry for write/edit,
    /// and a plugin run-log entry for every tool.
    func recordToolOutcome(call: ToolCall, result: ToolResult, thread: ChatThread, turnID: UUID) {
        if let kind = call.kind {
            recordPluginRun(kind: kind, success: result.success, summary: result.summary,
                            durationMs: result.durationMs, threadID: thread.id)
        }
        guard result.success, let kind = call.kind, kind == .writeFile || kind == .editFile,
              let abs = result.resolvedPath, let changeKind = result.changeKind else { return }
        let rel = Self.relativePath(abs, workspace: thread.workspacePath)
        let turnIndex = thread.turns.first(where: { $0.id == turnID })?.index ?? thread.turns.count
        let change = FileChange(
            path: rel, absolutePath: abs, turnID: turnID, turnIndex: turnIndex,
            kind: changeKind, oldContent: result.oldContent, newContent: result.newContent,
            diffText: result.diffText ?? "", additions: result.additions ?? 0,
            deletions: result.deletions ?? 0)
        thread.recordFileChange(change)
    }

    // MARK: - Change review

    /// Revert a single recorded change: restore the prior content, or delete a file the
    /// agent created. Marks the change reverted so the panel reflects it.
    func revertFileChange(_ change: FileChange, in thread: ChatThread) {
        guard let idx = thread.fileChanges.firstIndex(where: { $0.id == change.id }) else { return }
        do {
            if change.kind == .created, change.oldContent == nil {
                if FileManager.default.fileExists(atPath: change.absolutePath) {
                    try FileManager.default.removeItem(atPath: change.absolutePath)
                }
            } else {
                try (change.oldContent ?? "").write(toFile: change.absolutePath, atomically: true, encoding: .utf8)
            }
            thread.fileChanges[idx].status = .reverted
            persist()
        } catch {
            NSSound.beep()
        }
    }

    func acceptFileChange(_ change: FileChange, in thread: ChatThread) {
        guard let idx = thread.fileChanges.firstIndex(where: { $0.id == change.id }) else { return }
        thread.fileChanges[idx].status = .accepted
        persist()
    }

    /// Revert every non-reverted change to a file back to the content before the agent
    /// first touched it (or delete a file the agent created).
    func revertFile(absolutePath: String, in thread: ChatThread) {
        let group = thread.fileChanges.filter { $0.absolutePath == absolutePath && $0.status != .reverted }
        guard let earliest = group.min(by: { $0.timestamp < $1.timestamp }) else { return }
        do {
            if earliest.kind == .created, earliest.oldContent == nil {
                if FileManager.default.fileExists(atPath: absolutePath) {
                    try FileManager.default.removeItem(atPath: absolutePath)
                }
            } else {
                try (earliest.oldContent ?? "").write(toFile: absolutePath, atomically: true, encoding: .utf8)
            }
            for i in thread.fileChanges.indices
            where thread.fileChanges[i].absolutePath == absolutePath && thread.fileChanges[i].status != .reverted {
                thread.fileChanges[i].status = .reverted
            }
            persist()
        } catch {
            NSSound.beep()
        }
    }

    func acceptFile(absolutePath: String, in thread: ChatThread) {
        for i in thread.fileChanges.indices
        where thread.fileChanges[i].absolutePath == absolutePath && thread.fileChanges[i].status == .pending {
            thread.fileChanges[i].status = .accepted
        }
        persist()
    }

    func acceptAllChanges(in thread: ChatThread, turnID: UUID? = nil) {
        for i in thread.fileChanges.indices where thread.fileChanges[i].status == .pending {
            if turnID == nil || thread.fileChanges[i].turnID == turnID {
                thread.fileChanges[i].status = .accepted
            }
        }
        persist()
    }

    func revealInFinder(_ absolutePath: String) {
        let url = URL(fileURLWithPath: absolutePath)
        if FileManager.default.fileExists(atPath: absolutePath) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url.deletingLastPathComponent()])
        }
    }

    func openFile(_ absolutePath: String) {
        guard FileManager.default.fileExists(atPath: absolutePath) else {
            revealInFinder(absolutePath); return
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: absolutePath))
    }

    /// Open a workspace-relative (or absolute) path produced by a tool result.
    func openWorkspaceRelative(_ path: String, workspace: String?) {
        let abs: String
        if path.hasPrefix("/") {
            abs = path
        } else if let workspace, !workspace.isEmpty {
            abs = (workspace as NSString).appendingPathComponent(path)
        } else {
            abs = path
        }
        openFile(abs)
    }

    /// Select a workspace-relative file and open the in-app preview panel.
    func previewWorkspaceFile(_ path: String, workspace: String?, revealFileTree: Bool = true) {
        let relative = path.hasPrefix("/") ? Self.relativePath(path, workspace: workspace) : path
        selectedPreviewPath = relative
        showFilePreviewPanel = true
        if revealFileTree {
            showRightToolRail = true
            showFileTreePanel = true
        }
    }

    static func relativePath(_ absolute: String, workspace: String?) -> String {
        guard let workspace, !workspace.isEmpty else { return (absolute as NSString).lastPathComponent }
        let base = workspace.hasSuffix("/") ? workspace : workspace + "/"
        if absolute.hasPrefix(base) { return String(absolute.dropFirst(base.count)) }
        return (absolute as NSString).lastPathComponent
    }

    // MARK: - Phone connection

    func checkPhoneConnection() {
        guard !isCheckingPhoneConnection else { return }
        isCheckingPhoneConnection = true
        phoneConnectionStatus = .checking
        Task {
            let status = await PhoneConnectionService.check()
            await MainActor.run {
                phoneConnectionStatus = status
                isCheckingPhoneConnection = false
            }
        }
    }

    func startPhoneInstallQR(target: PhoneInstallTarget) {
        cancelPhoneInstallPolling()
        phoneInstallQR = PhoneInstallQRSession(phase: .loading, target: target)
        Task {
            let result = await PhoneInstallService.start(target: target)
            await MainActor.run {
                switch result {
                case .success(let session):
                    phoneInstallSession = session
                    phoneInstallQR = PhoneInstallQRSession(
                        phase: .showing,
                        target: target,
                        url: session.url,
                        deviceCode: session.deviceCode,
                        userCode: session.userCode,
                        sessionKey: session.sessionKey,
                        timeLeft: Int(session.expireIn)
                    )
                    beginPhoneInstallPolling(target: target, session: session)
                case .failure(let error):
                    phoneInstallQR = PhoneInstallQRSession(
                        phase: .error,
                        target: target,
                        error: error.localizedDescription
                    )
                }
            }
        }
    }

    func cancelPhoneInstallPolling() {
        phoneInstallPollTask?.cancel()
        phoneInstallPollTask = nil
        phoneInstallSession = nil
    }

    private func beginPhoneInstallPolling(target: PhoneInstallTarget, session: PhoneInstallStart) {
        phoneInstallPollTask = Task {
            var interval = session.pollInterval
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled else { return }

                let poll = await PhoneInstallService.poll(target: target, session: session)
                await MainActor.run {
                    switch poll {
                    case .pending:
                        if phoneInstallQR.timeLeft > 0 {
                            phoneInstallQR.timeLeft -= Int(interval)
                        }
                        if phoneInstallQR.timeLeft <= 0 {
                            phoneInstallQR.phase = .error
                            phoneInstallQR.error = "二维码已过期，请重新生成。"
                            cancelPhoneInstallPolling()
                        }
                    case .slowDown:
                        interval = min(interval + 2, 15)
                    case .completed(_, let label):
                        phoneImBindingLabel = label
                        phoneInstallQR.phase = .success
                        phoneInstallQR.error = ""
                        cancelPhoneInstallPolling()
                        checkPhoneConnection()
                        if label.hasPrefix("微信") {
                            WeixinMessageService.shared.startIfNeeded()
                        }
                    case .failed(let message):
                        phoneInstallQR.phase = .error
                        phoneInstallQR.error = message
                        cancelPhoneInstallPolling()
                    }
                }
            }
        }
    }

    // MARK: - Persistence

    /// Saves all threads. Debounced by default so streaming/tool loops don't block the UI.
    func persist(debounced: Bool = true) {
        persistTask?.cancel()
        if debounced {
            persistTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled else { return }
                Persistence.saveThreads(self.threads + self.archivedThreads)
            }
        } else {
            Persistence.saveThreads(threads + archivedThreads, synchronous: true)
        }
    }
}
