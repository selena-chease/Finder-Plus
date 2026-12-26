import Foundation
import AppKit

@main
struct FinderPlusRegressions {
    @MainActor static func main() async throws {
        // Old workspace records must decode without the newly added resources.
        let oldJSON = """
        {"id":"D6B0E8C9-CF35-4B29-B7D9-F9A7F241CC12","name":"Existing","paths":["/tmp/example"],"note":"Old description","cover":"Blue"}
        """
        var workspace = try JSONDecoder().decode(Workspace.self, from: Data(oldJSON.utf8))
        precondition(workspace.content.isEmpty && workspace.paths == ["/tmp/example"] && workspace.note == "Old description")
        workspace.content.append(WorkspaceResource(kind: .note, title: "Résumé", value: "Note with İ, ß, and emoji 🔍"))
        workspace.content.append(WorkspaceResource(kind: .webpage, title: "Example", value: "https://example.com"))
        var state = PersistedState()
        state.workspaces = [workspace]
        state.recentsCollapsed = true
        state.recentPaths = ["/tmp/example"]
        state.folderBookmarks = [FolderBookmark(name: "Bookmarked file", path: "/tmp/example")]
        let roundTrip = try JSONDecoder().decode(PersistedState.self, from: JSONEncoder().encode(state))
        precondition(roundTrip.workspaces.first?.content.count == 2 && roundTrip.recentsCollapsed == true)
        precondition(roundTrip.folderBookmarks == state.folderBookmarks && roundTrip.recentPaths == state.recentPaths)
        print("PASS: existing workspace decoding, notes/webpages, file bookmarks and recents persistence")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("finder-plus-check-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let tagged = dir.appendingPathComponent("tagged.txt")
        let untagged = dir.appendingPathComponent("untagged.txt")
        try Data("test".utf8).write(to: tagged)
        try Data("test".utf8).write(to: untagged)
        try FinderTag.set(FinderTagDefinition(name: "Project A", colorIndex: 6), enabled: true, on: tagged)
        try FinderTag.set(FinderTagDefinition(name: "Project B", colorIndex: 3), enabled: true, on: tagged)
        let browser = BrowserModel(directory: dir, autoLoad: false)
        await browser.reload()
        browser.grouping = .tags
        precondition(browser.tagGroups.count == 3)
        precondition(browser.tagGroups.first { $0.tag == "Project A" }?.items.map { $0.url.lastPathComponent } == ["tagged.txt"])
        precondition(browser.tagGroups.first { $0.tag == "Project B" }?.items.map { $0.url.lastPathComponent } == ["tagged.txt"])
        precondition(browser.tagGroups.first { $0.tag == nil }?.items.map { $0.url.lastPathComponent } == ["untagged.txt"])
        browser.viewMode = .list
        precondition(browser.grouping == .none)
        print("PASS: grouping by actual Finder tags, multiple tags and untagged group")

        let search = SearchModel()
        search.search("résumé", includeContents: false, workspaces: [workspace], bookmarks: state.folderBookmarks, scope: .all)
        precondition(search.results.contains { $0.workspaceID == workspace.id })
        search.search("Bookmarked", includeContents: false, workspaces: [workspace], bookmarks: state.folderBookmarks, scope: .all)
        precondition(search.results.contains { $0.kind == .bookmark && $0.url?.isFileURL == true })
        for query in ["İ", "ß", "🔍", "[*]", "Bookmarked"] {
            search.search(query, includeContents: true, workspaces: [workspace], bookmarks: state.folderBookmarks, scope: .all)
        }
        try await Task.sleep(nanoseconds: 600_000_000)
        precondition(search.results.contains { $0.kind == .bookmark && $0.title == "Bookmarked file" })
        search.stop()
        search.prepareForSearch(pending: false)
        try await Task.sleep(nanoseconds: 300_000_000)
        precondition(search.results.isEmpty && !search.isSearching)
        print("PASS: repeated Spotlight query replacement, Unicode input, file bookmark matches, cancellation")
    }
}
