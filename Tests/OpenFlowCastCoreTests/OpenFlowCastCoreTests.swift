import XCTest
@testable import OpenFlowCastCore

final class OpenFlowCastCoreTests: XCTestCase {
    func testPreferencesPersistRoundtrip() {
        let suite = "OpenFlowCastCoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let store = PreferencesStore(defaults: defaults)
        var prefs = AppPreferences()
        prefs.ffmpegPath = "/opt/homebrew/bin/ffmpeg"
        prefs.preferredLocalPort = 9000
        store.save(prefs)

        XCTAssertEqual(store.load(), prefs)
    }

    func testErrorPresenterMapsDependencyCategory() {
        let presenter = ErrorPresenter()
        let mapped = presenter.present(AppError(category: .dependency, technicalMessage: "ffmpeg missing"))

        XCTAssertEqual(mapped.title, "Missing Dependency")
    }

    func testRecentFilesDeduplicatesAndKeepsOrder() {
        let suite = "OpenFlowCastCoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let store = RecentFilesStore(defaults: defaults, maxEntries: 3)
        store.add("/tmp/a.mp4")
        store.add("/tmp/b.mp4")
        store.add("/tmp/a.mp4")

        XCTAssertEqual(store.list(), ["/tmp/a.mp4", "/tmp/b.mp4"])
    }

    func testSessionRestorationRoundtrip() {
        let suite = "OpenFlowCastCoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let service = SessionRestorationService(defaults: defaults)
        let state = RestorableSessionState(lastMediaPath: "/tmp/video.mkv", lastDeviceID: "living-room", wasPlaying: true)
        service.save(state: state)

        XCTAssertEqual(service.restore(), state)
    }

    func testCleanupTerminatesProcessesAndRemovesTempDirectory() throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("OpenFlowCastTests-\(UUID().uuidString)", isDirectory: true)
        let processSupervisor = ProcessSupervisor()
        _ = try processSupervisor.launch(executablePath: "/bin/sleep", arguments: ["5"])

        let tempManager = TemporaryFilesManager(rootDirectory: tempRoot)
        _ = try tempManager.createTemporaryFile(named: "segment.tmp")
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempRoot.path))

        let cleanup = ResourceCleanupService(processSupervisor: processSupervisor, temporaryFilesManager: tempManager)
        cleanup.runGlobalCleanup()

        XCTAssertFalse(FileManager.default.fileExists(atPath: tempRoot.path))
    }
}
