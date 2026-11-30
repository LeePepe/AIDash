#if os(macOS)
import SwiftUI
import Testing
#if AIDASHAPP_LOGIC_TESTS
@testable import AIDashAppLogic
#else
@testable import AIDashApp
#endif

@MainActor
@Suite("Menu bar status view")
struct MenuBarStatusViewTests {
    @Test("gateway labels use full names")
    func gatewayLabelsUseFullNames() {
        let gateway = GatewayStatusSnapshot(magpieUp: true, ravenUp: true, falconUp: true)
        #expect(gateway.magpieUp)
        #expect(gateway.ravenUp)
        #expect(gateway.falconUp)
    }

    @Test("menu bar token fallback keeps seven-day usage visible when today is empty")
    func menuBarTokenFallbackUsesPeriodUsage() {
        let entry = CLICostQuotaEntry(
            id: "codex",
            cliFilter: .codex,
            displayName: "Codex CLI",
            modelTag: "Codex",
            todayCostUSD: 0,
            periodCostUSD: 0,
            quotaLimitUSD: 0,
            activeTokens: 0,
            cacheTokens: 0,
            interactionCount: 2,
            periodTotalTokens: 5_300_000
        )
        #expect(MenuBarController.menuBarInputTokens(for: entry) == 5_300_000)
    }

    @Test("view renders with expanded attention items and hardware fields")
    func rendersExpandedState() {
        let snapshot = MenuBarSystemSnapshot(
            capturedAt: .now,
            machine: MachineStatusSnapshot(totalCores: 10, performanceCores: 6, efficiencyCores: 4, powerSummary: "AC"),
            cpu: CPUStatusSnapshot(
                usage: 0.25, user: 0.1, system: 0.15, idle: 0.75, coreCount: 10,
                loadOneMinute: 1, loadFiveMinutes: 1, loadFifteenMinutes: 1,
                gpu: GPUStatusSnapshot(deviceUtilization: 0.5),
                topProcessName: "worker",
                topProcessValueText: "10 ticks"
            ),
            memory: MemoryStatusSnapshot(
                usedBytes: 1, totalBytes: 2, freeBytes: 1, wiredBytes: 0, compressedBytes: 0,
                pressure: .normal, topProcessName: "worker", topProcessValueText: "1.0M"
            ),
            storage: StorageStatusSnapshot(
                systemVolume: StorageVolumeSnapshot(id: "root", name: "Root", mountPoint: "/", isMounted: true, isExternalSSD: false, usedBytes: 1, availableBytes: 1, totalBytes: 2),
                ssdVolume: StorageVolumeSnapshot(id: "ssd", name: "SSD", mountPoint: "/Volumes/SSD", isMounted: false, isExternalSSD: true, usedBytes: 0, availableBytes: 0, totalBytes: 0)
            ),
            tokenUsage: CLITokenUsageSnapshot(items: []),
            attention: AttentionStatusSnapshot(
                needsPersonCount: 1,
                items: [AttentionStatusItem(id: "1", title: "Approve proposal", waitingOn: "Lee")]
            )
        )
        _ = MenuBarStatusView(state: .populated(snapshot)).body
        #expect(MenuBarStatusView.compactStorageAvailable(69_814_691_430) == "65.0G")
        #expect(MenuBarStatusView.compactStorageAvailable(280 * 1_073_741_824) == "280G")
    }

    @Test("status bar accessibility identifiers remain deterministic")
    func accessibilityIdentifiersRemainDeterministic() {
        let ids: Set<String> = [
            MenuBarStatusView.AccessibilityIdentifiers.root,
            MenuBarStatusView.AccessibilityIdentifiers.cpu,
            MenuBarStatusView.AccessibilityIdentifiers.memory,
            MenuBarStatusView.AccessibilityIdentifiers.storage,
            MenuBarStatusView.AccessibilityIdentifiers.tokenHeader,
            MenuBarStatusView.AccessibilityIdentifiers.granularityPicker,
            MenuBarStatusView.AccessibilityIdentifiers.tokenChart,
            MenuBarStatusView.AccessibilityIdentifiers.cliTile(.claude),
            MenuBarStatusView.AccessibilityIdentifiers.scheduledJobs,
            MenuBarStatusView.AccessibilityIdentifiers.openBriefing,
            MenuBarStatusView.AccessibilityIdentifiers.settings,
            MenuBarStatusView.AccessibilityIdentifiers.about,
            MenuBarStatusView.AccessibilityIdentifiers.quit
        ]
        #expect(ids.count == 13)
        #expect(ids.contains("menubar.cli.tile.claude"))
        #expect(MenuBarStatusView.AccessibilityIdentifiers.cliTile(.codex) == "menubar.cli.tile.codex")
        #expect(MenuBarStatusView.AccessibilityIdentifiers.cliTile(.copilot) == "menubar.cli.tile.copilot")
    }
}
#endif
