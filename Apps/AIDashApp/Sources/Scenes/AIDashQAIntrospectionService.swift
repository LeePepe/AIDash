#if os(macOS)
import AppKit
import Foundation
import SwiftUI

public extension Notification.Name {
    static let aidashQASelectGoalFilter = Notification.Name("com.leepepe.AIDash.qa.selectGoalFilter")
    static let aidashQAExpandGoal = Notification.Name("com.leepepe.AIDash.qa.expandGoal")
}

public struct AIDashQACLIEntry: Codable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let totalTokens: UInt64
    public let periodTotalTokens: UInt64
    public let usedFraction: Double
    public let health: String
    public let isAvailable: Bool
}

public struct AIDashQARuntimeState: Codable, Equatable, Sendable {
    public struct Overall: Codable, Equatable, Sendable {
        public let selectedSection: String
        public let selectedDateString: String
        public let todayGrandTotalTokens: UInt64
        public let periodGrandTotalTokens: UInt64
        public let todayTotalCostUSD: Double
        public let periodTotalCostUSD: Double
        public let pendingActionCount: Int
        public let completedActionCount: Int
        public let sidebarBadges: [String: Int]
        public let cliEntries: [AIDashQACLIEntry]
        public let windowFrame: [String: Double]
    }

    public struct GoalWorkbench: Codable, Equatable, Sendable {
        public let coverageStatus: String
        public let sampleSize: Int
        public let windowCST: String
        public let selectedFilter: String
        public let selectedCohortID: String?
        public let pulseGoalsCount: Int
        public let pulseSessionsCount: Int
        public let firstPassRatePct: Double?
        public let medianGoalDurationSec: Double?
        public let spinReworkPct: Double
        public let totalGoalsInArray: Int
        public let focusAnomalyCount: Int
        public let steadyDeliveredCount: Int
        public let repoGroupsCount: Int
        public let skillCohortsCount: Int
        public let unassignedSessionsCount: Int
        public let filterCounts: [String: Int]
        public let expandedGoalIDs: [String]
        public let expandedRepos: [String]
        public let isUnassignedExpanded: Bool
    }

    public struct StatusBar: Codable, Equatable, Sendable {
        public let buttonTitle: String
        public let toolTip: String
        public let statusBarButtonTitle: String
        public let statusBarTooltip: String
        public let isPanelOpen: Bool
        public let isPopoverOpen: Bool
        public let badgeMetricPreference: String
        public let stateKind: String
        public let cpuUsagePct: Double
        public let memoryUsedBytes: UInt64
        public let memoryTotalBytes: UInt64
        public let memoryPressure: String
        public let storageAvailableBytes: UInt64
        public let statusBarTodayTotalTokens: UInt64
        public let statusBarPeriodTotalTokens: UInt64
        public let summaryMenuTitles: [String]
        public let cliEntriesCount: Int
        public let cliEntries: [AIDashQACLIEntry]
    }

    public let generatedAt: Date
    public let overall: Overall
    public let goalWorkbench: GoalWorkbench
    public let statusBar: StatusBar
    public let renderedScreenshots: [String]
}

@MainActor
public final class AIDashQAIntrospectionService {
    public static let shared = AIDashQAIntrospectionService()

    private let outputDirectoryOverride: URL?
    private let enableFlagURLOverride: URL?
    private let tokenFileURLOverride: URL?
    private let environmentOverride: [String: String]?
    private let argumentsOverride: [String]?
    private weak var injectedStore: DashboardWorkspaceStore?
    private weak var injectedController: MenuBarController?
    private var observers: [NSObjectProtocol] = []
    private var started = false
    private var renderedScreenshots: [String] = []
    private var selectedFilter: GoalWorkStreamFilter = .all
    private var selectedCohortID: String?
    private var expandedGoalIDs: Set<String> = []
    private var expandedRepos: Set<String> = []
    private var isUnassignedExpanded = false

    public init(
        outputDirectoryURL: URL? = nil,
        enableFlagURL: URL? = nil,
        tokenFileURL: URL? = nil,
        environment: [String: String]? = nil,
        arguments: [String]? = nil,
        store: DashboardWorkspaceStore? = nil,
        controller: MenuBarController? = nil
    ) {
        self.outputDirectoryOverride = outputDirectoryURL
        self.enableFlagURLOverride = enableFlagURL
        self.tokenFileURLOverride = tokenFileURL
        self.environmentOverride = environment
        self.argumentsOverride = arguments
        self.injectedStore = store
        self.injectedController = controller
    }

    public var outputDirectoryURL: URL {
        outputDirectoryOverride
            ?? LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL()
                .appendingPathComponent("Library/Application Support/AIDash/qa", isDirectory: true)
    }

    public var screenshotsDirectoryURL: URL {
        outputDirectoryURL.appendingPathComponent("qa-screenshots", isDirectory: true)
    }

    public var enableFlagURL: URL {
        enableFlagURLOverride
            ?? LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL()
                .appendingPathComponent(".aidash/qa-introspection-enabled")
    }

    public var tokenFileURL: URL {
        tokenFileURLOverride ?? outputDirectoryURL.appendingPathComponent("qa-auth.token")
    }

    public var runtimeStateURL: URL {
        outputDirectoryURL.appendingPathComponent("qa-runtime-state.json")
    }

    public var isExplicitlyEnabled: Bool {
        let env = environmentOverride ?? ProcessInfo.processInfo.environment
        let args = argumentsOverride ?? CommandLine.arguments
        if env["AIDASH_ENABLE_QA_INTROSPECTION"] == "1" { return true }
        if args.contains("--qa-introspection") { return true }
        return FileManager.default.fileExists(atPath: enableFlagURL.path)
    }

    public func startIfNeeded() {
        guard !started, isExplicitlyEnabled else { return }
        started = true
        guard ensureAuthorizationToken() != nil else {
            started = false
            return
        }
        let center = DistributedNotificationCenter.default()
        for name in [
            Notification.Name("com.leepepe.AIDash.qa.command"),
            Notification.Name("com.leepepe.AIDash.qa.inspect")
        ] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                var values: [String: String] = [:]
                for key in ["cmd", "action", "section", "filter", "goal_id", "subdir", "token"] {
                    if let value = notification.userInfo?[key] as? String {
                        values[key] = value
                    }
                }
                let command = values["cmd"] ?? values["action"] ?? (notification.object as? String) ?? "snapshot"
                MainActor.assumeIsolated {
                    self?.handleAuthorized(command: command, userInfo: values)
                }
            }
            observers.append(observer)
        }
        writeSnapshot()
    }

    public func notifyWorkspaceUpdated() {
        guard started else { return }
        Task { @MainActor [weak self] in
            guard let self, self.started else { return }
            self.writeSnapshot()
        }
    }

    public func updateGoalWorkbenchState(
        selectedFilter: GoalWorkStreamFilter,
        selectedCohortID: String?,
        expandedGoalIDs: Set<String>,
        expandedRepos: Set<String>,
        isUnassignedExpanded: Bool
    ) {
        self.selectedFilter = selectedFilter
        self.selectedCohortID = selectedCohortID
        self.expandedGoalIDs = expandedGoalIDs
        self.expandedRepos = expandedRepos
        self.isUnassignedExpanded = isUnassignedExpanded
        if started { writeSnapshot() }
    }

    public func makeRuntimeState() -> AIDashQARuntimeState {
        let store = injectedStore ?? DashboardWorkspaceStore.shared
        let controller = injectedController ?? MenuBarController.shared
        let entries = store.cliEntries.map(Self.qaEntry(from:))
        let statusState = controller?.currentStatusState ?? store.systemState
        let statusSnapshot: MenuBarSystemSnapshot? = {
            if case let .populated(snapshot) = statusState { return snapshot }
            return nil
        }()
        let statusEntries = Self.resolveStatusBarCLIEntries(
            snapshot: statusSnapshot,
            selectedDate: store.selectedDateString,
            cachedEntries: controller?.currentCachedCLIEntries,
            fallback: entries
        )
        let goalState = makeGoalWorkbenchState(from: store.liveEfficiencySummary?.workStatus)
        let status = AIDashQARuntimeState.StatusBar(
            buttonTitle: controller?.currentStatusBarTitle ?? "",
            toolTip: controller?.currentStatusBarToolTip ?? "",
            statusBarButtonTitle: controller?.currentStatusBarTitle ?? "",
            statusBarTooltip: controller?.currentStatusBarToolTip ?? "",
            isPanelOpen: controller?.isPanelOpen ?? false,
            isPopoverOpen: controller?.isPanelOpen ?? false,
            badgeMetricPreference: MenuBarDisplayPreferences.shared.badgeMetric.rawValue,
            stateKind: Self.stateKind(statusState),
            cpuUsagePct: (statusSnapshot?.cpu.usage ?? 0) * 100,
            memoryUsedBytes: statusSnapshot?.memory.usedBytes ?? 0,
            memoryTotalBytes: statusSnapshot?.memory.totalBytes ?? 0,
            memoryPressure: statusSnapshot?.memory.pressure.rawValue ?? "unknown",
            storageAvailableBytes: statusSnapshot?.storage.systemVolume.availableBytes ?? 0,
            statusBarTodayTotalTokens: statusEntries.reduce(0) { $0 + $1.totalTokens },
            statusBarPeriodTotalTokens: statusEntries.reduce(0) { $0 + $1.periodTotalTokens },
            summaryMenuTitles: controller?.currentSummaryTitles ?? [],
            cliEntriesCount: statusEntries.count,
            cliEntries: statusEntries
        )
        let frame = NSApp?.windows.first(where: { $0.isVisible && !$0.className.contains("StatusBar") })?.frame
        let overall = AIDashQARuntimeState.Overall(
            selectedSection: store.selectedSection.rawValue,
            selectedDateString: store.selectedDateString,
            todayGrandTotalTokens: store.todayGrandTotalTokens,
            periodGrandTotalTokens: store.periodGrandTotalTokens,
            todayTotalCostUSD: store.todayTotalCostUSD,
            periodTotalCostUSD: store.periodTotalCostUSD,
            pendingActionCount: store.pendingActionCount,
            completedActionCount: store.completedActionCount,
            sidebarBadges: Dictionary(uniqueKeysWithValues: DashboardWorkspaceSection.allCases.map {
                ($0.rawValue, store.sidebarBadgeCount(for: $0))
            }),
            cliEntries: entries,
            windowFrame: Self.frameDictionary(frame)
        )
        return AIDashQARuntimeState(
            generatedAt: Date(),
            overall: overall,
            goalWorkbench: goalState,
            statusBar: status,
            renderedScreenshots: renderedScreenshots
        )
    }

    private func makeGoalWorkbenchState(from workStatus: WorkStatusWorkbenchSnapshot?) -> AIDashQARuntimeState.GoalWorkbench {
        let assignedGoals = (workStatus?.goals ?? []).filter { !$0.isUnassignedBucket }
        let allGoals = workStatus?.goals ?? []
        let filterCounts = Dictionary(uniqueKeysWithValues: GoalWorkStreamFilter.allCases.map { filter in
            (filter.rawValue, assignedGoals.filter(filter.matchesAssignedGoal).count)
        })
        return AIDashQARuntimeState.GoalWorkbench(
            coverageStatus: workStatus?.coverageStatus ?? "missing",
            sampleSize: workStatus?.sampleSize ?? 0,
            windowCST: workStatus?.windowCST ?? "14d",
            selectedFilter: selectedFilter.rawValue,
            selectedCohortID: selectedCohortID,
            pulseGoalsCount: assignedGoals.count,
            pulseSessionsCount: workStatus?.pulse.sessionsCount ?? 0,
            firstPassRatePct: workStatus?.trendSummary.firstPassRatePct,
            medianGoalDurationSec: workStatus?.trendSummary.medianGoalDurationSec,
            spinReworkPct: workStatus?.trendSummary.spinReworkPct ?? 0,
            totalGoalsInArray: assignedGoals.count,
            focusAnomalyCount: assignedGoals.filter(\.isFocusAnomaly).count,
            steadyDeliveredCount: assignedGoals.filter { !$0.isFocusAnomaly }.count,
            repoGroupsCount: workStatus?.repoDeliveredGroups.count ?? 0,
            skillCohortsCount: workStatus?.skillVersionCohorts.count ?? 0,
            unassignedSessionsCount: allGoals.filter(\.isUnassignedBucket).reduce(0) { $0 + $1.sessions.count },
            filterCounts: filterCounts,
            expandedGoalIDs: expandedGoalIDs.sorted(),
            expandedRepos: expandedRepos.sorted(),
            isUnassignedExpanded: isUnassignedExpanded
        )
    }

    private static func resolveStatusBarCLIEntries(
        snapshot: MenuBarSystemSnapshot?,
        selectedDate: String,
        cachedEntries: [CLICostQuotaEntry]?,
        fallback: [AIDashQACLIEntry]
    ) -> [AIDashQACLIEntry] {
        if let cachedEntries, !cachedEntries.isEmpty {
            return cachedEntries.map(qaEntry(from:))
        }
        if !fallback.isEmpty {
            return fallback
        }
        guard let snapshot else { return fallback }
        return DashboardWorkspaceStore.deriveCLIEntries(
            from: snapshot.tokenUsage,
            forDate: selectedDate,
            allowLiveDatasetFallback: false
        ).map(qaEntry(from:))
    }

    public func retry() {
        writeSnapshot()
    }

    public func retrySnapshot() {
        retry()
    }

    public func writeSnapshot() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(makeRuntimeState()) else { return }
        do {
            try createControlledDirectory(outputDirectoryURL)
            try writeRestrictedFile(data, to: runtimeStateURL)
        } catch {
            return
        }
    }

    @discardableResult
    public func handleAuthorized(command: String, userInfo info: [String: String]) -> Bool {
        guard let expectedToken = currentAuthorizationToken(),
              let providedToken = info["token"],
              Self.constantTimeEquals(providedToken, expectedToken) else {
            return false
        }
        handle(command: command, userInfo: info)
        return true
    }

    private func handle(command: String, userInfo info: [String: String]) {
        let parts = command.split(separator: ":", maxSplits: 1).map(String.init)
        let action = parts.first ?? "snapshot"
        let value = parts.dropFirst().first
        let store = injectedStore ?? DashboardWorkspaceStore.shared
        switch action {
        case "snapshot":
            store.refreshFromProvider()
        case "open_statusbar", "open_statusbar_panel":
            (injectedController ?? MenuBarController.shared)?.openPanelForInspection()
        case "close_statusbar", "close_statusbar_panel":
            (injectedController ?? MenuBarController.shared)?.closePanelForInspection()
        case "select_section":
            let raw = info["section"] ?? value
            if let raw, let section = DashboardWorkspaceSection(rawValue: raw) {
                store.selectedSection = section
            }
        case "select_goal_filter":
            let raw = info["filter"] ?? value
            if let raw, let filter = GoalWorkStreamFilter(rawValue: raw) {
                NotificationCenter.default.post(name: .aidashQASelectGoalFilter, object: nil, userInfo: ["filter": filter.rawValue])
            }
        case "expand_goal":
            let goalID = info["goal_id"] ?? value
            if let goalID {
                NotificationCenter.default.post(name: .aidashQAExpandGoal, object: nil, userInfo: ["goal_id": goalID])
            }
        case "render_live_surfaces", "export_screenshots":
            let directory = resolveControlledScreenshotDirectory(subdir: info["subdir"])
            renderedScreenshots = renderLiveSurfaces(directory: directory)
        default:
            break
        }
        writeSnapshot()
    }

    internal func resolveControlledScreenshotDirectory(subdir: String?) -> URL {
        let base = screenshotsDirectoryURL.standardizedFileURL
        guard let subdir,
              !subdir.isEmpty,
              subdir.range(of: #"^[A-Za-z0-9_-]{1,48}$"#, options: .regularExpression) != nil else {
            return base
        }
        let candidate = base.appendingPathComponent(subdir, isDirectory: true).standardizedFileURL
        guard candidate.path.hasPrefix(base.path + "/") else { return base }
        return candidate
    }

    private func renderLiveSurfaces(directory: URL) -> [String] {
        guard (try? createControlledDirectory(directory)) != nil else { return [] }
        let store = injectedStore ?? DashboardWorkspaceStore.shared
        let controller = injectedController ?? MenuBarController.shared
        var paths: [String] = []
        if let controller, render(MenuBarStatusView(state: controller.currentStatusState).frame(width: 360), name: "qa_menubar_panel", directory: directory) {
            paths.append(directory.appendingPathComponent("qa_menubar_panel.png").path)
        }
        let originalSection = store.selectedSection
        let sectionScreenshots: [(DashboardWorkspaceSection, String)] = [
            (.overview, "qa_overview"),
            (.goalWorkStream, "qa_goal_stream"),
            (.agentEfficiency, "qa_skills_roi"),
            (.scheduledPulse, "qa_scheduled_pulse")
        ]
        for (section, name) in sectionScreenshots {
            store.selectedSection = section
            if render(AIDashMacWorkspaceView(store: store).frame(width: 1440, height: 900), name: name, directory: directory) {
                paths.append(directory.appendingPathComponent("\(name).png").path)
            }
        }
        store.selectedSection = originalSection
        if render(
            GoalWorkStreamWorkbenchView(summary: store.liveEfficiencySummary, isLoading: store.systemState == .loading)
                .frame(width: 1200, height: 860),
            name: "qa_goal_stream_detail",
            directory: directory
        ) {
            paths.append(directory.appendingPathComponent("qa_goal_stream_detail.png").path)
        }
        return paths
    }

    private func render<V: View>(_ view: V, name: String, directory: URL) -> Bool {
        let hostingView = NSHostingView(rootView: view)
        hostingView.frame = NSRect(origin: .zero, size: NSSize(width: 1, height: 1))
        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 1, height: 1),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let size = NSSize(width: max(fittingSize.width, 1), height: max(fittingSize.height, 1))
        hostingView.frame = NSRect(origin: .zero, size: size)
        window.setContentSize(size)
        window.displayIfNeeded()
        hostingView.layoutSubtreeIfNeeded()
        guard let bitmap = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else {
            window.close()
            return false
        }
        hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            window.close()
            return false
        }
        let url = directory.appendingPathComponent("\(name).png")
        do {
            try writeRestrictedFile(data, to: url)
            window.close()
            return true
        } catch {
            window.close()
            return false
        }
    }

    @discardableResult
    public func ensureAuthorizationToken() -> String? {
        if let existing = currentAuthorizationToken() { return existing }
        let token = "\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        guard let data = Data((token + "\n").utf8) as Data? else { return nil }
        do {
            try createControlledDirectory(tokenFileURL.deletingLastPathComponent())
            try writeRestrictedFile(data, to: tokenFileURL)
            return token
        } catch {
            return nil
        }
    }

    public func currentAuthorizationToken() -> String? {
        guard let raw = try? String(contentsOf: tokenFileURL, encoding: .utf8) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 32 ? trimmed : nil
    }

    private func createControlledDirectory(_ directory: URL) throws {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDir) {
            let values = try directory.resourceValues(forKeys: [.isSymbolicLinkKey])
            if values.isSymbolicLink == true || !isDir.boolValue {
                throw CocoaError(.fileWriteNoPermission)
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            return
        }
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    private func writeRestrictedFile(_ data: Data, to destination: URL) throws {
        if let values = try? destination.resourceValues(forKeys: [.isSymbolicLinkKey]),
           values.isSymbolicLink == true {
            throw CocoaError(.fileWriteNoPermission)
        }
        try data.write(to: destination, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    }

    private static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let lhsBytes = Array(lhs.utf8)
        let rhsBytes = Array(rhs.utf8)
        guard lhsBytes.count == rhsBytes.count, !lhsBytes.isEmpty else { return false }
        var diff: UInt8 = 0
        for (left, right) in zip(lhsBytes, rhsBytes) {
            diff |= left ^ right
        }
        return diff == 0
    }

    private static func qaEntry(from entry: CLICostQuotaEntry) -> AIDashQACLIEntry {
        AIDashQACLIEntry(
            id: entry.id,
            displayName: entry.displayName,
            totalTokens: entry.totalTokens,
            periodTotalTokens: entry.periodTotalTokens,
            usedFraction: entry.usedFraction,
            health: String(describing: entry.health),
            isAvailable: entry.isAvailable
        )
    }

    private static func stateKind(_ state: MenuBarStatusViewState) -> String {
        switch state {
        case .loading: return "loading"
        case .empty: return "empty"
        case .error: return "error"
        case .populated: return "populated"
        }
    }

    private static func frameDictionary(_ frame: NSRect?) -> [String: Double] {
        guard let frame else { return [:] }
        return ["x": frame.origin.x, "y": frame.origin.y, "width": frame.width, "height": frame.height]
    }

}
#endif
