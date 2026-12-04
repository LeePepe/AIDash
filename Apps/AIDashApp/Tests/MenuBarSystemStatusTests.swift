#if os(macOS)
import Foundation
import SQLite3
import Testing
#if AIDASHAPP_LOGIC_TESTS
@testable import AIDashAppLogic
#else
@testable import AIDashApp
#endif

@Suite("Menu bar hardware snapshots")
struct MenuBarSystemStatusTests {
    @Test("new hardware fields preserve default initializer compatibility")
    func defaultsRemainStable() {
        let machine = MachineStatusSnapshot()
        let cpu = CPUStatusSnapshot(
            usage: 0,
            user: 0,
            system: 0,
            idle: 1,
            coreCount: 1,
            loadOneMinute: 0,
            loadFiveMinutes: 0,
            loadFifteenMinutes: 0
        )
        let memory = MemoryStatusSnapshot(
            usedBytes: 0,
            totalBytes: 1,
            freeBytes: 1,
            wiredBytes: 0,
            compressedBytes: 0,
            pressure: .normal
        )
        #expect(machine.efficiencyCores == 0)
        #expect(machine.powerSummary == nil)
        #expect(cpu.gpu == GPUStatusSnapshot())
        #expect(cpu.topProcessName == nil)
        #expect(memory.topProcessName == nil)
    }

    @Test("provider reads merged device token rows from the warehouse")
    @MainActor
    func providerReadsDeviceTokenWarehouse() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("aidash-menubar-device-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let warehouse = tempDir.appendingPathComponent("warehouse.db")
        var db: OpaquePointer?
        #expect(sqlite3_open(warehouse.path, &db) == SQLITE_OK)
        guard let db else { return }
        let sql = """
        CREATE TABLE fact_device_token_daily (device_id TEXT, input_tokens INTEGER, output_tokens INTEGER, cache_read INTEGER, cache_write INTEGER, invocations INTEGER, cli TEXT);
        INSERT INTO fact_device_token_daily VALUES ('local',100,50,20,5,2,'codex-tui');
        INSERT INTO fact_device_token_daily VALUES ('remote',300,50,0,10,3,'codex-tui');
        INSERT INTO fact_device_token_daily VALUES ('__all__',400,100,20,15,5,'codex-tui');
        """
        #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        let provider = LiveMenuBarSystemStatusProvider(tokenDatabasePaths: CLITokenDatabasePaths(codex: [warehouse]))
        let usage = provider.captureTokenStatus().usage
        let codex = try #require(usage.items.first(where: { $0.cli == .codex }))
        #expect(codex.inputTokens == 400)
        #expect(codex.outputTokens == 100)
        #expect(codex.cacheTokens == 35)
        #expect(codex.interactionCount == 5)
    }

    @Test("provider exposes hardware fields without requiring live home data")
    @MainActor
    func providerSnapshotMaterializes() {
        let provider = LiveMenuBarSystemStatusProvider(
            tokenDatabasePaths: CLITokenDatabasePaths(),
            ssdMountPath: "/"
        )
        let snapshot = provider.captureComputerStatus()
        #expect(snapshot.cpu.gpu.deviceUtilization >= 0)
        #expect(snapshot.cpu.gpu.deviceUtilization <= 1)
        #expect(snapshot.machine.efficiencyCores >= 0)
    }

    @Test("gateway probing ignores static config and database files when ports and processes are down")
    @MainActor
    func gatewayProbingRequiresLivePortOrProcess() throws {
        let tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("aidash-menubar-gateway-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempHome) }

        let magpieConfig = tempHome.appendingPathComponent(".config/magpie", isDirectory: true)
        let ravenClean = tempHome.appendingPathComponent("Library/Application Support/raven/clean", isDirectory: true)
        let aidataClean = tempHome.appendingPathComponent("Development/AIDash/aidata/L2_normalize/clean", isDirectory: true)
        let falconDir = tempHome.appendingPathComponent("Library/Application Support/Falcon", isDirectory: true)
        for directory in [magpieConfig, ravenClean, aidataClean, falconDir] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        try Data("{\"upstream\":\"raven\"}".utf8).write(to: magpieConfig.appendingPathComponent("served.json"))
        try Data("{\"weekly_remaining_pct\":80}".utf8).write(to: magpieConfig.appendingPathComponent("quotas.json"))
        try Data().write(to: tempHome.appendingPathComponent("Library/Application Support/raven/raven.db"))
        try Data().write(to: ravenClean.appendingPathComponent("raven.db"))
        try Data().write(to: aidataClean.appendingPathComponent("raven.db"))
        try Data().write(to: falconDir.appendingPathComponent("instance.lock"))
        let falconDB = falconDir.appendingPathComponent("falcon.sqlite")
        try Data().write(to: falconDB)

        let provider = LiveMenuBarSystemStatusProvider(tokenDatabasePaths: CLITokenDatabasePaths())

        let allDown = provider.captureGatewayStatus(
            falconDatabaseURL: falconDB,
            isPortOpen: { _ in false },
            isProcessRunning: { _ in false }
        )
        #expect(!allDown.magpieUp)
        #expect(!allDown.ravenUp)
        #expect(!allDown.falconUp)

        let byPort = provider.captureGatewayStatus(
            falconDatabaseURL: falconDB,
            isPortOpen: { $0 == 3425 || $0 == 7024 },
            isProcessRunning: { _ in false }
        )
        #expect(byPort.magpieUp)
        #expect(byPort.ravenUp)
        #expect(!byPort.falconUp)

        let byProcess = provider.captureGatewayStatus(
            falconDatabaseURL: falconDB,
            isPortOpen: { _ in false },
            isProcessRunning: { $0 == "raven" || $0 == "Falcon" }
        )
        #expect(!byProcess.magpieUp)
        #expect(byProcess.ravenUp)
        #expect(byProcess.falconUp)
    }

    @Test("Falcon 24h request count uses Unix epoch timestamps without CoreData 2001 offset")
    @MainActor
    func falcon24hQueryCountsUnixEpochTimestampsOnly() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("aidash-menubar-falcon-epoch-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let falconDB = tempDir.appendingPathComponent("falcon.sqlite")
        var db: OpaquePointer?
        #expect(sqlite3_open(falconDB.path, &db) == SQLITE_OK)
        guard let db else { return }

        let nowUnix = Int64(Date().timeIntervalSince1970)
        let recentUnixA = nowUnix - 1_800
        let recentUnixB = nowUnix - 82_800
        let staleUnix = nowUnix - 90_000
        let coreData2001Timestamp = nowUnix - 978_307_200 - 600

        let sql = """
        CREATE TABLE requests (
            id TEXT PRIMARY KEY,
            received_at REAL NOT NULL,
            summary_json TEXT,
            review_state TEXT
        );
        INSERT INTO requests VALUES ('recent-a', \(recentUnixA), '{"starredAt": 1}', 'starred');
        INSERT INTO requests VALUES ('recent-b', \(recentUnixB), NULL, 'unreviewed');
        INSERT INTO requests VALUES ('stale-unix', \(staleUnix), NULL, 'unreviewed');
        INSERT INTO requests VALUES ('coredata-offset', \(coreData2001Timestamp), NULL, 'unreviewed');
        """
        #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)

        let provider = LiveMenuBarSystemStatusProvider(tokenDatabasePaths: CLITokenDatabasePaths())
        let snapshot = provider.captureGatewayStatus(
            falconDatabaseURL: falconDB,
            isPortOpen: { $0 == 19823 },
            isProcessRunning: { _ in false }
        )
        #expect(snapshot.falconUp)
        #expect(snapshot.jevRequests24h == 2)
        #expect(snapshot.jevStarredCount == 1)
    }
}
#endif
