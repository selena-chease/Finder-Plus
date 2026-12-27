import Foundation
import AppKit

struct GitInfo {
    let branch: String
    let changes: Int
}

enum Shell {
    /// Runs a tool and returns its standard output. The process is terminated
    /// after `timeout` seconds so a stuck tool can't block its caller forever.
    /// With `requireSuccess` false, output is returned even on a non-zero exit.
    static func run(_ launchPath: String, _ arguments: [String],
                    timeout: TimeInterval = 120, requireSuccess: Bool = true) -> String? {
        guard FileManager.default.isExecutableFile(atPath: launchPath) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()
        guard !requireSuccess || process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum GitStatus {
    static func localBranch(for dir: URL) -> String? {
        let gitDir = dir.appendingPathComponent(".git")
        guard let rv = try? gitDir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              rv.isDirectory == true, rv.isSymbolicLink != true else { return nil }
        let fd = open(gitDir.appendingPathComponent("HEAD").path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size > 0, st.st_size <= 4096,
              let data = try? handle.read(upToCount: 4096),
              let head = String(data: data, encoding: .utf8),
              head.hasPrefix("ref: refs/heads/") else { return nil }
        return String(head.dropFirst("ref: refs/heads/".count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // An approval is scoped to the exact directory the user confirmed.
    static func info(for dir: URL, approvedDirectory: URL?) async -> GitInfo? {
        guard let approvedDirectory, approvedDirectory.isFileURL, dir.isFileURL,
              approvedDirectory.standardizedFileURL == dir.standardizedFileURL else { return nil }
        return await Task.detached(priority: .utility) { () -> GitInfo? in
            let options = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-C", dir.path]
            guard let branchRaw = Shell.run("/usr/bin/git", options + ["rev-parse", "--abbrev-ref", "HEAD"]) else {
                return nil
            }
            let branch = branchRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !branch.isEmpty else { return nil }
            guard let status = Shell.run("/usr/bin/git", options + ["status", "--porcelain", "--ignore-submodules=all"]) else { return nil }
            let changes = status.split(separator: "\n").count
            return GitInfo(branch: branch, changes: changes)
        }.value
    }
}

/// Decoded images for views that show a file from disk. A view body must not
/// decode the file on every render; a changed file gets a new cache entry.
enum ImageFileCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 96
        return cache
    }()

    static func image(atPath path: String) -> NSImage? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        let key = "\(path)|\(info.st_mtimespec.tv_sec)|\(info.st_size)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}
