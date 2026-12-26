import Foundation

struct GitInfo {
    let branch: String
    let changes: Int
}

enum Shell {
    static func run(_ launchPath: String, _ arguments: [String]) -> String? {
        guard FileManager.default.isExecutableFile(atPath: launchPath) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum GitStatus {
    static func info(for dir: URL) async -> GitInfo? {
        await Task.detached(priority: .utility) {
            guard let branchRaw = Shell.run("/usr/bin/git", ["-C", dir.path, "rev-parse", "--abbrev-ref", "HEAD"]) else {
                return nil
            }
            let branch = branchRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !branch.isEmpty else { return nil }
            let status = Shell.run("/usr/bin/git", ["-C", dir.path, "status", "--porcelain"]) ?? ""
            let changes = status.split(separator: "\n").count
            return GitInfo(branch: branch, changes: changes)
        }.value
    }
}
