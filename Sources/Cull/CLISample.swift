import CullCore
import Foundation

/// Fictional input for all four queries. Never fall through to a real app if a name is missing.
struct CLISample: Sendable {
    static func inventory(now: Date = .now) -> CLIInventory {
        func app(_ name: String, _ version: String, _ megabytes: Int64, _ days: Int,
                 archive: Bool = false) -> AppInfo {
            let folder = archive ? "/Applications/Archive" : "/Applications"
            let path = URL(filePath: "\(folder)/\(name).app", directoryHint: .isDirectory)
            let id = "com.example." + name.lowercased().replacing(" ", with: "")
            let last = now.addingTimeInterval(-Double(days) * 86_400)
            return AppInfo(url: path, name: name, bundleID: id, version: version,
                           size: megabytes * 1_000_000, usage: days == 0 ? .running : .opened(last))
        }
        let keptApp = app("Draft Table", "3.1", 1_200, 285)
        var kept = KeptApps()
        kept.set(true, for: keptApp)
        let apps = [
            app("Studio Reel", "7.9", 5_450, 215),
            app("Drydock", "8.6", 2_300, 5),
            app("Drydock", "4.2", 1_370, 420, archive: true),
            app("Night Orrery", "2.1", 700, 250),
            app("Fathom Browser", "9.0", 890, 0),
            keptApp,
        ]
        return CLIInventory(apps: apps, kept: kept, policy: RemovalPolicy(), screenTime: .off,
                            history: SigningHistory(), now: now, sample: Self())
    }

    func check(_ url: URL) -> TrustCheck {
        switch url.lastPathComponent {
        case "Studio Reel.app":
            return TrustCheck(.developerID, signer: SigningIdentity(team: "DEMO123456", name: "Example Studio"),
                              previous: SigningIdentity(team: "DEMO456789", name: "Sample Software"), notarized: true)
        case "Draft Table.app": return TrustCheck(.unsigned)
        default:
            let signer = SigningIdentity(team: "SAMPLE0002", name: "Trellis Labs")
            return TrustCheck(.developerID, signer: signer, previous: signer, notarized: true)
        }
    }

    func files(for app: AppInfo, paths: Bool) -> [PlanReport.File] {
        guard app.name == "Studio Reel" else { return [] }
        return [
            .init(category: "Caches", system: false, sizeBytes: 724_000_000,
                  path: paths ? "/Users/sample/Library/Caches/com.example.studioreel" : nil),
            .init(category: "Application Support", system: false, sizeBytes: 1_920_000_000,
                  path: paths ? "/Users/sample/Library/Application Support/Studio Reel" : nil),
        ]
    }

    func sizes(for app: AppInfo) -> AppSizes {
        let files = files(for: app, paths: false)
        let caches = files.filter { $0.category == "Caches" && !$0.system }.reduce(0) { $0 + $1.sizeBytes }
        return AppSizes(bundle: app.size, caches: caches, other: files.reduce(0) { $0 + $1.sizeBytes } - caches)
    }
}
