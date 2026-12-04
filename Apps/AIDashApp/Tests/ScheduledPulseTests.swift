#if os(macOS)
import Foundation
import Testing
#if AIDASHAPP_LOGIC_TESTS
@testable import AIDashAppLogic
#else
@testable import AIDashApp
#endif

@MainActor
@Suite("AIDash Job Framework")
struct ScheduledPulseTests {
    private var fixtureJobs: [ScheduledJobDefinition] {
        ScheduledPulseRegistry.jobs(homeURL: URL(fileURLWithPath: "/tmp/tk3-scheduled-pulse"), fileExists: { path in
            path.hasSuffix("aidata_digest_run.sh") || path.hasSuffix("daily_learning_run.sh") || path.hasSuffix("linear_bot_bridge_run.sh") || path.hasSuffix("teams_digest_run.sh")
        })
    }

    @Test("registry reserves unavailable external prechecks")
    func registryShape() {
        #expect(fixtureJobs.map(\.id) == [.myPRSupervisor, .prAutoReview, .aidataDigest, .dailyLearning, .linearBotBridge, .teamsDigest])
        #expect(fixtureJobs.filter(\.isLive).map(\.id) == [.aidataDigest, .dailyLearning, .linearBotBridge, .teamsDigest])
        #expect(fixtureJobs.filter { !$0.isLive }.map(\.id) == [.myPRSupervisor, .prAutoReview])
        #expect(fixtureJobs.first { $0.id == .myPRSupervisor }?.displayName == "我的 PR")
        #expect(fixtureJobs.first { $0.id == .prAutoReview }?.displayName == "特定人 PR")
        #expect(fixtureJobs.first { $0.id == .aidataDigest }?.displayName == "每日简报")
        #expect(fixtureJobs.first { $0.id == .dailyLearning }?.displayName == "每日学习推荐")
        #expect(fixtureJobs.first { $0.id == .linearBotBridge }?.displayName == "Linear @bot 桥接")
        #expect(fixtureJobs.first { $0.id == .teamsDigest }?.displayName == "Teams 会话草稿")
    }

    @Test("legacy launchd pulse auto-registration is opt-in")
    func legacyLaunchdPulseAutoRegistrationIsOptIn() {
        #expect(!ScheduledPulseLaunchdInstaller.isAutoRegistrationEnabled(env: [:]))
        #expect(!ScheduledPulseLaunchdInstaller.isAutoRegistrationEnabled(env: [
            "AIDASH_ENABLE_LEGACY_LAUNCHD_PULSE": "0"
        ]))
        #expect(ScheduledPulseLaunchdInstaller.isAutoRegistrationEnabled(env: [
            "AIDASH_ENABLE_LEGACY_LAUNCHD_PULSE": "1"
        ]))
        #expect(!ScheduledPulseLaunchdInstaller.isAutoRegistrationEnabled(env: [
            "AIDASH_ENABLE_LEGACY_LAUNCHD_PULSE": "true"
        ]))
    }

    @Test("external scheduler receipts keep absent launchd jobs healthy")
    func externalSchedulerReceiptHealth() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("aidash-external-scheduler-fixture", isDirectory: true)
        let lastRun = Date()
        let timestamp = ISO8601DateFormatter().string(from: lastRun)
        let stateData = Data("""
        {"id":"daily-learning","lastResult":"succeeded","lastRunAt":"\(timestamp)"}
        """.utf8)
        let registry = ScheduledPulseRegistry.jobs(homeURL: home, fileExists: { _ in true })
        let read: LiveDashboardTelemetryReader.ScheduledJobFileReader = { url in
            url.lastPathComponent == "state.json" && url.path.contains("daily-learning") ? stateData : nil
        }
        let snapshot = LiveDashboardTelemetryReader.loadScheduledPulseSnapshot(
            now: lastRun,
            registry: registry,
            fileReader: read,
            homeURL: home
        )
        let status = try #require(snapshot.jobs.first(where: { $0.id == .dailyLearning }))
        #expect(status.health == .healthy)
        #expect(!status.isLoaded)
        #expect(abs((status.lastRun ?? .distantPast).timeIntervalSince(lastRun)) < 1)
        #expect(abs((status.lastTick ?? .distantPast).timeIntervalSince(lastRun)) < 1)
        #expect(!status.isUnhealthy)

        let framework = LiveDashboardTelemetryReader.loadScheduledJobFrameworkSnapshot(
            now: lastRun,
            fileReader: read,
            homeURL: home,
            registry: registry
        )
        let entry = try #require(framework.entries.first(where: { $0.id == .dailyLearning }))
        #expect(entry.launchdStatus?.health == .healthy)
        #expect(entry.semanticState == .healthy)
        #expect(!entry.isProblem)

        let explicitLaunchd = LiveDashboardTelemetryReader.loadScheduledPulseSnapshot(
            now: lastRun,
            launchctl: { args in
                .init(arguments: args, terminationStatus: 3, stdout: "", stderr: "", launchError: nil)
            },
            registry: registry,
            fileReader: read,
            homeURL: home
        )
        #expect(explicitLaunchd.jobs.first(where: { $0.id == .dailyLearning })?.health == .expectedOnButIdle)
    }

    @Test("successful jobs older than 48 hours are marked overdue")
    func staleSuccessfulJobsArePartial() {
        let state = ScheduledJobState(
            id: .dailyLearning,
            lastResult: .succeeded,
            lastRunAt: Date(timeIntervalSince1970: 0)
        )
        let now = Date(timeIntervalSince1970: 48 * 3_600 + 1)
        #expect(ScheduledJobFrameworkLogic.semanticState(state: state, launchdStatus: nil, now: now) == .partial)
        #expect(ScheduledJobSemanticState.partial.isProblem)
    }

    @Test("live plists use absolute programs and interpreter ProgramArguments")
    func plistShape() throws {
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        let expected: [(ScheduledPulseJobID, String, String)] = [
            (.myPRSupervisor, "/usr/bin/python3", "/Users/tester/Development/handoff/my-pr-supervisor/precheck.py"),
            (.prAutoReview, "/usr/bin/python3", "/Users/tester/Development/handoff/pr-auto-review/precheck.py"),
            (.aidataDigest, "/bin/bash", "/Users/tester/Development/AIDash/aidata/scripts/aidata_digest_run.sh"),
            (.dailyLearning, "/bin/bash", "/Users/tester/Development/AIDash/aidata/scripts/daily_learning_run.sh"),
            (.linearBotBridge, "/bin/bash", "/Users/tester/Development/AIDash/aidata/scripts/linear_bot_bridge_run.sh"),
            (.teamsDigest, "/bin/bash", "/Users/tester/Development/AIDash/aidata/scripts/teams_digest_run.sh")
        ]
        let wrapper = "/Users/tester/Development/AIDash/scripts/scheduled-job-entrypoint.sh"
        let definitions = ScheduledPulseRegistry.jobs(homeURL: home, fileExists: { _ in true })
        for (id, interpreter, program) in expected {
            let definition = try #require(definitions.first(where: { $0.id == id }))
            let data = try #require(ScheduledPulseLaunchdInstaller.plistData(for: definition, homeURL: home))
            let plist = try #require(PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any])
            #expect(plist["Label"] as? String == definition.launchAgentLabel)
            #expect(plist["Program"] as? String == "/bin/zsh")
            #expect(plist["ProgramArguments"] as? [String] == ["/bin/zsh", wrapper, id.rawValue, interpreter, program])
            if id == .aidataDigest || id == .dailyLearning {
                #expect(plist["StartCalendarInterval"] as? [String: Any] != nil)
                #expect((plist["StartCalendarInterval"] as? [String: Any])?["TimeZone"] == nil)
            } else {
                #expect(plist["StartInterval"] as? Int == (id == .linearBotBridge ? 60 : 300))
            }
        }
    }

    @Test("coalescing entrypoint releases its lock after the child exits")
    func coalescingEntrypointReleasesLock() throws {
        let scriptURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("scripts/scheduled-job-entrypoint.sh")
        let script = try String(contentsOf: scriptURL, encoding: .utf8)
        #expect(script.contains("fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)"))
        #expect(script.contains("exit_code = proc.returncode"))
        #expect(script.contains("os.rmdir(lock_dir)"))
        #expect(!script.contains("exec \"$interpreter\""))

        let tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("aidash-entrypoint-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempHome) }
        try FileManager.default.createDirectory(at: tempHome, withIntermediateDirectories: true)

        let childScriptURL = tempHome.appendingPathComponent("job.py")
        try """
        import json, os, sys, time
        from pathlib import Path
        state_path = Path(os.environ["HOME"]) / "Library/Application Support/AIDash/jobs/my-pr-supervisor/state.json"
        state_path.write_text(json.dumps({
            "id": "my-pr-supervisor",
            "updatedAt": "2026-11-10T12:00:00Z",
            "lastResult": "succeeded",
            "lastRunAt": "2026-11-10T12:00:00Z",
            "summary": "自定义汇总",
            "overviewMd": "子任务自定义详情"
        }, ensure_ascii=False) + "\\n", encoding="utf-8")
        time.sleep(0.5)
        sys.exit(0)
        """.write(to: childScriptURL, atomically: true, encoding: .utf8)

        func makeProcess() -> Process {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
            proc.arguments = [scriptURL.path, "my-pr-supervisor", "/usr/bin/python3", childScriptURL.path]
            var env = ProcessInfo.processInfo.environment
            env["HOME"] = tempHome.path
            proc.environment = env
            return proc
        }

        let jobDir = tempHome.appendingPathComponent("Library/Application Support/AIDash/jobs/my-pr-supervisor", isDirectory: true)
        let lockDirURL = jobDir.appendingPathComponent(".running.lock", isDirectory: true)
        let p1 = makeProcess()
        let p2 = makeProcess()
        try p1.run()
        for _ in 0..<40 where !FileManager.default.fileExists(atPath: lockDirURL.path) {
            Thread.sleep(forTimeInterval: 0.02)
        }
        try p2.run()
        p2.waitUntilExit()
        #expect(p2.terminationStatus == 0)
        #expect(FileManager.default.fileExists(atPath: jobDir.appendingPathComponent(".coalesced").path))

        p1.waitUntilExit()
        #expect(p1.terminationStatus == 0)

        let finalData = try Data(contentsOf: jobDir.appendingPathComponent("state.json"))
        let finalText = try #require(String(data: finalData, encoding: .utf8))
        #expect(finalText.contains("\"lastResult\": \"succeeded\""))
        #expect(finalText.contains("\"summary\": \"自定义汇总\""))
        #expect(!FileManager.default.fileExists(atPath: jobDir.appendingPathComponent(".running.lock").path))

        try """
        import sys
        sys.exit(2)
        """.write(to: childScriptURL, atomically: true, encoding: .utf8)
        let p3 = makeProcess()
        try p3.run()
        p3.waitUntilExit()
        #expect(p3.terminationStatus == 2)

        let failedData = try Data(contentsOf: jobDir.appendingPathComponent("state.json"))
        let failedText = try #require(String(data: failedData, encoding: .utf8))
        #expect(failedText.contains("\"lastResult\": \"failed\""))
        #expect(failedText.contains("\"summary\": \"exit 2\""))

        let snapshot = LiveDashboardTelemetryReader.loadScheduledJobFrameworkSnapshot(
            now: .now,
            homeURL: tempHome
        )
        let entry = try #require(snapshot.entries.first(where: { $0.id == .myPRSupervisor }))
        #expect(entry.state?.lastResult == .failed)
        #expect(entry.state?.lastRunAt != nil)
        #expect(entry.state?.summary == "exit 2")
    }

    @Test("my PR supervisor surfaces signal stages and deferred Sticky TL as a partial exception")
    func myPRSupervisorStagesAndDeliveryState() throws {
        let warningData = Data(#"""
        {
            "id":"my-pr-supervisor",
            "lastResult":"succeeded",
            "summary":"0 awaiting owner (0 PoP · 0 decisions) · 1 pending heal (S1:1 S2:1 S3:1) · Sticky TL deferred",
            "overviewMd":"## Sticky TL & Auto-Heal Queue\n- Sticky TL: my-pr-supervisor-sticky-tl · local_deferred=true",
            "stages":[
                {"id":"pr_scan","title":"① PR 巡检","status":"passed","exitCode":0},
                {"id":"policy_reconcile","title":"② 门禁对账","status":"warning","exitCode":0},
                {"id":"comment_scan","title":"③ 评论扫描","status":"warning","exitCode":0},
                {"id":"todo_create","title":"④ 待办生成","status":"passed","exitCode":0},
                {"id":"receipt_archive","title":"⑤ 回执归档","status":"warning","exitCode":75}
            ]
        }
        """#.replacingOccurrences(of: "            ", with: "").data(using: .utf8)!)
        let warningSnapshot = LiveDashboardTelemetryReader.loadScheduledJobFrameworkSnapshot(
            fileReader: { url in
                url.lastPathComponent == "state.json" && url.path.contains("my-pr-supervisor") ? warningData : nil
            },
            homeURL: URL(fileURLWithPath: "/Users/tester")
        )
        let warningEntry = try #require(warningSnapshot.entries.first(where: { $0.id == .myPRSupervisor }))
        #expect(ScheduledPulseStageCatalog.stages(for: warningEntry).map(\.id) == ["pr_scan", "policy_reconcile", "comment_scan", "todo_create", "receipt_archive"])
        #expect(warningEntry.semanticState == .partial)
        #expect(warningEntry.isProblem)
        #expect(warningEntry.state?.overviewMd?.contains("## Sticky TL & Auto-Heal Queue") == true)
        #expect(ScheduledPulsePageView.categorizedCompartments(from: warningSnapshot.entries).first?.entries.contains(where: { $0.id == .myPRSupervisor }) == true)

        let healthyData = Data(#"""
        {
            "id":"my-pr-supervisor",
            "lastResult":"succeeded",
            "stages":[
                {"id":"pr_scan","title":"① PR 巡检","status":"passed","exitCode":0},
                {"id":"policy_reconcile","title":"② 门禁对账","status":"passed","exitCode":0},
                {"id":"comment_scan","title":"③ 评论扫描","status":"passed","exitCode":0},
                {"id":"todo_create","title":"④ 待办生成","status":"passed","exitCode":0},
                {"id":"receipt_archive","title":"⑤ 回执归档","status":"passed","exitCode":0}
            ]
        }
        """#.replacingOccurrences(of: "            ", with: "").data(using: .utf8)!)
        let healthySnapshot = LiveDashboardTelemetryReader.loadScheduledJobFrameworkSnapshot(
            fileReader: { url in
                url.lastPathComponent == "state.json" && url.path.contains("my-pr-supervisor") ? healthyData : nil
            },
            homeURL: URL(fileURLWithPath: "/Users/tester")
        )
        let healthyEntry = try #require(healthySnapshot.entries.first(where: { $0.id == .myPRSupervisor }))
        #expect(healthyEntry.semanticState == .healthy)
        #expect(!healthyEntry.isProblem)
    }

    @Test("scheduled entrypoint enables Sticky TL host mounting by default")
    func scheduledEntrypointDefaultsStickyTLHost() throws {
        let scriptURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("scripts/scheduled-job-entrypoint.sh")
        let script = try String(contentsOf: scriptURL, encoding: .utf8)
        #expect(script.contains("HERDR_AUTO_CREATE_STICKY_TL"))
        #expect(script.contains("HERDR_HOST_WORKSPACE"))
        #expect(script.contains("\"w55\""))
    }

    @Test("acknowledging an action in one job does not hide a same-id action in another job")
    func acknowledgementIsScopedByJobIDAndActionID() {
        let store = DashboardWorkspaceStore(snapshot: Self.menuSnapshot())
        let action1 = ScheduledJobAction(
            id: "shared-id",
            jobID: .myPRSupervisor,
            title: "My PR Action",
            descriptionMd: "Action 1",
            controls: []
        )
        let action2 = ScheduledJobAction(
            id: "shared-id",
            jobID: .prAutoReview,
            title: "Watched PR Action",
            descriptionMd: "Action 2",
            controls: []
        )
        store.updateScheduledJobFrameworkSnapshot(
            ScheduledJobFrameworkSnapshot(
                capturedAt: .now,
                entries: [
                    ScheduledJobFrameworkEntry(definition: fixtureJobs[0], state: nil, actions: [action1]),
                    ScheduledJobFrameworkEntry(definition: fixtureJobs[1], state: nil, actions: [action2])
                ]
            )
        )
        store.acknowledgeScheduledAction(action1, responses: [])
        #expect(store.scheduledJobFrameworkSnapshot.unacknowledgedActions.map(\.jobID) == [.prAutoReview])
    }

    @Test("singleSelect control resolves to first option when user has not explicitly mutated values")
    func singleSelectResolvesDefaultFirstOption() {
        let action = ScheduledJobAction(
            id: "act-select",
            jobID: .prAutoReview,
            title: "Choose strategy",
            descriptionMd: "Select an action",
            controls: [
                ScheduledJobActionControl(
                    id: "strategy",
                    kind: .singleSelect,
                    title: "Strategy",
                    options: ["Re-run CI", "Skip", "Escalate"]
                ),
                ScheduledJobActionControl(
                    id: "confirm",
                    kind: .confirm,
                    title: "Confirm"
                )
            ]
        )
        let defaultResponses = action.resolvedResponses(values: [:], selectedValues: [:])
        #expect(defaultResponses == [
            ScheduledJobActionResponse(controlID: "strategy", value: "Re-run CI"),
            ScheduledJobActionResponse(controlID: "confirm", value: "确认")
        ])

        let explicitResponses = action.resolvedResponses(values: ["strategy": "Escalate"], selectedValues: [:])
        #expect(explicitResponses.first?.value == "Escalate")
    }

    @Test("owned start and stop use exact labels and never remove the plist")
    func startStopLabels() throws {
        let job = try #require(ScheduledPulseRegistry.jobs(homeURL: URL(fileURLWithPath: "/Users/tester"), fileExists: { _ in true }).first(where: { $0.id == .myPRSupervisor }))
        var calls: [[String]] = []
        var removed = false
        let installer = ScheduledPulseLaunchdInstaller(
            registry: [job],
            plistURL: { _ in URL(fileURLWithPath: "/owned.plist") },
            installedPlist: { _ in Data() },
            createDirectory: { _ in },
            writePlist: { _, _ in },
            launchctl: { args in
                calls.append(args)
                if args.first == "bootout" { removed = true }
                return .init(arguments: args, terminationStatus: 0, stdout: "", stderr: "", launchError: nil)
            },
            currentTimeZoneIdentifier: { "Asia/Shanghai" }
        )
        #expect(installer.start(jobID: job.id).isHealthy)
        #expect(installer.stop(jobID: job.id).isHealthy)
        #expect(calls == [
            ["bootstrap", "gui/\(getuid())", "/owned.plist"],
            ["bootout", "gui/\(getuid())/\(job.launchAgentLabel)"]
        ])
        #expect(removed)
    }

    @Test("state and action files drive ordering, empty state, and controls")
    func dynamicStateAndActions() throws {
        let now = Date(timeIntervalSince1970: 1_000)
        let stateData = Data("""
        {"id":"pr-auto-review","updatedAt":"1970-01-01T00:16:40Z","lastResult":"failed","lastRunAt":"1970-01-01T00:16:30Z","summary":"失败","overviewMd":"失败详情"}
        """.utf8)
        let actionData = Data("""
        {"id":"a1","jobID":"pr-auto-review","title":"确认修复","descriptionMd":"请选择处理方式","controls":[{"id":"confirm","kind":"confirm","title":"确认"},{"id":"text","kind":"textInput","title":"备注","maxLength":120}]}
        """.utf8)
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        let reader = LiveDashboardTelemetryReader.loadScheduledJobFrameworkSnapshot(
            now: now,
            fileReader: { url in
                if url.lastPathComponent == "state.json" { return stateData }
                if url.lastPathComponent == "actions.jsonl" && url.path.contains("pr-auto-review") { return actionData }
                return nil
            },
            homeURL: home
        )
        #expect(reader.entries.count == 6)
        #expect(reader.overviewEntries.first?.id == ScheduledPulseJobID.prAutoReview)
        #expect(reader.overviewEntries.count == 6)
        #expect(reader.entries.first(where: { $0.id == .prAutoReview })?.semanticState == .failed)
        #expect(reader.unacknowledgedActions.count == 1)
        let control = try #require(reader.unacknowledgedActions.first?.controls.last)
        #expect(control.effectiveMaxLength == 80)
        #expect(ScheduledJobActionResponse(controlID: "text", value: String(repeating: "x", count: 100)).value.count == 80)
        #expect(ScheduledJobFrameworkLogic.unacknowledgedActions(from: reader, acknowledgedIDs: ["pr-auto-review:a1"]).isEmpty)
        let reloaded = LiveDashboardTelemetryReader.loadScheduledJobFrameworkSnapshot(
            now: now,
            fileReader: { url in
                if url.lastPathComponent == "state.json" { return stateData }
                if url.lastPathComponent == "actions.jsonl" && url.path.contains("pr-auto-review") { return actionData }
                return nil
            },
            homeURL: home,
            acknowledgedActionIDs: ["pr-auto-review:a1"]
        )
        #expect(reloaded.unacknowledgedActions.isEmpty)

        let empty = LiveDashboardTelemetryReader.loadScheduledJobFrameworkSnapshot(
            now: now,
            fileReader: { _ in nil },
            homeURL: home
        )
        #expect(empty.allHaveNoState)
        #expect(empty.overviewEntries.count == ScheduledPulseRegistry.jobs.count)
        #expect(empty.overviewEntries.allSatisfy { $0.semanticState == .noState })
    }

    @Test("scheduled pulse need-actions loader accepts actionable v2 aliases")
    func scheduledPulseV2Actions() throws {
        let data = Data(#"{"id":"D617","jobId":"my-pr-supervisor","title":"Choose landing","description":"Pick a path","controls":[{"id":"decision","kind":"singleSelect","label":"Choose","options":["Approve","Dismiss"]}]}"#.utf8)
        let snapshot = LiveDashboardTelemetryReader.loadScheduledJobFrameworkSnapshot(
            fileReader: { url in
                url.lastPathComponent == "actions.jsonl" && url.path.contains("my-pr-supervisor") ? data : nil
            },
            homeURL: URL(fileURLWithPath: "/Users/tester")
        )
        let entry = try #require(snapshot.entries.first(where: { $0.id == .myPRSupervisor }))
        #expect(entry.actions.first?.id == "D617")
        #expect(entry.actions.first?.controls.first?.title == "Choose")
    }

    @Test("acknowledged actions disappear before the initial main-window render")
    func initialAcknowledgementFiltering() {
        let store = DashboardWorkspaceStore(snapshot: Self.menuSnapshot())
        let action = ScheduledJobAction(
            id: "initial-action",
            jobID: .myPRSupervisor,
            title: "确认",
            descriptionMd: "确认",
            controls: []
        )
        let definition = fixtureJobs[0]
        store.updateScheduledJobFrameworkSnapshot(
            ScheduledJobFrameworkSnapshot(
                capturedAt: .now,
                entries: [ScheduledJobFrameworkEntry(definition: definition, state: nil, actions: [action])]
            )
        )
        store.acknowledgedScheduledActionIDs = ["my-pr-supervisor:initial-action"]
        #expect(store.scheduledJobFrameworkSnapshot.unacknowledgedActions.isEmpty)
    }

    @Test("Run Now uses fixed argv, drains large output, and refreshes after completion")
    func runNowUsesFixedArgvAndCompletes() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("tk3-run-now-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let script = home.appendingPathComponent("fake-entrypoint.sh")
        let argvFile = home.appendingPathComponent("argv.txt")
        try """
        printf '%s\\n' "$@" > "$HOME/argv.txt"
        yes O | head -c 200000 >/dev/stdout
        yes E | head -c 200000 >/dev/stderr
        """.write(to: script, atomically: true, encoding: .utf8)
        let completed = AsyncGate()
        let store = DashboardWorkspaceStore(
            snapshot: Self.menuSnapshot(),
            cliEntries: [],
            rankingRows: [],
            scheduledJobExecution: { id in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/bash")
                process.arguments = [script.path, id.rawValue, "/bin/bash", "/tmp/fixed-program.sh"]
                process.environment = ["HOME": home.path]
                process.standardOutput = try? FileHandle(forWritingTo: URL(fileURLWithPath: "/dev/null"))
                process.standardError = try? FileHandle(forWritingTo: URL(fileURLWithPath: "/dev/null"))
                do {
                    try process.run()
                    process.waitUntilExit()
                    await completed.open()
                    return process.terminationStatus == 0
                } catch {
                    await completed.open()
                    return false
                }
            }
        )
        store.runScheduledJobNow(.aidataDigest)
        await completed.wait()
        for _ in 0..<20 where store.runningJobIDs.contains(.aidataDigest) { await Task.yield() }
        let argv = try String(contentsOf: argvFile, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(argv == ["aidata-digest", "/bin/bash", "/tmp/fixed-program.sh"])
        #expect(!store.runningJobIDs.contains(.aidataDigest))
    }

    @Test("same-id fires coalesce without queueing")
    func coalescesSameID() async {
        let coordinator = ScheduledJobRunCoordinator()
        let gate = AsyncGate()
        let entered = AsyncGate()
        let first = Task { await coordinator.fire(id: .myPRSupervisor) { await entered.open(); await gate.wait() } }
        await entered.wait()
        let second = await coordinator.fire(id: .myPRSupervisor) {}
        #expect(second == .coalesced)
        await gate.open()
        #expect(await first.value == .started)
    }

    @Test("populated menubar omits no-state rows from the active job list")
    func populatedMenubarCollapsesNoStateRows() {
        let snapshot = ScheduledJobFrameworkSnapshot(
            capturedAt: .now,
            entries: [
                ScheduledJobFrameworkEntry(
                    definition: fixtureJobs[0],
                    state: nil
                ),
                ScheduledJobFrameworkEntry(
                    definition: fixtureJobs[1],
                    state: ScheduledJobState(id: fixtureJobs[1].id, lastResult: .succeeded)
                )
            ]
        )
        #expect(snapshot.entries.filter { $0.semanticState != .noState }.count == 1)
        #expect(snapshot.entries.filter { $0.semanticState == .noState }.count == 1)
        _ = MenuBarStatusView(
            state: .populated(Self.menuSnapshot()),
            scheduledJobFrameworkSnapshot: snapshot
        ).body
    }

    @Test("populated menubar renders one result row per registered job and routes failures")
    func populatedMenubarRouting() {
        var opens = 0
        let snapshot = ScheduledJobFrameworkSnapshot(
            capturedAt: .now,
            entries: fixtureJobs.map {
                ScheduledJobFrameworkEntry(
                    definition: $0,
                    state: ScheduledJobState(id: $0.id, lastResult: $0.id == .prAutoReview ? .failed : .succeeded)
                )
            }
        )
        let view = MenuBarStatusView(
            state: .populated(Self.menuSnapshot()),
            onOpenScheduledPulse: { opens += 1 },
            scheduledJobFrameworkSnapshot: snapshot
        )
        _ = view.body
        #expect(ScheduledJobFrameworkLogic.successStripText(for: snapshot).contains("特定人 PR 失败"))
        #expect(snapshot.entries.count == 6)
        view.onOpenScheduledPulse()
        #expect(opens == 1)
    }

    @Test("launchd print parsing keeps loaded, PID, exit, run, and tick telemetry")
    func launchdTelemetryParsing() throws {
        let output = """
        state = running
        pid = 4321
        last exit code = 0
        last exit time = 2026-11-12T05:30:00Z
        last tick = 2026-11-12T05:31:00Z
        """
        let snapshot = LiveDashboardTelemetryReader.loadScheduledPulseSnapshot(
            now: Date(timeIntervalSince1970: 1_000),
            launchctl: { args in
                .init(arguments: args, terminationStatus: 0, stdout: output, stderr: "", launchError: nil)
            },
            registry: ScheduledPulseRegistry.jobs(homeURL: URL(fileURLWithPath: "/tmp/tk3-launchd"), fileExists: { _ in true })
        )
        let status = try #require(snapshot.jobs.first)
        #expect(status.isLoaded)
        #expect(status.runningPID == 4321)
        #expect(status.lastExitCode == 0)
        #expect(status.lastRun != nil)
        #expect(status.lastTick != nil)
    }

    @Test("framework loader fuses state result with launchd exit semantics")
    func frameworkStateFusion() throws {
        let now = Date(timeIntervalSince1970: 1_000)
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        let succeeded = Data("{\"id\":\"my-pr-supervisor\",\"lastResult\":\"succeeded\",\"lastRunAt\":\"1970-01-01T00:16:00Z\"}".utf8)
        let coalesced = Data("{\"id\":\"pr-auto-review\",\"lastResult\":\"coalesced\"}".utf8)
        let snapshot = LiveDashboardTelemetryReader.loadScheduledJobFrameworkSnapshot(
            now: now,
            fileReader: { url in
                switch url.lastPathComponent {
                case "state.json" where url.path.contains("my-pr-supervisor"): return succeeded
                case "state.json" where url.path.contains("pr-auto-review"): return coalesced
                default: return nil
                }
            },
            homeURL: home,
            launchctl: { args in
                let label = args.last ?? ""
                let output = label.contains("my-pr-supervisor")
                    ? "state = running\npid = 12\nlast exit code = 7\nlast exit time = 1970-01-01T00:15:00Z"
                    : "state = running\nlast exit code = 0"
                return .init(arguments: args, terminationStatus: 0, stdout: output, stderr: "", launchError: nil)
            },
            registry: ScheduledPulseRegistry.jobs(homeURL: home, fileExists: { _ in true })
        )
        let partial = try #require(snapshot.entries.first(where: { $0.id == .myPRSupervisor }))
        let skipped = try #require(snapshot.entries.first(where: { $0.id == .prAutoReview }))
        let noState = try #require(snapshot.entries.first(where: { $0.id == .aidataDigest }))
        #expect(partial.semanticState == .partial)
        #expect(partial.statusText.contains("exit 7"))
        #expect(skipped.semanticState == .coalesced)
        #expect(!skipped.isProblem)
        #expect(noState.semanticState == .noState)
        #expect(!noState.isProblem)
        let failedLaunchd = ScheduledJobStatus(
            definition: noState.definition,
            health: .critical,
            lastExitCode: nil
        )
        let failedWithoutState = ScheduledJobFrameworkEntry(
            definition: noState.definition,
            state: nil,
            launchdStatus: failedLaunchd
        )
        #expect(failedWithoutState.semanticState == .failed)
        #expect(failedWithoutState.isProblem)
    }

    @Test("categorized compartments separate exceptions, daily and interval jobs")
    func categorizedCompartments() {
        let definitions = ScheduledPulseRegistry.jobs(homeURL: URL(fileURLWithPath: "/tmp/tk3-compartments"), fileExists: { _ in true })
        let entries = definitions.map { definition in
            ScheduledJobFrameworkEntry(
                definition: definition,
                state: definition.id == .prAutoReview ? .init(id: definition.id, lastResult: .failed) : .init(id: definition.id, lastResult: .succeeded)
            )
        }
        let compartments = ScheduledPulsePageView.categorizedCompartments(from: entries)
        #expect(compartments.map(\.id) == ["exceptions", "daily", "interval"])
        #expect(compartments[0].entries.map(\.id) == [.prAutoReview])
        #expect(Set(compartments[1].entries.map(\.id)) == [.aidataDigest, .dailyLearning])
        #expect(Set(compartments[2].entries.map(\.id)) == [.myPRSupervisor, .linearBotBridge, .teamsDigest])
    }

    @Test("overview parser prioritizes failures and keeps relative time compact")
    func overviewParsingAndRelativeTime() throws {
        let markdown = """
        ## Watched PRs
        - SUCCESS · one
        - FAILURE · two
        - PENDING · three
        - SUCCESS · four
        - SUCCESS · five
        - SUCCESS · six
        - SUCCESS · seven
        - SUCCESS · eight
        - SUCCESS · nine
        """
        let section = try #require(ScheduledJobFrameworkLogic.parseOverview(markdown).first)
        let split = ScheduledJobFrameworkLogic.prioritizedBullets(for: section)
        #expect(Array(split.visible.prefix(2)) == ["FAILURE · two", "PENDING · three"])
        #expect(split.collapsed.count == 7)
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(ScheduledJobTimeFormatting.relativeText(from: now.addingTimeInterval(-120), now: now)?.hasPrefix("2m ago") == true)
    }

    private static func menuSnapshot() -> MenuBarSystemSnapshot {
        MenuBarSystemSnapshot(
            capturedAt: .now,
            machine: MachineStatusSnapshot(totalCores: 1, performanceCores: 1, efficiencyCores: 0, powerSummary: "AC"),
            cpu: CPUStatusSnapshot(usage: 0, user: 0, system: 0, idle: 1, coreCount: 1, loadOneMinute: 0, loadFiveMinutes: 0, loadFifteenMinutes: 0, gpu: GPUStatusSnapshot(deviceUtilization: 0), topProcessName: "", topProcessValueText: ""),
            memory: MemoryStatusSnapshot(usedBytes: 0, totalBytes: 1, freeBytes: 1, wiredBytes: 0, compressedBytes: 0, pressure: .normal, topProcessName: "", topProcessValueText: ""),
            storage: StorageStatusSnapshot(systemVolume: StorageVolumeSnapshot(id: "root", name: "Root", mountPoint: "/", isMounted: true, isExternalSSD: false, usedBytes: 0, availableBytes: 1, totalBytes: 1), ssdVolume: StorageVolumeSnapshot(id: "ssd", name: "SSD", mountPoint: "/Volumes/SSD", isMounted: false, isExternalSSD: true, usedBytes: 0, availableBytes: 0, totalBytes: 0)),
            tokenUsage: CLITokenUsageSnapshot(items: []),
            attention: AttentionStatusSnapshot(needsPersonCount: 0, items: [])
        )
    }
}

private actor AsyncGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var isOpen = false

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func open() {
        isOpen = true
        continuation?.resume()
        continuation = nil
    }
}
#endif
