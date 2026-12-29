import CullCore
import Foundation
@testable import Cull

/// A private copy of Applications and Library. This model has no preferences or removal store.
struct AppFixture {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).resolvingSymlinksInPath()
    var apps: URL { root.appending(path: "Applications") }
    var library: URL { root.appending(path: "Library") }
    var policy: RemovalPolicy {
        RemovalPolicy(appRoots: [apps], userLibrary: library,
                      systemLibrary: root.appending(path: "System"), userTrash: root.appending(path: ".Trash"))
    }

    @MainActor func model(_ apps: [AppInfo]) -> AppModel {
        let model = AppModel(receiptStore: nil, preferences: nil, policy: policy)
        model.stage(apps)
        return model
    }

    func make(_ name: String, id: String, usage: Usage = .opened(.distantPast),
              seconds: Double? = nil, folder: URL? = nil) throws -> AppInfo {
        let url = (folder ?? apps).appending(path: name + ".app", directoryHint: .isDirectory)
        let contents = url.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListEncoder().encode(["CFBundleIdentifier": id]).write(to: contents.appending(path: "Info.plist"))
        return AppInfo(url: url, name: name, bundleID: id, size: 2048, usage: usage, recentUse: seconds)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}
