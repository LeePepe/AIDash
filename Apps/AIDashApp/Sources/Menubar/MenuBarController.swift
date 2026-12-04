#if os(macOS)
// swiftlint:disable file_length
import AppKit
import SwiftUI

@MainActor
// swiftlint:disable:next type_body_length
public final class MenuBarController: NSObject, NSMenuDelegate {
    public static weak var shared: MenuBarController?
    public static let computerRefreshInterval: TimeInterval = 5
    public static let tokenRefreshInterval: TimeInterval = 60
    public struct CachedMenuBarTelemetry: Sendable, Equatable {
        public let dateString: String
        public let usage: CLITokenUsageSnapshot
        public let entries: [CLICostQuotaEntry]
        public let trends: [TrendDataPoint]
        public let capturedAt: Date

        public init(
            dateString: String,
            usage: CLITokenUsageSnapshot,
            entries: [CLICostQuotaEntry],
            trends: [TrendDataPoint],
            capturedAt: Date = Date()
        ) {
            self.dateString = dateString
            self.usage = usage
            self.entries = entries
            self.trends = trends
            self.capturedAt = capturedAt
        }
    }

    private var statusItem: NSStatusItem?
    private let statusProvider: any MenuBarSystemStatusProviding
    private var statusState: MenuBarStatusViewState = .loading
    private var cachedTelemetry: CachedMenuBarTelemetry?
    private var telemetryRefreshTask: Task<Void, Never>?
    private weak var panelItem: NSMenuItem?
    private var statusHostingView: NSHostingView<AnyView>?
    private var computerRefreshTimer: Timer?
    private var tokenRefreshTimer: Timer?
    private var preferencesObserver: NSObjectProtocol?
    private var isMenuOpen = false
    private var backingMenu: NSMenu?
    private var popoverPanel: NSPanel?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var resignKeyObserver: NSObjectProtocol?

    internal var statusItemForTesting: NSStatusItem? { statusItem }
    internal var statusStateForTesting: MenuBarStatusViewState { statusState }
    internal var cachedTelemetryForTesting: CachedMenuBarTelemetry? { cachedTelemetry }
    internal var menuForTesting: NSMenu? { statusItem?.menu ?? backingMenu }
    internal var popoverPanelForTesting: NSPanel? { popoverPanel }
    internal var isPanelOpenForTesting: Bool { isMenuOpen }

    public var currentStatusBarTitle: String { statusItem?.button?.title ?? "" }
    public var currentStatusBarToolTip: String { statusItem?.button?.toolTip ?? "" }
    public var currentSummaryTitles: [String] { summaryTitles }
    public var currentStatusState: MenuBarStatusViewState { statusState }
    public var currentCachedCLIEntries: [CLICostQuotaEntry]? { cachedTelemetry?.entries }
    public var currentCachedTrends: [TrendDataPoint]? { cachedTelemetry?.trends }
    public var isPanelOpen: Bool { isMenuOpen || popoverPanel?.isVisible == true }

    public convenience override init() {
        self.init(statusProvider: LiveMenuBarSystemStatusProvider())
    }

    public init(statusProvider: any MenuBarSystemStatusProviding) {
        self.statusProvider = statusProvider
        super.init()
        Self.shared = self
        installStatusItem()
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let icon = NSImage(
            systemSymbolName: "gauge.with.dots.needle.33percent",
            accessibilityDescription: Self.appName
        ) {
            icon.isTemplate = true
            icon.size = NSSize(width: 18, height: 18)
            item.button?.image = icon
            item.button?.imagePosition = .imageLeading
        }
        item.button?.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

        let menu = NSMenu()
        menu.delegate = self
        refreshStatus()

        let panel = NSMenuItem()
        panel.view = sizedHostedStatusView()
        menu.addItem(panel)
        panelItem = panel

        menu.addItem(summaryMenuItem(title: Self.cpuStatusTitle, tag: 1001))
        menu.addItem(summaryMenuItem(title: Self.memoryStatusTitle, tag: 1002))
        menu.addItem(summaryMenuItem(title: Self.storageStatusTitle, tag: 1003))
        menu.addItem(summaryMenuItem(title: Self.tokenStatusTitle, tag: 1004))
        for (offset, cli) in [AgentCLIKind.claude, .codex, .copilot].enumerated() {
            menu.addItem(summaryMenuItem(title: Self.cliTokenSummary(cli: cli, usage: nil), tag: 1005 + offset))
        }
        menu.addItem(summaryMenuItem(title: Self.networkStatusTitle, tag: 1008))

        backingMenu = menu
        item.menu = menu
        statusItem = item
        updateMenuPresentation()
        startPeriodicRefresh()
        preferencesObserver = NotificationCenter.default.addObserver(
            forName: .menuBarDisplayPreferencesDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateMenuPresentation()
            }
        }
        if LiveDashboardTelemetryReader.isLiveEnvironment {
            Self.installAppReopenHandlerIfNeeded()
        }
    }

    private static var reopenObserverInstalled = false
    private static var appDelegateProxy: MenuBarAppReopenDelegate?

    private static func installAppReopenHandlerIfNeeded() {
        guard !reopenObserverInstalled else { return }
        reopenObserverInstalled = true
        let proxy = MenuBarAppReopenDelegate()
        appDelegateProxy = proxy
        NSApplication.shared.delegate = proxy
    }

    internal static func shouldOpenDashboardOnReopen(hasVisibleMainWindow: Bool) -> Bool {
        !hasVisibleMainWindow
    }

    internal static func configureWindowForFullScreenMenuBar(_ window: NSWindow?) {
        guard let window else { return }
        window.collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle])
        if window.level.rawValue < NSWindow.Level.popUpMenu.rawValue {
            window.level = .popUpMenu
        }
    }

    internal static func makeFullScreenStatusPanel(contentView: NSView) -> NSPanel {
        let fitting = contentView.fittingSize
        let size = NSSize(width: 360, height: max(fitting.height, 1))
        let panel = FullScreenMenuBarPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        configureWindowForFullScreenMenuBar(panel)
        panel.contentView = contentView
        return panel
    }

    private func configurePopoverPanel() {
        let view = sizedHostedStatusView()
        let panel = Self.makeFullScreenStatusPanel(contentView: view)
        self.popoverPanel = panel
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.closeStatusItemPanel()
            }
        }
    }

    @objc internal func toggleStatusItemPanel(_ sender: Any?) {
        if isMenuOpen {
            closeStatusItemPanel()
        } else {
            showStatusItemPanel()
        }
    }

    public func showStatusItemPanel() {
        isMenuOpen = true
        refreshStatus()
        guard let button = statusItem?.button else { return }
        let view = sizedHostedStatusView()
        let panel = popoverPanel ?? Self.makeFullScreenStatusPanel(contentView: view)
        if popoverPanel == nil {
            popoverPanel = panel
        }
        panel.contentView = view
        Self.configureWindowForFullScreenMenuBar(panel)
        let fitting = view.fittingSize
        let panelSize = NSSize(width: 360, height: max(fitting.height, 1))

        if let buttonWindow = button.window {
            let buttonRectInWindow = button.convert(button.bounds, to: nil)
            let buttonScreenRect = buttonWindow.convertToScreen(buttonRectInWindow)
            let screen = buttonWindow.screen ?? NSScreen.main
            let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            var originX = round(buttonScreenRect.midX - panelSize.width / 2)
            originX = max(visibleFrame.minX + 8, min(originX, visibleFrame.maxX - panelSize.width - 8))
            let originY = buttonScreenRect.minY - panelSize.height - 6
            panel.setFrame(NSRect(origin: NSPoint(x: originX, y: originY), size: panelSize), display: true)
        } else {
            panel.setContentSize(panelSize)
        }

        button.highlight(true)
        panel.orderFrontRegardless()
        panel.makeKey()
        installClickOutsideMonitors()
    }

    public func closeStatusItemPanel() {
        guard isMenuOpen || popoverPanel?.isVisible == true else { return }
        isMenuOpen = false
        statusItem?.button?.highlight(false)
        popoverPanel?.orderOut(nil)
        removeClickOutsideMonitors()
    }

    private func installClickOutsideMonitors() {
        removeClickOutsideMonitors()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.closeStatusItemPanel()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                if event.type == .keyDown, event.keyCode == 53 {
                    self.closeStatusItemPanel()
                    return
                }
                if let panel = self.popoverPanel,
                   event.window !== panel,
                   event.window !== self.statusItem?.button?.window {
                    self.closeStatusItemPanel()
                }
            }
            return event
        }
    }

    private func removeClickOutsideMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }

    private func hostedStatusView() -> NSHostingView<AnyView> {
        let rootView = AnyView(
            MenuBarStatusView(
                state: statusState,
                onRefresh: { [weak self] in
                    self?.refreshStatus()
                },
                onOpenBriefing: { [weak self] in
                    self?.cancelMenuTracking()
                    self?.openBriefing()
                },
                onShowAbout: { [weak self] in
                    self?.cancelMenuTracking()
                    self?.showAbout()
                },
                onQuit: { [weak self] in
                    self?.cancelMenuTracking()
                    NSApplication.shared.terminate(nil)
                },
                onOpenScheduledPulse: { [weak self] in
                    self?.cancelMenuTracking()
                    DashboardWorkspaceStore.shared.openDashboardWindow(section: .scheduledPulse)
                },
                cachedCLIEntries: cachedTelemetry?.entries,
                cachedTrendPoints: cachedTelemetry?.trends
            )
        )
        if let statusHostingView {
            statusHostingView.rootView = rootView
            return statusHostingView
        }
        let statusHostingView = NSHostingView(rootView: rootView)
        self.statusHostingView = statusHostingView
        return statusHostingView
    }

    private func sizedHostedStatusView() -> NSView {
        let view = hostedStatusView()
        view.layoutSubtreeIfNeeded()
        let fitting = view.fittingSize
        view.frame.size = NSSize(width: 360, height: max(fitting.height, 1))
        return view
    }

    private func summaryMenuItem(title: String, tag: Int) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.isHidden = true
        item.tag = tag
        return item
    }

    public func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        refreshStatus()
    }

    public func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
    }

    public func refreshComputerSections() {
        guard case let .populated(snapshot) = statusState else {
            refreshStatus()
            return
        }
        let computer = statusProvider.captureComputerStatus()
        statusState = .populated(snapshot.updatingComputer(computer))
        updateMenuPresentation()
    }

    public func refreshTokenSection() {
        guard case let .populated(snapshot) = statusState else {
            refreshStatus()
            return
        }
        let token = statusProvider.captureTokenStatus()
        let updated = snapshot.updatingTokenUsage(token.usage, capturedAt: token.capturedAt)
        statusState = .populated(updated)
        scheduleBackgroundTelemetryRefresh(fallbackUsage: updated.tokenUsage)
        updateMenuPresentation()
    }

    public func stopPeriodicRefresh() {
        computerRefreshTimer?.invalidate()
        tokenRefreshTimer?.invalidate()
        computerRefreshTimer = nil
        tokenRefreshTimer = nil
        telemetryRefreshTask?.cancel()
        telemetryRefreshTask = nil
        if let preferencesObserver {
            NotificationCenter.default.removeObserver(preferencesObserver)
            self.preferencesObserver = nil
        }
        if let resignKeyObserver {
            NotificationCenter.default.removeObserver(resignKeyObserver)
            self.resignKeyObserver = nil
        }
        removeClickOutsideMonitors()
    }

    private func startPeriodicRefresh() {
        stopPeriodicRefresh()
        computerRefreshTimer = Timer(timeInterval: Self.computerRefreshInterval, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated {
                guard !self.isMenuOpen else { return }
                self.refreshComputerSections()
            }
        }
        tokenRefreshTimer = Timer(timeInterval: Self.tokenRefreshInterval, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated {
                guard !self.isMenuOpen else { return }
                self.refreshTokenSection()
            }
        }
        if let computerRefreshTimer {
            RunLoop.main.add(computerRefreshTimer, forMode: .common)
        }
        if let tokenRefreshTimer {
            RunLoop.main.add(tokenRefreshTimer, forMode: .common)
        }
    }

    public func refreshStatus() {
        statusState = statusProvider.captureStatusState()
        if case let .populated(snapshot) = statusState {
            scheduleBackgroundTelemetryRefresh(fallbackUsage: snapshot.tokenUsage)
        }
        updateMenuPresentation()
    }

    private func scheduleBackgroundTelemetryRefresh(fallbackUsage: CLITokenUsageSnapshot) {
        guard LiveDashboardTelemetryReader.isLiveEnvironment else { return }
        let targetDate = DashboardWorkspaceStore.todayDateString()
        telemetryRefreshTask?.cancel()
        telemetryRefreshTask = Task.detached(priority: .utility) { [weak self] in
            guard let live = await DashboardBackgroundTelemetryActor.shared.computeMenuBarTelemetry(
                forDate: targetDate,
                fallbackUsage: fallbackUsage
            ) else { return }
            guard !Task.isCancelled else { return }
            let entriesByCLI = Dictionary(uniqueKeysWithValues: live.entries.map { ($0.cliFilter.rawValue, $0) })
            let items = AgentCLIKind.allCases.map { cli -> CLITokenUsageItem in
                guard let entry = entriesByCLI[cli.rawValue] else {
                    return CLITokenUsageItem(cli: cli, inputTokens: 0, outputTokens: 0, cacheTokens: 0, isAvailable: false)
                }
                return CLITokenUsageItem(
                    cli: cli,
                    inputTokens: MenuBarController.menuBarInputTokens(for: entry),
                    outputTokens: 0,
                    cacheTokens: entry.cacheTokens,
                    isAvailable: entry.isAvailable,
                    interactionCount: entry.interactionCount
                )
            }
            let usage = CLITokenUsageSnapshot(
                items: items,
                claudeWeeklyRemainingPercent: fallbackUsage.claudeWeeklyRemainingPercent
            )
            let cached = CachedMenuBarTelemetry(
                dateString: targetDate,
                usage: usage,
                entries: live.entries,
                trends: live.trends
            )
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.cachedTelemetry = cached
                self.updateMenuPresentation()
            }
        }
    }

    public func openPanelForInspection() {
        showStatusItemPanel()
    }

    public func closePanelForInspection() {
        closeStatusItemPanel()
    }

    public func refreshStatusForInspection() {
        refreshStatus()
    }

    private func updateMenuPresentation() {
        guard let item = statusItem else { return }
        let view = sizedHostedStatusView()
        if popoverPanel != nil {
            popoverPanel?.contentView = view
            popoverPanel?.setContentSize(view.frame.size)
        } else {
            panelItem?.view = view
        }
        let targetMenu = item.menu ?? backingMenu
        if case let .populated(snapshot) = statusState {
            let telemetry = menuBarTelemetry(for: snapshot)
            let titles = Self.summaryTitles(for: snapshot, usage: telemetry.usage)
            item.button?.toolTip = titles.joined(separator: ", ")
            item.button?.title = MenuBarDisplayPreferences.shared.badgeMetric.formattedStatusBarTitle(
                snapshot: snapshot.updatingTokenUsage(telemetry.usage, capturedAt: snapshot.tokenCapturedAt),
                entries: telemetry.entries
            )
            for (tag, title) in zip(1001...1008, titles) {
                targetMenu?.item(withTag: tag)?.title = title
            }
        } else {
            item.button?.toolTip = Self.unavailableSummary
            item.button?.title = ""
            for tag in 1001...1008 {
                targetMenu?.item(withTag: tag)?.title = Self.unavailableSummary
            }
        }
    }

    private var summaryText: String {
        guard case let .populated(snapshot) = statusState else {
            return Self.unavailableSummary
        }
        let usage = menuBarTelemetry(for: snapshot).usage
        return Self.summaryTitles(for: snapshot, usage: usage).joined(separator: ", ")
    }

    private var summaryTitles: [String] {
        guard case let .populated(snapshot) = statusState else {
            return Array(repeating: Self.unavailableSummary, count: 8)
        }
        let usage = menuBarTelemetry(for: snapshot).usage
        return Self.summaryTitles(for: snapshot, usage: usage)
    }

    private static func summaryTitles(for snapshot: MenuBarSystemSnapshot, usage: CLITokenUsageSnapshot) -> [String] {
        [
            Self.cpuSummary(snapshot.cpu),
            Self.memorySummary(snapshot.memory),
            Self.storageSummary(snapshot.storage),
            Self.tokenSummary(usage),
            Self.cliTokenSummary(cli: .claude, usage: usage),
            Self.cliTokenSummary(cli: .codex, usage: usage),
            Self.cliTokenSummary(cli: .copilot, usage: usage),
            Self.networkSummary(snapshot.network)
        ]
    }

    private func menuBarTelemetry(for snapshot: MenuBarSystemSnapshot) -> (usage: CLITokenUsageSnapshot, entries: [CLICostQuotaEntry]) {
        let targetDate = DashboardWorkspaceStore.todayDateString()
        if let cachedTelemetry, cachedTelemetry.dateString == targetDate {
            let usage = CLITokenUsageSnapshot(
                items: cachedTelemetry.usage.items,
                claudeWeeklyRemainingPercent: snapshot.tokenUsage.claudeWeeklyRemainingPercent
                    ?? cachedTelemetry.usage.claudeWeeklyRemainingPercent
            )
            return (usage, cachedTelemetry.entries)
        }
        return (
            snapshot.tokenUsage,
            DashboardWorkspaceStore.deriveCLIEntries(
                from: snapshot.tokenUsage,
                forDate: targetDate,
                allowLiveDatasetFallback: false
            )
        )
    }

    @objc private func openBriefing() {
        DashboardWorkspaceStore.shared.openDashboardWindow(section: .overview)
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    private func cancelMenuTracking() {
        statusItem?.menu?.cancelTracking()
        closeStatusItemPanel()
    }

    static var appName: String {
        localized("menubar.app_name", "AIDash")
    }

    static var openBriefingTitle: String {
        localized("menubar.open_briefing", "Open Briefing")
    }

    static var aboutTitle: String {
        localized("menubar.about", "About AIDash")
    }

    static var quitTitle: String {
        localized("menubar.quit", "Quit AIDash")
    }

    static var refreshTitle: String {
        localized("menubar.status.refresh", "Refresh Status")
    }

    static var cpuStatusTitle: String {
        localized("menubar.status.cpu_status", "CPU status")
    }

    static var memoryStatusTitle: String {
        localized("menubar.status.memory_status", "Memory status")
    }

    static var storageStatusTitle: String {
        localized("menubar.status.storage_status", "Storage status")
    }

    static var networkStatusTitle: String {
        localized("menubar.status.network_status", "Network status")
    }

    static var tokenStatusTitle: String {
        localized("menubar.status.token_status", "Agent token status")
    }

    static var unavailableSummary: String {
        localized("menubar.status.unavailable_summary", "Status unavailable")
    }

    static func cpuSummary(_ cpu: CPUStatusSnapshot) -> String {
        String(
            format: localized("menubar.status.cpu_summary", "CPU %@ · %@ user · %@ system"),
            "\(Int(cpu.usage * 100))%",
            "\(Int(cpu.user * 100))%",
            "\(Int(cpu.system * 100))%"
        )
    }

    static func memorySummary(_ memory: MemoryStatusSnapshot) -> String {
        String(
            format: localized("menubar.status.memory_summary", "Memory %@ used · %@"),
            "\(Int(memory.usageFraction * 100))%",
            pressureTitle(memory.pressure)
        )
    }

    static func pressureTitle(_ pressure: MemoryPressureLevel) -> String {
        switch pressure {
        case .normal: return localized("menubar.status.pressure_normal", "Normal")
        case .warning: return localized("menubar.status.pressure_warning", "Warning")
        case .critical: return localized("menubar.status.pressure_critical", "Critical")
        }
    }

    static func storageSummary(_ storage: StorageStatusSnapshot) -> String {
        let ssd = storage.ssdVolume.isMounted
            ? "\(Int(storage.ssdVolume.usageFraction * 100))%"
            : localized("menubar.status.not_mounted", "Not Mounted")
        return String(
            format: localized("menubar.status.storage_summary", "Storage %@ · SSD %@"),
            "\(Int(storage.systemVolume.usageFraction * 100))%",
            ssd
        )
    }

    static func networkSummary(_ network: NetworkStatusSnapshot) -> String {
        String(
            format: localized("menubar.status.network_summary", "Network %@ · ↓ %@/s · ↑ %@/s"),
            network.interfaceName,
            ByteCountFormatter.string(fromByteCount: Int64(max(network.downloadBytesPerSecond, 0)), countStyle: .binary),
            ByteCountFormatter.string(fromByteCount: Int64(max(network.uploadBytesPerSecond, 0)), countStyle: .binary)
        )
    }

    static func tokenSummary(_ usage: CLITokenUsageSnapshot) -> String {
        String(
            format: localized("menubar.status.token_summary", "Agent tokens %@ active"),
            usage.totalActiveTokens.formatted(.number)
        )
    }

    internal nonisolated static func menuBarInputTokens(for entry: CLICostQuotaEntry) -> UInt64 {
        entry.activeTokens == 0 ? entry.periodTotalTokens : entry.activeTokens
    }

    static func cliTokenSummary(cli: AgentCLIKind, usage: CLITokenUsageSnapshot?) -> String {
        guard let usage, let item = usage.items.first(where: { $0.cli == cli }) else {
            return localized("menubar.status.unavailable_summary", "Status unavailable")
        }
        guard item.isAvailable else {
            return String(
                format: localized("menubar.status.cli_unavailable_summary", "%@ unavailable"),
                cli.rawValue
            )
        }
        return String(
            format: localized("menubar.status.cli_token_summary", "%@ %@ active · %@ cache"),
            cli.rawValue,
            item.activeTokens.formatted(.number),
            item.cacheTokens.formatted(.number)
        )
    }

    internal static func resolveLocalized(_ key: String, _ value: String) -> String {
        let resolved = Bundle.main.localizedString(forKey: key, value: value, table: nil)
        return (resolved.isEmpty || resolved == key || resolved.hasPrefix("menubar.")) ? value : resolved
    }

    private static func localized(_ key: String, _ value: String) -> String {
        resolveLocalized(key, value)
    }
}

public extension Notification.Name {
    static let openBriefingWindow = Notification.Name("openBriefingWindow")
}

@MainActor
private final class FullScreenMenuBarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class MenuBarAppReopenDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let hasVisibleMain = sender.windows.contains {
            $0.isVisible && $0.canBecomeMain && !$0.className.contains("StatusBar")
        }
        if MenuBarController.shouldOpenDashboardOnReopen(hasVisibleMainWindow: hasVisibleMain) {
            DashboardWorkspaceStore.shared.openDashboardWindow(
                section: DashboardWorkspaceStore.shared.selectedSection
            )
        }
        return true
    }
}
#endif
