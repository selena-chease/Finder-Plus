import AppKit

/// Opening a shell script runs it in a terminal window, the way Finder treats
/// `.command` files, or shows it in the editor, as chosen in Settings.
enum ScriptRunner {
    static let extensions: Set<String> = ["sh", "bash", "zsh", "command"]

    /// The terminal chosen in Settings; kept here so every "open" path can reach it.
    @MainActor static var preferredTerminal: String?
    /// Whether opening a script runs it; if not, it opens in the editor.
    @MainActor static var runsOnOpen = true
    /// The app scripts are edited in, set by the store.
    @MainActor static var editor: () -> URL? = { nil }

    /// Terminals known to run a `.command` file handed to them.
    private static let capableTerminals: [String: String] = [
        "Terminal": "com.apple.Terminal",
        "iTerm": "com.googlecode.iterm2",
        "Ghostty": "com.mitchellh.ghostty",
    ]

    static func isScript(_ url: URL) -> Bool {
        url.isFileURL && extensions.contains(url.pathExtension.lowercased())
    }

    static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The interpreter named on the script's `#!` line, if it has one.
    static func shebang(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 256),
              let line = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).first,
              line.hasPrefix("#!") else { return nil }
        let command = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
        // Only a plain interpreter path with plain arguments is passed on.
        let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "/ ._-+"))
        guard command.hasPrefix("/"), command.unicodeScalars.allSatisfy(plain.contains) else { return nil }
        return command
    }

    /// The command line that runs the script: itself when it is executable,
    /// otherwise through its `#!` interpreter, otherwise by its extension.
    static func commandLine(for url: URL, executable: Bool, shebang: String?) -> String {
        if executable { return quoted(url.path) }
        if let shebang { return "\(shebang) \(quoted(url.path))" }
        switch url.pathExtension.lowercased() {
        case "bash": return "/bin/bash \(quoted(url.path))"
        case "zsh", "command": return "/bin/zsh \(quoted(url.path))"
        default: return "/bin/sh \(quoted(url.path))"
        }
    }

    /// A throwaway `.command` file: it removes itself, moves to the script's
    /// folder and runs the script there.
    static func launcherText(for url: URL, executable: Bool, shebang: String?) -> String {
        """
        #!/bin/zsh
        rm -f -- "$0"
        cd \(quoted(url.deletingLastPathComponent().path)) || exit 1
        clear
        \(commandLine(for: url, executable: executable, shebang: shebang))

        """
    }

    private static func isQuarantined(_ url: URL) -> Bool {
        getxattr(url.path, "com.apple.quarantine", nil, 0, 0, 0) >= 0
    }

    @MainActor
    static func open(_ url: URL) {
        if runsOnOpen { run(url) } else { edit([url]) }
    }

    /// Never the default app: for `.command` files that is Terminal, which runs them.
    @MainActor
    static func edit(_ urls: [URL]) {
        let app = editor() ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if error != nil { Task { @MainActor in NSSound.beep() } }
        }
    }

    @MainActor
    static func run(_ url: URL) {
        if isQuarantined(url) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L("“\(url.lastPathComponent)” was downloaded from the Internet. Are you sure you want to run it?")
            alert.informativeText = L("Scripts can change or delete your files. Run it only if you trust where it came from.")
            alert.addButton(withTitle: L("Cancel"))
            alert.addButton(withTitle: L("Run"))
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Finder Plus Scripts", isDirectory: true)
        let launcher = folder.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-\(UUID().uuidString.prefix(8)).command")
        let text = launcherText(for: url,
                                executable: FileManager.default.isExecutableFile(atPath: url.path),
                                shebang: shebang(of: url))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try text.write(to: launcher, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: launcher.path)
        } catch {
            NSSound.beep()
            return
        }
        let terminal = preferredTerminal.flatMap { capableTerminals[$0] }
            .flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            ?? URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([launcher], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if error != nil { Task { @MainActor in NSSound.beep() } }
        }
    }
}
