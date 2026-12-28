import Foundation

/// Reports every failure instead of stopping at the first one.
enum Unit {
    nonisolated(unsafe) static var failures = 0

    static func check(_ id: String, _ condition: @autoclosure () throws -> Bool, _ got: @autoclosure () -> Any = "") {
        if (try? condition()) == true { print("PASS \(id)") }
        else { failures += 1; print("FAIL \(id) got: \(got())") }
    }

    /// A confirmed bug: reported, but it doesn't fail the run. Says so once it is fixed.
    static func known(_ id: String, _ bug: String, _ condition: @autoclosure () throws -> Bool) {
        print((try? condition()) == true ? "FIXED \(id) \(bug): change known() to check()" : "KNOWN \(id) \(bug)")
    }

    static func error(_ body: () throws -> Void) -> Error? {
        do { try body(); return nil } catch { return error }
    }

    /// Waits for work that finishes in the background.
    @MainActor static func settle(_ seconds: Double = 8, _ done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if done() { return true }; try? await Task.sleep(nanoseconds: 20_000_000) }
        return done()
    }

    static func scratch(_ label: String) throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        // A crash must not swallow the lines printed before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        precondition(ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil, "Run through Scripts/test_unit.sh")
        let url = home.appendingPathComponent("\(label)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func finish() -> Never {
        print("DONE \(failures) failure(s)")
        exit(failures == 0 ? 0 : 1)
    }
}
