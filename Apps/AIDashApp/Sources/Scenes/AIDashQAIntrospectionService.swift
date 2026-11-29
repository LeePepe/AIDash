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
        store: DashboardWorkspaceStore? = nil,
        controller: MenuBarController? = nil
    ) {
        self.outputDirectoryOverride = outputDirectoryURL
        self.injectedStore = store
        self.injectedController = controller
    }

    public var outputDirectoryURL: URL {
        outputDirectoryOverride
            ?? LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL()
                .appendingPathComponent("Library/Application Support/AIDash", isDirectory: true)
    }

    public var runtimeStateURL: URL {
        outputDirectoryURL.appendingPathComponent("qa-runtime-state.json")
    }

    public func startIfNeeded() {
        guard !started else { return }
        started = true
        let center = DistributedNotificationCenter.default()
        for name in [
            Notification.Name("com.leepepe.AIDash.qa.command"),
            Notification.Name("com.leepepe.AIDash.qa.inspect")
        ] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                var values: [String: String] = [:]
                for key in ["cmd", "action", "section", "filter", "goal_id", "output_dir"] {
                    if let value = notification.userInfo?[key] as? String {
                        values[key] = value
                    }
                }
                let command = values["cmd"] ?? values["action"] ?? (notification.object as? String) ?? "snapshot"
                MainActor.assumeIsolated {
                    self?.handle(command: command, userInfo: values)
                }
            }
            observers.append(observer)
        }
        writeSnapshot()
    }

    public func notifyWorkspaceUpdated() {
        Task { @MainActor [weak self] in
            self?.writeSnapshot()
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
        let goals = workStatus?.goals ?? []
        let filterCounts = Dictionary(uniqueKeysWithValues: GoalWorkStreamFilter.allCases.map { filter in
            (filter.rawValue, goals.filter(filter.matches).count)
        })
        return AIDashQARuntimeState.GoalWorkbench(
            coverageStatus: workStatus?.coverageStatus ?? "missing",
            sampleSize: workStatus?.sampleSize ?? 0,
            windowCST: workStatus?.windowCST ?? "14d",
            selectedFilter: selectedFilter.rawValue,
            selectedCohortID: selectedCohortID,
            pulseGoalsCount: workStatus?.pulse.goalsCount ?? 0,
            pulseSessionsCount: workStatus?.pulse.sessionsCount ?? 0,
            firstPassRatePct: workStatus?.trendSummary.firstPassRatePct,
            medianGoalDurationSec: workStatus?.trendSummary.medianGoalDurationSec,
            spinReworkPct: workStatus?.trendSummary.spinReworkPct ?? 0,
            totalGoalsInArray: goals.count,
            focusAnomalyCount: goals.filter(\.isFocusAnomaly).count,
            steadyDeliveredCount: goals.filter {
                !$0.isUnassignedBucket && !$0.isFocusAnomaly && GoalWorkStreamFilter.delivered.matches($0)
            }.count,
            repoGroupsCount: workStatus?.repoDeliveredGroups.count ?? 0,
            skillCohortsCount: workStatus?.skillVersionCohorts.count ?? 0,
            unassignedSessionsCount: goals.filter(\.isUnassignedBucket).reduce(0) { $0 + $1.sessions.count },
            filterCounts: filterCounts,
            expandedGoalIDs: expandedGoalIDs.sorted(),
            expandedRepos: expandedRepos.sorted(),
            isUnassignedExpanded: isUnassignedExpanded
        )
    }

    private static func resolveStatusBarCLIEntries(
        snapshot: MenuBarSystemSnapshot?,
        selectedDate: String,
        fallback: [AIDashQACLIEntry]
    ) -> [AIDashQACLIEntry] {
        guard let snapshot else { return fallback }
        if LiveDashboardTelemetryReader.isLiveEnvironment,
           let live = LiveDashboardTelemetryReader.loadLiveDataset(forDate: selectedDate, fallbackUsage: snapshot.tokenUsage) {
            return live.entries.map(qaEntry(from:))
        }
        return DashboardWorkspaceStore.deriveCLIEntries(from: snapshot.tokenUsage, forDate: selectedDate).map(qaEntry(from:))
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
            try FileManager.default.createDirectory(at: outputDirectoryURL, withIntermediateDirectories: true)
            try data.write(to: runtimeStateURL, options: .atomic)
        } catch {
            return
        }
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
            let output = info["output_dir"].map { URL(fileURLWithPath: $0) }
            renderedScreenshots = renderLiveSurfaces(outputDirectoryURL: output)
        default:
            break
        }
        writeSnapshot()
    }

    private func renderLiveSurfaces(outputDirectoryURL: URL?) -> [String] {
        let directory = outputDirectoryURL ?? self.outputDirectoryURL.appendingPathComponent("qa-screenshots", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return [] }
        let store = injectedStore ?? DashboardWorkspaceStore.shared
        let controller = injectedController ?? MenuBarController.shared
        var paths: [String] = []
        if let controller, render(MenuBarStatusView(state: controller.currentStatusState).frame(width: 360), name: "statusbar", directory: directory) {
            paths.append(directory.appendingPathComponent("statusbar.png").path)
        }
        let originalSection = store.selectedSection
        for section in [DashboardWorkspaceSection.overview, .goalWorkStream, .agentEfficiency, .scheduledPulse] {
            store.selectedSection = section
            if render(AIDashMacWorkspaceView(store: store).frame(width: 1440, height: 900), name: section.rawValue, directory: directory) {
                paths.append(directory.appendingPathComponent("\(section.rawValue).png").path)
            }
        }
        store.selectedSection = originalSection
        if render(
            GoalWorkStreamWorkbenchView(summary: store.liveEfficiencySummary, isLoading: store.systemState == .loading)
                .frame(width: 1200, height: 860),
            name: "goal-workbench",
            directory: directory
        ) {
            paths.append(directory.appendingPathComponent("goal-workbench.png").path)
        }
        return paths
    }

    private func render<V: View>(_ view: V, name: String, directory: URL) -> Bool {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        let url = directory.appendingPathComponent("\(name).png")
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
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
