import SwiftUI
import AppKit
import WebKit

// MARK: - In-app browser panel

private struct BrowserTab: Identifiable {
    let id = UUID()
    var title: String
    var urlText: String
    var loadedURL: URL?
    var showingNewTabPage: Bool

    static func newTab() -> BrowserTab {
        BrowserTab(title: "新选项卡", urlText: "", loadedURL: nil, showingNewTabPage: true)
    }
}

private struct LocalServerEntry: Identifiable {
    let port: Int
    var id: Int { port }
    var url: URL { URL(string: "http://localhost:\(port)")! }
    var isAlive: Bool = false
}

struct BrowserPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    var embeddedInRail: Bool = false

    @State private var tabs: [BrowserTab] = [BrowserTab.newTab()]
    @State private var selectedTabID: UUID?
    @State private var canGoBack = false
    @State private var canGoForward = false
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var localServers: [LocalServerEntry] = []
    @FocusState private var urlFocused: Bool

    private let scanPorts = [5000, 3000, 5173, 8080, 8000, 4200, 4000, 8888]

    private var selectedTabIndex: Int {
        guard let id = selectedTabID ?? tabs.first?.id,
              let idx = tabs.firstIndex(where: { $0.id == id }) else { return 0 }
        return idx
    }

    private var selectedTab: BrowserTab {
        tabs[selectedTabIndex]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if embeddedInRail {
                embeddedChrome
            } else {
                standaloneHeader
                standaloneToolbar
            }

            if let loadError {
                Text(loadError)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }

            if embeddedInRail && selectedTab.showingNewTabPage && selectedTab.loadedURL == nil {
                newTabPage
            } else {
                BrowserWebView(
                    url: binding(\.loadedURL),
                    canGoBack: $canGoBack,
                    canGoForward: $canGoForward,
                    isLoading: $isLoading,
                    loadError: $loadError,
                    onURLChange: { url in
                        updateSelectedTab { tab in
                            if let url {
                                tab.loadedURL = url
                                tab.showingNewTabPage = false
                                tab.urlText = url.isFileURL ? url.path : url.absoluteString
                                tab.title = url.host ?? (url.lastPathComponent.isEmpty ? "新选项卡" : url.lastPathComponent)
                            }
                        }
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .modifier(RailPanelFrame(embeddedInRail: embeddedInRail, minWidth: 380, idealWidth: 480, maxWidth: 560))
        .background(embeddedInRail ? Theme.panelBackground : Theme.sheetBackground)
        .onAppear {
            if selectedTabID == nil { selectedTabID = tabs.first?.id }
            if embeddedInRail {
                scanLocalServers()
            } else {
                bootstrapStandaloneURL()
            }
        }
        .onChange(of: thread.workspacePath) {
            if !embeddedInRail { bootstrapStandaloneURL() }
            scanLocalServers()
        }
        .onChange(of: appState.pendingBrowserURL) { _, url in
            guard let url, !url.isEmpty else { return }
            loadURL(url)
            appState.pendingBrowserURL = nil
        }
    }

    // MARK: - Embedded rail chrome (Codex-style)

    private var embeddedChrome: some View {
        VStack(spacing: 0) {
            tabStrip
            Divider().opacity(0.5)
            navBar
        }
        .background(Theme.panelBackground)
    }

    private var tabStrip: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(tabs) { tab in
                        BrowserTabPill(
                            title: tab.title,
                            isSelected: tab.id == (selectedTabID ?? tabs.first?.id)
                        ) {
                            selectedTabID = tab.id
                        } onClose: {
                            closeTab(tab.id)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Button {
                tabs.append(BrowserTab.newTab())
                selectedTabID = tabs.last?.id
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("新选项卡")

            Spacer(minLength: 0)

            if isLoading {
                ProgressView().controlSize(.small)
            }

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    appState.closeActiveRightTool()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("关闭浏览器")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var navBar: some View {
        HStack(spacing: 4) {
            BrowserChromeButton(systemImage: "chevron.left", help: "后退", disabled: !canGoBack) {
                NotificationCenter.default.post(name: .browserGoBack, object: nil)
            }
            BrowserChromeButton(systemImage: "chevron.right", help: "前进", disabled: !canGoForward) {
                NotificationCenter.default.post(name: .browserGoForward, object: nil)
            }
            BrowserChromeButton(systemImage: "arrow.clockwise", help: "刷新") {
                if selectedTab.showingNewTabPage && selectedTab.loadedURL == nil {
                    scanLocalServers()
                } else {
                    NotificationCenter.default.post(name: .browserReload, object: nil)
                }
            }

            HStack(spacing: 6) {
                TextField("输入 URL", text: binding(\.urlText))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($urlFocused)
                    .onSubmit { navigate() }

                Button(action: navigate) {
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Menu {
                if let index = workspaceIndexHTML {
                    Button("打开 index.html") { loadURL(index) }
                }
                Button("外部打开") {
                    if let url = selectedTab.loadedURL { NSWorkspace.shared.open(url) }
                }
                .disabled(selectedTab.loadedURL == nil)
                Divider()
                Button("扫描本地服务") { scanLocalServers() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var newTabPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("本地")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Button { scanLocalServers() } label: {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("重新扫描")
                }
                .padding(.horizontal, 4)

                if localServers.filter(\.isAlive).isEmpty {
                    Text(localServers.isEmpty ? "正在扫描常用端口…" : "未发现运行中的本地服务")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 4)
                } else {
                    ForEach(localServers.filter(\.isAlive)) { server in
                        LocalServerCard(entry: server) {
                            loadURL(server.url.absoluteString)
                        }
                    }
                }

                if let index = workspaceIndexHTML {
                    LocalFileCard(path: "index.html", url: index) {
                        loadURL(index)
                    }
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.appBackground)
    }

    // MARK: - Standalone (non-rail) chrome

    private var standaloneHeader: some View {
        HStack {
            Label("浏览器", systemImage: "globe")
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            if isLoading { ProgressView().controlSize(.small) }
        }
        .frame(height: 50)
        .padding(.horizontal, 16)
    }

    private var standaloneToolbar: some View {
        HStack(spacing: 4) {
            BrowserChromeButton(systemImage: "chevron.left", help: "后退", disabled: !canGoBack) {
                NotificationCenter.default.post(name: .browserGoBack, object: nil)
            }
            BrowserChromeButton(systemImage: "chevron.right", help: "前进", disabled: !canGoForward) {
                NotificationCenter.default.post(name: .browserGoForward, object: nil)
            }
            BrowserChromeButton(systemImage: "arrow.clockwise", help: "刷新") {
                NotificationCenter.default.post(name: .browserReload, object: nil)
            }

            TextField("URL", text: binding(\.urlText))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 6))
                .focused($urlFocused)
                .onSubmit { navigate() }

            Button("前往") { navigate() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Tab helpers

    private func binding<T>(_ keyPath: WritableKeyPath<BrowserTab, T>) -> Binding<T> {
        Binding(
            get: { tabs[selectedTabIndex][keyPath: keyPath] },
            set: { newValue in
                tabs[selectedTabIndex][keyPath: keyPath] = newValue
            }
        )
    }

    private func updateSelectedTab(_ transform: (inout BrowserTab) -> Void) {
        transform(&tabs[selectedTabIndex])
    }

    private func closeTab(_ id: UUID) {
        guard tabs.count > 1 else {
            withAnimation(.easeOut(duration: 0.18)) { appState.closeActiveRightTool() }
            return
        }
        tabs.removeAll { $0.id == id }
        if selectedTabID == id { selectedTabID = tabs.first?.id }
    }

    // MARK: - Navigation

    private var workspaceIndexHTML: String? {
        guard let workspace = thread.workspacePath else { return nil }
        let candidates = ["index.html", "public/index.html", "dist/index.html"]
        for rel in candidates {
            let full = (workspace as NSString).appendingPathComponent(rel)
            if FileManager.default.fileExists(atPath: full) { return URL(fileURLWithPath: full).absoluteString }
        }
        return nil
    }

    private func bootstrapStandaloneURL() {
        if let index = workspaceIndexHTML {
            loadURL(index)
        } else if selectedTab.loadedURL == nil {
            navigate()
        }
    }

    private func navigate() {
        loadURL(selectedTab.urlText)
    }

    private func loadURL(_ raw: String) {
        loadError = nil
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let resolved: URL?
        if trimmed.hasPrefix("file://") || trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            resolved = URL(string: trimmed)
        } else if trimmed.hasPrefix("/") {
            resolved = URL(fileURLWithPath: trimmed)
        } else if let workspace = thread.workspacePath {
            let full = (workspace as NSString).appendingPathComponent(trimmed)
            if FileManager.default.fileExists(atPath: full) {
                resolved = URL(fileURLWithPath: full)
            } else if trimmed.contains(".") && !trimmed.contains(" ") {
                resolved = URL(fileURLWithPath: full)
            } else {
                resolved = URL(string: "http://\(trimmed)")
            }
        } else {
            resolved = URL(string: trimmed.contains("://") ? trimmed : "http://\(trimmed)")
        }

        guard let resolved else {
            loadError = "无法解析地址"
            return
        }

        updateSelectedTab { tab in
            tab.urlText = resolved.isFileURL ? resolved.path : resolved.absoluteString
            tab.loadedURL = resolved
            tab.showingNewTabPage = false
            tab.title = resolved.host ?? resolved.lastPathComponent
        }
    }

    private func scanLocalServers() {
        localServers = scanPorts.map { LocalServerEntry(port: $0) }
        Task {
            var updated = localServers
            await withTaskGroup(of: (Int, Bool).self) { group in
                for port in scanPorts {
                    group.addTask {
                        (port, await Self.probeLocalhost(port: port))
                    }
                }
                for await (port, alive) in group {
                    if let idx = updated.firstIndex(where: { $0.port == port }) {
                        updated[idx].isAlive = alive
                    }
                }
            }
            let alive = updated.filter(\.isAlive).sorted { $0.port < $1.port }
            let dead = updated.filter { !$0.isAlive }.sorted { $0.port < $1.port }
            await MainActor.run {
                localServers = alive + dead
            }
        }
    }

    private static func probeLocalhost(port: Int) async -> Bool {
        guard let url = URL(string: "http://localhost:\(port)") else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 0.35
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse {
                return (200..<500).contains(http.statusCode)
            }
        } catch {}
        return false
    }
}

// MARK: - New tab widgets

private struct BrowserTabPill: View {
    let title: String
    let isSelected: Bool
    var onSelect: () -> Void
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onSelect) {
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .buttonStyle(.plain)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(isSelected ? Theme.subtleFill : Color.clear, in: Capsule())
        .overlay(Capsule().stroke(isSelected ? Theme.hairline : Color.clear, lineWidth: 1))
    }
}

private struct LocalServerCard: View {
    let entry: LocalServerEntry
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.subtleFill)
                    .frame(width: 52, height: 40)
                    .overlay {
                        Image(systemName: "globe")
                            .font(.system(size: 16))
                            .foregroundStyle(.tertiary)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text("localhost:\(entry.port)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(entry.url.absoluteString)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Circle()
                    .fill(entry.isAlive ? Color.green : Color.primary.opacity(0.15))
                    .frame(width: 8, height: 8)
            }
            .padding(12)
            .background(hovering ? Theme.sidebarRowHover : Theme.panelBackground,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct LocalFileCard: View {
    let path: String
    let url: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.subtleFill)
                    .frame(width: 52, height: 40)
                    .overlay {
                        Image(systemName: "doc.text")
                            .font(.system(size: 16))
                            .foregroundStyle(.tertiary)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(path)
                        .font(.system(size: 13, weight: .semibold))
                    Text("工作区文件")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            .padding(12)
            .background(Theme.panelBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Web view

private struct BrowserWebView: NSViewRepresentable {
    @Binding var url: URL?
    @Binding var canGoBack: Bool
    @Binding var canGoForward: Bool
    @Binding var isLoading: Bool
    @Binding var loadError: String?
    var onURLChange: ((URL?) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        context.coordinator.webView = view

        let center = NotificationCenter.default
        center.addObserver(context.coordinator, selector: #selector(Coordinator.goBack), name: .browserGoBack, object: nil)
        center.addObserver(context.coordinator, selector: #selector(Coordinator.goForward), name: .browserGoForward, object: nil)
        center.addObserver(context.coordinator, selector: #selector(Coordinator.reload), name: .browserReload, object: nil)

        if let url { view.load(URLRequest(url: url)) }
        return view
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        guard let url else { return }
        if context.coordinator.lastLoadedURL != url {
            context.coordinator.lastLoadedURL = url
            webView.load(URLRequest(url: url))
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: BrowserWebView
        weak var webView: WKWebView?
        var lastLoadedURL: URL?

        init(_ parent: BrowserWebView) { self.parent = parent }

        @objc func goBack() { webView?.goBack() }
        @objc func goForward() { webView?.goForward() }
        @objc func reload() { webView?.reload() }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.isLoading = true
            parent.loadError = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
            parent.canGoBack = webView.canGoBack
            parent.canGoForward = webView.canGoForward
            if let current = webView.url {
                parent.url = current
                parent.onURLChange?(current)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
            parent.loadError = error.localizedDescription
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain, ns.code == NSURLErrorCancelled { return }
            parent.loadError = error.localizedDescription
        }
    }
}

private struct BrowserChromeButton: View {
    let systemImage: String
    var help: String = ""
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 24)
        }
        .buttonStyle(.plain)
        .foregroundStyle(disabled ? Color.secondary.opacity(0.35) : Color.secondary)
        .disabled(disabled)
        .help(help)
    }
}

extension Notification.Name {
    fileprivate static let browserGoBack = Notification.Name("ds.browserGoBack")
    fileprivate static let browserGoForward = Notification.Name("ds.browserGoForward")
    fileprivate static let browserReload = Notification.Name("ds.browserReload")
}
