import AppKit
import CullCore
import notify

/// Launch Services addresses this copy of Cull directly. There is no registered URL scheme,
/// file association, public server or path to open. Each request refers to one installed app.
struct ReviewRequest: Equatable, Sendable {
    let id: UUID
    private let key: String

    var url: URL { URL(string: "cull-review://local/\(id.uuidString)/\(key)")! }

    init(_ target: AppInspection, in inventory: CLIInventory) throws {
        guard target.listed else { throw CLIProblem.notListed }
        let nonce = UUID()
        guard inventory.sample == nil, inventory.eligibility(target.app) == .eligible,
              target.canReview(in: inventory.apps, policy: inventory.policy),
              AppInspection.metadataMatches(target.app),
              let key = AppInspection.reviewKey(for: target.app, nonce: nonce) else { throw CLIProblem.blocked }
        id = nonce
        self.key = key
    }

    init?(url: URL) {
        let parts = url.pathComponents
        guard parts.count == 3, let id = UUID(uuidString: parts[1]),
              parts[2].utf8.count == 64, parts[2].utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { return nil }
        self.id = id
        key = parts[2]
        guard url.absoluteString == self.url.absoluteString else { return nil }
    }

    func matches(_ app: AppInfo) -> Bool {
        AppInspection.reviewKey(for: app, nonce: id) == key && AppInspection.metadataMatches(app)
    }

    func resolve(in apps: [AppInfo], policy: RemovalPolicy, kept: KeptApps) -> AppInspection? {
        let found = apps.filter { !$0.isCull && policy.permitsApp($0.id) && matches($0) }
        guard found.count == 1, let app = found.first, !kept.contains(app),
              let target = try? AppInspection.resolve([app.id], in: apps),
              target.canReview(in: apps, policy: policy) else { return nil }
        return target
    }
}

/// A short-lived macOS notification token carries only the request state. The CLI waits
/// for the sheet to appear, so a busy window or a stale target isn't reported as a success.
final class ReviewHandoff: Sendable {
    private enum State: UInt64 { case waiting = 1, preparing, shown, declined }
    let request: ReviewRequest
    private let token: Int32

    private init?(_ request: ReviewRequest, namespace: String) {
        var handle: Int32 = 0
        let name = "\(namespace).review.\(request.url.lastPathComponent)"
        guard notify_register_check(name, &handle) == NOTIFY_STATUS_OK else { return nil }
        self.request = request
        token = handle
    }

    deinit { notify_cancel(token) }

    private var state: State? {
        var value: UInt64 = 0
        guard notify_get_state(token, &value) == NOTIFY_STATUS_OK else { return nil }
        return State(rawValue: value)
    }

    private func set(_ state: State) -> Bool {
        notify_set_state(token, state.rawValue) == NOTIFY_STATUS_OK
    }

    static func sending(_ request: ReviewRequest, namespace: String = CullBuild.current.rawValue) -> ReviewHandoff? {
        guard let channel = ReviewHandoff(request, namespace: namespace), channel.set(.waiting) else { return nil }
        return channel
    }

    static func receive(_ url: URL, namespace: String = CullBuild.current.rawValue) -> ReviewHandoff? {
        guard let request = ReviewRequest(url: url), let channel = ReviewHandoff(request, namespace: namespace),
              channel.state == .waiting, channel.set(.preparing) else { return nil }
        return channel
    }

    var isPreparing: Bool { state == .preparing }
    var isShown: Bool { state == .shown }

    func finish(shown: Bool) {
        if isPreparing { _ = set(shown ? .shown : .declined) }
    }

    @MainActor static func open(_ request: ReviewRequest) async throws {
        let bundle = Bundle.main
        guard bundle.bundleURL.pathExtension == "app", bundle.bundleIdentifier == CullBuild.current.rawValue,
              bundle.executableURL?.lastPathComponent == CullBuild.current.name else {
            throw CLIProblem(code: "requiresApp", message: "Run this command from a built Cull.app or Cull Preview.app.")
        }
        guard let reply = sending(request) else { throw CLIProblem.blocked }
        defer { if !reply.isShown { _ = reply.set(.declined) } }
        let config = NSWorkspace.OpenConfiguration()
        config.allowsRunningApplicationSubstitution = false
        config.addsToRecentItems = false
        config.promptsUserIfNeeded = false
        do {
            let app = try await NSWorkspace.shared.open([request.url], withApplicationAt: bundle.bundleURL,
                                                        configuration: config)
            guard app.bundleURL?.resolvingSymlinksInPath() == bundle.bundleURL.resolvingSymlinksInPath()
            else { throw CLIProblem.blocked }
        } catch { throw CLIProblem.blocked }

        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        while ContinuousClock.now < deadline {
            switch reply.state {
            case .shown: return
            case .preparing, .waiting: try await Task.sleep(for: .milliseconds(100))
            default: throw CLIProblem.blocked
            }
        }
        throw CLIProblem(code: "timedOut", message: "Cull couldn’t confirm that Review opened. Check the window.")
    }
}
