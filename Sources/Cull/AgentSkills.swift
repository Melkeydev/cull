import CullCore
import Darwin
import Foundation

/// Each client discovers a user skill by its folder. Link the signed resources so the
/// instructions and helper stay with the same copy of Cull through an in-place update.
struct AgentSkills: Sendable {
    enum Client: String, CaseIterable, Identifiable, Sendable {
        case codex = "Codex"
        case claude = "Claude Code"

        var id: Self { self }
        var folder: String { self == .codex ? ".agents" : ".claude" }
        var location: String { "~/\(folder)/skills/cull" }
        var command: String { self == .codex ? "$cull" : "/cull" }
        var prompt: String { "\(command) \(AgentSkills.question)" }
    }

    static let question = "Which apps over 1 GB haven’t I used in six months? Check for signing team changes."

    enum Status: Equatable, Sendable {
        case available, installed, occupied, inaccessible, missingSkill, brokenLink
    }

    static let current = bundled(in: .main, home: .homeDirectory)

    static func bundled(in bundle: Bundle, home: URL) -> Self {
        let supported = CullBuild(rawValue: bundle.bundleIdentifier ?? "") != nil && bundle.bundleURL.pathExtension == "app"
        return Self(home: home, source: supported ? bundle.resourceURL?.appending(path: "cull") : nil)
    }

    let home: URL
    let source: URL?

    func status(for client: Client) -> Status { access(client, .check) }
    func install(for client: Client) -> Status { access(client, .install) }
    func remove(for client: Client) -> Status { access(client, .remove) }

    private enum Action { case check, install, remove }

    private func access(_ client: Client, _ action: Action) -> Status {
        guard let source, source.isFileURL else { return .missingSkill }
        func valid(_ file: String, mode: Int32) -> Bool {
            let path = source.appending(path: file).path
            var info = stat()
            return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
                && info.st_size > 0 && Darwin.access(path, mode) == 0
        }
        let ready = valid("SKILL.md", mode: R_OK) && valid("scripts/cull", mode: R_OK | X_OK)
        if !ready && action == .install { return .missingSkill }
        let absent: Status = ready ? .available : .missingSkill

        // Anchor each operation to the directory we opened. Don't follow redirected
        // configuration folders, replace a user's skill or create folders just to check.
        let flags = O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC
        let root = open(home.path, flags)
        guard root >= 0 else { return .inaccessible }
        defer { close(root) }
        func folder(_ name: String, in parent: Int32) -> Int32 {
            let fd = openat(parent, name, flags)
            guard fd < 0, errno == ENOENT, action == .install else { return fd }
            guard mkdirat(parent, name, 0o700) == 0 || errno == EEXIST else { return -1 }
            return openat(parent, name, flags)
        }
        let config = folder(client.folder, in: root)
        guard config >= 0 else { return action != .install && errno == ENOENT ? absent : .inaccessible }
        defer { close(config) }
        let skills = folder("skills", in: config)
        guard skills >= 0 else { return action != .install && errno == ENOENT ? absent : .inaccessible }
        defer { close(skills) }

        // symlinkat never replaces an existing entry, even a dangling link. Recheck
        // the exact destination on every removal, independently of what the UI showed.
        if action == .install && symlinkat(source.path, skills, "cull") != 0 && errno != EEXIST {
            return .inaccessible
        }
        let expected = source.path.utf8CString
        var buffer = [CChar](repeating: 0, count: expected.count)
        let count = readlinkat(skills, "cull", &buffer, expected.count)
        if count < 0 {
            if errno == ENOENT { return absent }
            return errno == EINVAL ? .occupied : .inaccessible
        }
        guard count == expected.count - 1, buffer.elementsEqual(expected) else { return .occupied }
        if action == .remove {
            return unlinkat(skills, "cull", 0) == 0 ? absent : .inaccessible
        }
        return ready ? .installed : .brokenLink
    }
}
