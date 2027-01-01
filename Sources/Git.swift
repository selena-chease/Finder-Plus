import AppKit
import SwiftUI

/// A folder that Git keeps the history of, found without running Git.
struct GitRepository: Equatable, Sendable {
    let root: URL
    /// The branch in use; nil when a single commit is checked out instead.
    let branch: String?

    /// The repository a folder is in: the nearest folder upwards with a `.git`.
    static func containing(_ folder: URL) -> GitRepository? {
        var root = folder.standardizedFileURL
        // Git's own files are not something to commit from.
        guard !root.pathComponents.contains(".git") else { return nil }
        while true {
            if FileManager.default.fileExists(atPath: root.appendingPathComponent(".git").path) {
                return GitRepository(root: root, branch: branch(of: root))
            }
            guard root.pathComponents.count > 1 else { return nil }
            root = root.deletingLastPathComponent()
        }
    }

    private static func branch(of root: URL) -> String? {
        if let branch = GitStatus.localBranch(for: root) { return branch }
        // A worktree or submodule has a file that says where its data is.
        let file = root.appendingPathComponent(".git")
        guard let size = (try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])).flatMap({ $0.isRegularFile == true ? $0.fileSize : nil }),
              size <= 4096, let text = try? String(contentsOf: file, encoding: .utf8), text.hasPrefix("gitdir: ") else { return nil }
        let path = text.dropFirst("gitdir: ".count).trimmingCharacters(in: .whitespacesAndNewlines)
        return GitStatus.localBranch(gitDirectory: URL(fileURLWithPath: path, relativeTo: root))
    }
}

/// One file that differs from the last commit.
struct GitChange: Equatable, Sendable, Identifiable {
    enum Kind: Sendable { case added, changed, deleted, renamed }
    let path: String
    var oldPath: String?
    /// Git's letters: against the last commit, and against what is staged. “.” is no change.
    let staged: Character, unstaged: Character
    var conflicted = false

    var id: String { path }
    var isStaged: Bool { staged != "." && staged != "?" }
    var name: String { (path as NSString).lastPathComponent }

    var kind: Kind {
        if unstaged == "D" || staged == "D" { return .deleted }
        switch staged {
        case "?", "A", "C": return .added
        case "R": return .renamed
        default: return unstaged == "A" ? .added : .changed
        }
    }
}

/// What `git status` says about a repository.
struct GitState: Equatable, Sendable {
    var branch: String?
    var hasCommits = true
    /// The branch on the server this one follows, such as “origin/main”.
    var upstream: String?
    var ahead = 0, behind = 0
    /// Whether that branch is there; it may have been deleted on the server.
    var upstreamExists = false
    var changes: [GitChange] = []

    var hasStaged: Bool { changes.contains(where: \.isStaged) }
    var hasUnstaged: Bool { changes.contains { $0.unstaged != "." } }
    var conflicts: [String] { changes.filter(\.conflicted).map(\.path) }

    /// What a commit takes in: everything, or only what was staged with another tool.
    func included(all: Bool) -> [GitChange] {
        // Added and deleted again since: nothing is left of it.
        all ? changes.filter { !($0.staged == "A" && $0.unstaged == "D") } : changes.filter(\.isStaged)
    }

    /// Reads `git status --porcelain=v2 --branch -z`.
    static func parse(_ text: String) -> GitState {
        var state = GitState()
        var fields = text.split(separator: "\0", omittingEmptySubsequences: true).makeIterator()
        while let line = fields.next() {
            let parts = line.split(separator: " ", omittingEmptySubsequences: false)
            func path(after count: Int) -> String { parts.dropFirst(count).joined(separator: " ") }
            switch line.first {
            case "#" where parts.count > 2:
                switch parts[1] {
                case "branch.oid": state.hasCommits = parts[2] != "(initial)"
                case "branch.head": state.branch = parts[2] == "(detached)" ? nil : String(parts[2])
                case "branch.upstream": state.upstream = String(parts[2])
                case "branch.ab" where parts.count > 3:
                    state.upstreamExists = true
                    state.ahead = Int(parts[2].dropFirst()) ?? 0
                    state.behind = Int(parts[3].dropFirst()) ?? 0
                default: break
                }
            case "1" where parts.count > 8, "2" where parts.count > 9:
                let renamed = line.first == "2", letters = Array(parts[1]), sub = Array(parts[2])
                let old = renamed ? fields.next().map(String.init) : nil
                guard letters.count == 2 else { continue }
                // Changes inside a submodule are committed there, not here.
                if sub.first == "S", sub.count > 1, sub[1] == ".", letters[0] == "." { continue }
                state.changes.append(GitChange(path: path(after: renamed ? 9 : 8), oldPath: old, staged: letters[0], unstaged: letters[1]))
            case "u" where parts.count > 10:
                state.changes.append(GitChange(path: path(after: 10), staged: ".", unstaged: "M", conflicted: true))
            case "?":
                // With every file listed, a folder is another repository: it isn't part of this one.
                let path = path(after: 1)
                if !path.hasSuffix("/") { state.changes.append(GitChange(path: path, staged: "?", unstaged: "?")) }
            default: break
            }
        }
        return state
    }
}

enum GitError: LocalizedError, Equatable {
    case notInstalled, noIdentity, noBranch, noCommits, nothingToCommit, noRemote, localChanges
    case behind(String), notOnServer(String), unresolved([String]), conflicts([String])
    /// What Git itself said.
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notInstalled: L("Git isn’t installed. To install Apple’s version, run “xcode-select --install” in Terminal.")
        case .noIdentity: L("Git doesn’t know your name and email address, which every commit contains. Set them in Terminal with “git config --global user.name” and “git config --global user.email”.")
        case .noBranch: L("No branch is checked out. Switch to a branch in Terminal first.")
        case .noCommits: L("This repository has no commits yet.")
        case .nothingToCommit: L("There is nothing to commit.")
        case .noRemote: L("This repository isn’t connected to a server. Add one in Terminal with “git remote add origin” and its address.")
        case .localChanges: L("The server has changes to files you have changed too. Commit your changes, then pull again.")
        case .behind(let branch): L("“\(branch)” has newer commits on the server. Pull them first, then push again.")
        case .notOnServer(let branch): L("“\(branch)” isn’t on the server yet. Push it first.")
        case .unresolved(let files): L("Conflicts have to be resolved first, in an editor or Terminal:") + "\n" + Self.list(files)
        case .conflicts(let files): L("Your commits and those on the server change the same lines. Nothing was changed here. Merge them in an editor or Terminal:") + "\n" + Self.list(files)
        case .failed(let text): L("Git reported a problem:") + "\n" + text
        }
    }

    private static func list(_ files: [String]) -> String {
        files.prefix(8).joined(separator: "\n") + (files.count > 8 ? "\n…" : "")
    }
}

/// Runs Git in one repository. Everything here waits: not for the main thread.
struct Git: Sendable {
    let root: URL
    var cancel = CancellationFlag()
    /// Added to the environment; set by the tests.
    nonisolated(unsafe) static var environment: [String: String] = [:]

    struct Output {
        let status: Int32, text: String, errors: String
        /// The end of what Git wrote, which says what went wrong, without its advice.
        var problem: String {
            let lines = (errors + "\n" + text).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("hint:") }
            return String(lines.suffix(8).joined(separator: "\n").suffix(1200))
        }
    }

    /// The same Git as in Terminal: Homebrew's comes first there. Apple's is only a
    /// stand-in that offers an installation until the command line tools are there.
    static let program: @Sendable () -> String? = {
        for path in ["/opt/homebrew/bin/git", "/usr/local/bin/git"] where FileManager.default.isExecutableFile(atPath: path) { return path }
        return Shell.run("/usr/bin/xcode-select", ["-p"], timeout: 10) == nil ? nil : "/usr/bin/git"
    }

    private func run(_ arguments: [String]) throws -> Output {
        if cancel.isCancelled { throw CancellationError() }
        guard let program = Self.program() else { throw GitError.notInstalled }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.currentDirectoryURL = root
        var variables = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        // Hooks look for their tools where Terminal finds them.
        variables["PATH"] = (variables["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin") + ":/opt/homebrew/bin:/usr/local/bin"
        // Nobody could answer a question or leave an editor here.
        variables["GIT_TERMINAL_PROMPT"] = "0"
        variables["GIT_EDITOR"] = "true"
        variables["GIT_MERGE_AUTOEDIT"] = "no"
        // Some of what Git says is looked at below.
        variables["LC_ALL"] = "en_US.UTF-8"
        variables["LANGUAGE"] = "en"
        process.environment = variables.merging(Self.environment) { $1 }
        process.standardInput = FileHandle.nullDevice

        // Files, not pipes: a helper Git leaves running would keep a pipe open.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("finder-plus-git-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = ["out", "err"].map { folder.appendingPathComponent($0) }
        for file in files { FileManager.default.createFile(atPath: file.path, contents: nil) }
        let out = try FileHandle(forWritingTo: files[0]), err = try FileHandle(forWritingTo: files[1])
        defer { try? out.close(); try? err.close() }
        process.standardOutput = out
        process.standardError = err

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        var asked: Date?
        while done.wait(timeout: .now() + 0.1) == .timedOut {
            guard cancel.isCancelled else { continue }
            // Git tidies up after itself when asked to stop; it gets a few seconds for it.
            if let asked {
                if Date().timeIntervalSince(asked) > 5 { kill(process.processIdentifier, SIGKILL) }
            } else {
                asked = Date()
                process.terminate()
            }
        }
        if asked != nil { throw CancellationError() }
        func read(_ file: URL) -> String { (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        return Output(status: process.terminationStatus, text: read(files[0]), errors: read(files[1]))
    }

    @discardableResult
    private func must(_ arguments: [String]) throws -> String {
        let output = try run(arguments)
        guard output.status == 0 else { throw GitError.failed(output.problem) }
        return output.text
    }

    private func value(_ arguments: [String]) throws -> String? {
        let output = try run(arguments)
        let text = output.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return output.status == 0 && !text.isEmpty ? text : nil
    }

    func state() throws -> GitState {
        GitState.parse(try must(["--no-optional-locks", "status", "--porcelain=v2", "--branch", "-z", "--untracked-files=all"]))
    }

    // MARK: Commit

    /// The message a commit gets unless another one is typed. In English in every
    /// language of the app, as is usual for commits.
    static func standardMessage(for changes: [GitChange]) -> String {
        let kinds = Set(changes.map(\.kind))
        let verb: String
        switch kinds.count == 1 ? kinds.first : nil {
        case .added: verb = "Add"
        case .deleted: verb = "Delete"
        case .renamed: verb = "Rename"
        default: verb = "Update"
        }
        guard changes.count == 1, let change = changes.first else { return changes.isEmpty ? "" : "\(verb) \(changes.count) files" }
        if change.kind == .renamed, let old = change.oldPath.map({ ($0 as NSString).lastPathComponent }), old != change.name {
            return "Rename \(old) to \(change.name)"
        }
        return "\(verb) \(change.name)"
    }

    /// Returns how many files were committed. If it fails, what was staged before is staged again.
    @discardableResult
    func commit(_ message: String, all: Bool) throws -> Int {
        let state = try state()
        guard state.branch != nil else { throw GitError.noBranch }
        guard state.conflicts.isEmpty else { throw GitError.unresolved(state.conflicts) }
        let count = state.included(all: all).count
        guard count > 0 else { throw GitError.nothingToCommit }
        // Otherwise Git makes up an address from the name of the Mac.
        for person in ["GIT_AUTHOR_IDENT", "GIT_COMMITTER_IDENT"] {
            guard try run(["-c", "user.useConfigOnly=true", "var", person]).status == 0 else { throw GitError.noIdentity }
        }
        let before = try must(["write-tree"]).trimmingCharacters(in: .whitespacesAndNewlines), head = try value(["rev-parse", "--verify", "-q", "HEAD"])
        do {
            if all {
                let others = try must(["ls-files", "--others", "--exclude-standard", "-z"]).split(separator: "\0").filter { $0.hasSuffix("/") }
                try must(["add", "--all", "--", "."] + others.map { ":(exclude,top,literal)" + $0.dropLast() })
            }
            try must(["commit", "--quiet", "-m", message])
        } catch {
            // Also after Cancel, which would stop these as well.
            let git = Git(root: root)
            // Stopped when the commit was already made.
            if let now = try? git.value(["rev-parse", "--verify", "-q", "HEAD"]), now != head { return count }
            _ = try? git.run(["read-tree", before])
            _ = try? git.run(["update-index", "-q", "--refresh"])
            throw error
        }
        return count
    }

    // MARK: Push and pull

    struct Exchange: Equatable {
        let commits: Int, branch: String
        /// Whether the branch wasn't on the server before.
        var isNew = false
    }

    /// Sends the commits of this branch. A branch that isn't on the server yet is added there.
    func push() throws -> Exchange {
        let state = try state()
        guard let branch = state.branch else { throw GitError.noBranch }
        guard state.hasCommits else { throw GitError.noCommits }
        var arguments = ["push", "--porcelain"], target = state.upstream ?? branch
        if state.upstream == nil {
            let remotes = try must(["remote"]).split(whereSeparator: \.isNewline).map(String.init)
            guard !remotes.isEmpty else { throw GitError.noRemote }
            let chosen = try value(["config", "remote.pushDefault"]) ?? (remotes.contains("origin") ? "origin" : remotes.count == 1 ? remotes[0] : nil)
            // With several to choose from, Git says what to do.
            if let chosen {
                arguments += ["--set-upstream", chosen, "refs/heads/\(branch)"]
                target = "\(chosen)/\(branch)"
            }
        }
        let output = try run(arguments)
        guard output.status == 0 else {
            let said = output.text + output.errors
            if said.contains("(fetch first)") || said.contains("(non-fast-forward)") { throw GitError.behind(branch) }
            throw GitError.failed(output.problem)
        }
        return Exchange(commits: state.ahead, branch: target, isNew: !state.upstreamExists)
    }

    /// Gets the commits from the server and adds them to this branch, by merging unless
    /// Git is set to rebase. What can't be combined is taken back as a whole.
    func pull() throws -> Exchange {
        let state = try state()
        guard let branch = state.branch else { throw GitError.noBranch }
        guard state.conflicts.isEmpty else { throw GitError.unresolved(state.conflicts) }
        guard let upstream = state.upstream else {
            throw try must(["remote"]).isEmpty ? GitError.noRemote : GitError.notOnServer(branch)
        }
        let started = try unfinished()
        let before = state.hasCommits ? try value(["rev-parse", "HEAD"]) : nil
        let chosen = try value(["config", "branch.\(branch).rebase"]) ?? value(["config", "pull.rebase"])
        do {
            let output = try run(["-c", "user.useConfigOnly=true", "pull"] + (chosen == nil ? ["--no-rebase"] : []))
            guard output.status == 0 else {
                let said = output.text + output.errors
                if said.contains("would be overwritten") || said.contains("cannot pull with rebase") { throw GitError.localChanges }
                if said.contains("Please tell me who you are") || said.contains("auto-detection is disabled") { throw GitError.noIdentity }
                throw GitError.failed(output.problem)
            }
        } catch {
            guard started == nil else { throw error }
            let git = Git(root: root)
            guard let now = try git.unfinished() else { throw error }
            let files = (try? git.state().conflicts) ?? []
            try git.must([now, "--abort"])
            throw files.isEmpty ? error : GitError.conflicts(files)
        }
        let range = [before.map { "^" + $0 }, "@{upstream}"].compactMap { $0 }
        return Exchange(commits: Int(try value(["rev-list", "--count"] + range) ?? "") ?? 0, branch: upstream)
    }

    /// The command that was started and waits for the user, if there is one.
    private func unfinished() throws -> String? {
        for (file, command) in [("MERGE_HEAD", "merge"), ("rebase-merge", "rebase"), ("rebase-apply", "rebase")] {
            if let path = try value(["rev-parse", "--git-path", file]),
               FileManager.default.fileExists(atPath: URL(fileURLWithPath: path, relativeTo: root).path) { return command }
        }
        return nil
    }
}

/// The repositories Git may run in. Git can start programs a repository brings along,
/// such as hooks, so the user is asked once for each.
@MainActor enum GitPermission {
    private static let key = "gitRepositories"
    /// Replaced by the tests.
    static var ask: (GitRepository) -> Bool = { repository in
        let alert = NSAlert()
        alert.messageText = L("Use Git in “\(repository.root.labelName)”?")
        alert.informativeText = L("Git can run programs that come with a repository. Allow it only if you trust where this folder came from. You are asked once for each repository.")
        alert.addButton(withTitle: L("Cancel"))
        alert.addButton(withTitle: L("Allow"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    static func allows(_ repository: GitRepository) -> Bool {
        let path = repository.root.path
        var allowed = UserDefaults.standard.stringArray(forKey: key) ?? []
        if allowed.contains(path) { return true }
        guard ask(repository) else { return false }
        allowed.append(path)
        UserDefaults.standard.set(allowed, forKey: key)
        return true
    }
}

extension WindowState {
    /// Finds the repository of the folder on screen for the Git menu, off the main thread.
    func lookForRepository() {
        let folder = folderOnScreen
        repositoryLookup?.cancel()
        // On a slow drive the menu must not act on the folder left behind.
        if let root = repository?.root.path, folder.map({ ($0.standardizedFileURL.path + "/").hasPrefix(root == "/" ? root : root + "/") }) != true { repository = nil }
        repositoryLookup = Task {
            let found = await Task.detached(priority: .utility) { folder.flatMap(GitRepository.containing) }.value
            guard !Task.isCancelled, found != repository else { return }
            repository = found
        }
    }

    /// Whether the Git menu has something to work with.
    var canUseGit: Bool { repository != nil && folderOnScreen != nil && !usesGit }

    func showCommit() {
        guard canUseGit, let repository, GitPermission.allows(repository) else { return }
        sheet = .commit(repository)
    }

    func gitPush() {
        useGit(saying: L("Pushing…")) { git in
            let sent = try git.push()
            if sent.isNew { return L("Added the branch to the server as \(sent.branch)") }
            return sent.commits == 0 ? L("Everything is already on \(sent.branch)") : L("Pushed \(sent.commits) commits to \(sent.branch)")
        }
    }

    func gitPull() {
        useGit(saying: L("Pulling…")) { git in
            let got = try git.pull()
            return got.commits == 0 ? L("Already up to date with \(got.branch)") : L("Pulled \(got.commits) commits from \(got.branch)")
        }
    }

    private func useGit(saying text: String, _ work: @escaping @Sendable (Git) throws -> String) {
        guard canUseGit, let repository, GitPermission.allows(repository) else { return }
        let git = Git(root: repository.root)
        let note = WorkingNote(text: text, cancelFlag: git.cancel)
        usesGit = true
        workingNotes.append(note)
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try work(git) } }.value
            workingNotes.removeAll { $0.id == note.id }
            usesGit = false
            switch result {
            case .success(let message): statusMessage = message
            case .failure(is CancellationError): statusMessage = L("Cancelled")
            case .failure(let error): errorMessage = error.localizedDescription
            }
            lookForRepository()
            await reloadAllPanes()
        }
    }
}

/// Shows what goes into a commit, with a message that can be kept as it is.
struct CommitSheet: View {
    let repository: GitRepository
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss
    @State private var state: GitState?
    @State private var problem: String?
    @State private var message = ""
    /// The message proposed last; one that was typed stays when the files change.
    @State private var proposed = ""
    @State private var all = true
    @State private var running: CancellationFlag?

    private var changes: [GitChange] { state?.included(all: all) ?? [] }
    private var canCommit: Bool {
        running == nil && !changes.isEmpty && !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Commit in “\(repository.root.labelName)”").font(.headline).lineLimit(1).truncationMode(.middle)
                if let branch = state?.branch ?? repository.branch {
                    Label { Text(verbatim: branch) } icon: { Image(systemName: "arrow.triangle.branch") }
                        .font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            TextField("Message", text: $message, axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.roundedBorder)
                .onSubmit { commit(push: false) }
            Group {
                if state == nil, problem == nil { ProgressView().controlSize(.small) }
                else if state != nil, changes.isEmpty { Text("There is nothing to commit.").foregroundStyle(Theme.secondary) }
                else { List(changes) { GitChangeRow(change: $0) } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let state, state.hasStaged, state.hasUnstaged {
                Toggle("Include changes that are not staged", isOn: $all)
            }
            if let problem {
                ScrollView {
                    Text(verbatim: problem).font(.system(size: 11)).foregroundStyle(Theme.redText)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 90).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if running != nil { ProgressView().controlSize(.small) }
                else if !changes.isEmpty {
                    Text("\(changes.count) files").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                // While it runs, this stops the commit and leaves the sheet open.
                Button("Cancel") { if let running { running.cancel() } else { dismiss() } }.keyboardShortcut(.cancelAction)
                Button("Commit and Push") { commit(push: true) }.disabled(!canCommit)
                Button("Commit") { commit(push: false) }.keyboardShortcut(.defaultAction).disabled(!canCommit)
            }
        }
        .padding(20)
        .frame(width: 520, height: 440)
        .interactiveDismissDisabled(running != nil)
        .onChange(of: all) { propose() }
        .task { await load() }
    }

    private func load() async {
        let git = Git(root: repository.root)
        let result = await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { Result { try git.state() } }.value
        } onCancel: { git.cancel.cancel() }
        switch result {
        case .success(let found):
            state = found
            // Something staged with another tool was chosen on purpose.
            all = !found.hasStaged
            propose()
        case .failure(let error):
            if !(error is CancellationError) { problem = error.localizedDescription }
        }
    }

    private func propose() {
        let next = Git.standardMessage(for: changes)
        if message == proposed { message = next }
        proposed = next
    }

    private func commit(push: Bool) {
        guard canCommit else { return }
        let git = Git(root: repository.root), text = message, all = all
        running = git.cancel
        problem = nil
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try git.commit(text, all: all) } }.value
            running = nil
            switch result {
            case .success(let count):
                dismiss()
                window.statusMessage = L("Committed \(count) files")
                window.lookForRepository()
                if push { window.gitPush() }
            case .failure(is CancellationError): break
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }
}

private struct GitChangeRow: View {
    let change: GitChange

    private var look: (symbol: String, color: Color, name: String) {
        switch change.kind {
        case .added: ("plus.circle", Theme.green, L("Added"))
        case .changed: ("pencil.circle", Theme.accent, L("Changed"))
        case .deleted: ("minus.circle", Theme.redText, L("Deleted"))
        case .renamed: ("arrow.right.circle", Theme.accent, L("Renamed"))
        }
    }

    var body: some View {
        Label {
            Text(verbatim: change.path).lineLimit(1).truncationMode(.middle)
        } icon: {
            Image(systemName: look.symbol).foregroundStyle(look.color).accessibilityLabel(look.name)
        }
        .font(.system(size: 12))
        .help(look.name + ": " + (change.oldPath.map { $0 + " → " } ?? "") + change.path)
    }
}
