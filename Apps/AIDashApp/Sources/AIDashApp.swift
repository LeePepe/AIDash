import SwiftUI
import SwiftData
import AIDashCore
import AIDashUI

@main
struct AIDashApp: App {
    private let telemetryCoordinator: AIDashTelemetryCoordinator?
    #if os(macOS)
    private let runMode: RunMode
    private let menuBarController: MenuBarController?
    private let xpcListener: XPCListener?
    @State private var bootstrap: AppBootstrap
    #else
    @State private var bootstrap: AppBootstrap
    #endif

    init() {
        #if os(macOS)
        // Decide GUI vs. headless-agent vs. test-host ONCE, before any GUI/
        // CloudKit bring-up. The launchd-spawned agent carries AIDASH_XPC_AGENT=1
        // (set by the LaunchAgent plist); a user/Xcode launch does not; an XCTest
        // host is detected via the injected bundle. Agent mode must NOT attach
        // CloudKit (SIGTRAPs headless); test-host mode must NOT install the
        // launchd job or resume the machService listener (real launchctl side
        // effects + `_xpc_api_misuse` on a machService resume inside a test proc).
        let mode = RunMode.decide(
            env: ProcessInfo.processInfo.environment,
            args: CommandLine.arguments
        )
        self.runMode = mode
        let telemetryOrigin = ContinuousClock.now
        let telemetryNow = { telemetryOrigin.duration(to: ContinuousClock.now) }
        let telemetryLaunchStart = mode == .gui ? telemetryNow() : nil
        self.telemetryCoordinator = mode == .gui
            ? AIDashTelemetryCoordinator(
                mode: mode,
                preferences: AIDashTelemetryPreferences(),
                configuration: .production(),
                launchStart: telemetryLaunchStart,
                monotonicNow: telemetryNow
            )
            : nil

        // Install status bar chrome in both GUI and launchd-brokered app modes;
        // skip only in test-host mode.
        self.menuBarController = mode.showsAppChrome && !mode.isPreviewHost ? MenuBarController() : nil
        if mode.showsAppChrome && !mode.isPreviewHost {
            AIDashQAIntrospectionService.shared.startIfNeeded()
        }

        // Install/refresh the launchd LaunchAgent so launchd brokers the mach
        // service to THIS build. Only from a real GUI launch — never the agent
        // process (it IS the spawned job) and never a test host (no real
        // launchctl side effects during `swift`/`xcodebuild test`).
        if mode == .previewHost {
            NSApplication.shared.setActivationPolicy(.regular)
            NSApplication.shared.activate(ignoringOtherApps: true)
        } else if mode == .gui {
            NSApplication.shared.setActivationPolicy(.regular)
            NSApplication.shared.activate(ignoringOtherApps: true)
            let outcome = LaunchdAgentInstaller.shared.registerIfNeeded()
            if !outcome.isHealthy {
                Self.recordLaunchAgentProblem(outcome)
            }
        }
        // PreviewHost is a self-contained visual instrument and must not bring
        // up launchd pulse jobs, XPC, CloudKit, or telemetry side effects.
        if mode.showsAppChrome && !mode.isPreviewHost,
           ScheduledPulseLaunchdInstaller.isAutoRegistrationEnabled() {
            let pulseOutcomes = ScheduledPulseLaunchdInstaller.shared.registerLiveJobs()
            Self.recordScheduledPulseProblems(pulseOutcomes)
        }

        // Start the XPC listener IMMEDIATELY — before any store loading —
        // so the mach service is active from the moment the process starts.
        // Store-independent commands (ping, schema.list) are served nonisolated
        // in XPCHandlers.execute() and respond even while the store is loading.
        // Store-dependent mutations return `internal.store_not_ready` until
        // the container is delivered by the loader.
        let handlers: XPCHandlers?
        if mode == .testHost || mode.isPreviewHost {
            self.xpcListener = nil
            handlers = nil
        } else {
            let h = XPCHandlers(container: nil)
            let listener = XPCListener(handlers: h)
            listener.start()
            self.xpcListener = listener
            handlers = h
        }

        let boot = AppBootstrap(handlers: handlers)
        _bootstrap = State(initialValue: boot)

        // Both agent and GUI modes load off-MainActor via nonisolated loaders.
        // Even if the SQLite/CloudKit open hangs indefinitely, MainActor is
        // never blocked: SwiftUI renders, XPC dispatches ping/schema.list.
        //
        // The loader strategy is a testable seam on RunMode — see
        // RunMode.loaderStrategy and its tests in RunModeTests.
        switch mode.loaderStrategy {
        case .agent:
            boot.startDetached(loader: AgentContainerLoader())
        case .gui:
            boot.startDetached(loader: GUIContainerLoader())
        case .none:
            break
        }

        #else
        let mode = RunMode.decide(
            env: ProcessInfo.processInfo.environment,
            args: CommandLine.arguments
        )
        let telemetryOrigin = ContinuousClock.now
        let telemetryNow = { telemetryOrigin.duration(to: ContinuousClock.now) }
        let telemetryLaunchStart = mode == .gui ? telemetryNow() : nil
        self.telemetryCoordinator = mode == .gui
            ? AIDashTelemetryCoordinator(
                mode: mode,
                preferences: AIDashTelemetryPreferences(),
                configuration: .production(),
                launchStart: telemetryLaunchStart,
                monotonicNow: telemetryNow
            )
            : nil

        // iOS/iPadOS: off-MainActor via GUIContainerLoader. Same guarantee as
        // macOS — MainActor never blocks on store open. The CloudKit-vs-local
        // decision runs nonisolated in CloudKitContainer's static methods.
        let boot = AppBootstrap()
        _bootstrap = State(initialValue: boot)
        boot.startDetached(loader: GUIContainerLoader())
        #endif
    }

    @SceneBuilder
    var body: some Scene {
        #if os(macOS)
        // Present the briefing window content in both GUI and launchd-brokered
        // app modes; only test-host mode is headless.
        let mode = runMode
        BriefingWindowScene(
            state: bootstrap.containerState,
            headless: !runMode.showsAppChrome,
            telemetryCoordinator: telemetryCoordinator,
            previewHostMode: runMode.isPreviewHost,
            onRetry: {
                switch mode.loaderStrategy {
                case .agent:
                    bootstrap.startDetached(loader: AgentContainerLoader())
                case .gui:
                    bootstrap.startDetached(loader: GUIContainerLoader())
                case .none:
                    break
                }
            }
        )
        #else
        BriefingWindowScene(
            state: bootstrap.containerState,
            telemetryCoordinator: telemetryCoordinator,
            onRetry: {
                bootstrap.startDetached(loader: GUIContainerLoader())
            }
        )
        #endif
    }

    #if os(macOS)
    /// Append a loud, actionable line to the shared push-error log when the
    /// LaunchAgent install failed, so a broken XPC bring-up is visible to whoever
    /// inspects why AIDash pushes stopped landing — the same log the aidata push
    /// path writes to. Best-effort: never throws from init.
    private static func recordLaunchAgentProblem(
        _ outcome: LaunchdAgentInstaller.RegistrationOutcome
    ) {
        guard case .failed(let reason) = outcome else { return }
        appendLaunchdProblemLine("AIDash XPC LaunchAgent problem: \(reason)")
    }

    private static func recordScheduledPulseProblems(
        _ outcomes: [ScheduledPulseLaunchdInstaller.RegistrationOutcome]
    ) {
        for outcome in outcomes {
            guard let reason = outcome.failureDescription else { continue }
            appendLaunchdProblemLine("Scheduled Pulse LaunchAgent problem: \(reason)")
        }
    }

    private static func appendLaunchdProblemLine(_ message: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "\(stamp) — \(message)\n"
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Development/AIDash/.aidash-state/aidash-push-errors.log")
        try? FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let handle = try? FileHandle(forWritingTo: path) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            if let data = line.data(using: .utf8) { try? handle.write(contentsOf: data) }
        } else {
            try? line.data(using: .utf8)?.write(to: path)
        }
    }
    #endif
}
