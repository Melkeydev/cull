import Foundation

struct CLIProblem: Error, Encodable, Equatable {
    let code: String
    let message: String
    var exitCode: Int32 { code == "usage" ? 2 : 1 }

    static func usage(_ message: String) -> Self { Self(code: "usage", message: message) }
    static let invalidApp = Self(code: "invalidApp", message: "Choose a valid local .app bundle.")
    static let notListed = Self(code: "notListed", message: "This copy is available for inspection only.")
    static let blocked = Self(code: "reviewUnavailable", message: "Review unavailable. Check the selected copy and close any open sheet in Cull.")
    static let invalidOptions = usage("Unsupported command or options. See cull --help.")
}

/// Parse the whole request before scanning, opening a window or running a developer command.
struct CLIRequest: Sendable {
    enum Operation: String, Sendable { case list, inspect, plan, security, help, version }
    let operation: Operation
    let json: Bool
    let paths: Bool
    let demo: Bool
    let openReview: Bool
    let needsReview: Bool
    let withSecurity: Bool
    let path: String?
    let names: Set<String>
    let unusedDays: Int?
    let minBytes: Int64?
    let limit: Int?
    let search: String?

    init(_ arguments: [String]) throws {
        var args = arguments[...]
        var options = Set<String>()
        while let flag = args.first, flag == "--json" || flag == "--demo" {
            guard options.insert(args.removeFirst()).inserted else { throw CLIProblem.invalidOptions }
        }
        guard let head = args.popFirst() else { throw CLIProblem.invalidOptions }
        let command: Operation
        if head == "-h" { command = .help }
        else if head.hasPrefix("--"), let op = Operation(rawValue: String(head.dropFirst(2))) { command = op }
        else { throw CLIProblem.invalidOptions }

        var positional: [String] = []
        var values: [String: String] = [:]
        while let arg = args.popFirst() {
            if !arg.hasPrefix("-") {
                guard !arg.isEmpty else { throw CLIProblem.invalidOptions }
                positional.append(arg)
                continue
            }
            guard options.insert(arg).inserted else { throw CLIProblem.invalidOptions }
            switch arg {
            case "--json", "--help": break
            case "--demo", "--paths":
                guard command != .help && command != .version else { throw CLIProblem.invalidOptions }
            case "--needs-review" where command == .security: break
            case "--with-security" where command == .list: break
            case "--open-review" where command == .plan: break
            case "--unused-days" where command == .list,
                 "--min-bytes" where command == .list,
                 "--search" where command == .list,
                 "--limit" where command == .list || command == .security,
                 "--path" where command == .plan || command == .security:
                guard let value = args.popFirst(), !value.hasPrefix("-"),
                      !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { throw CLIProblem.invalidOptions }
                values[arg] = value
            default: throw CLIProblem.invalidOptions
            }
        }

        json = options.contains("--json")
        openReview = options.contains("--open-review")
        paths = options.contains("--paths")
        demo = options.contains("--demo")
        needsReview = options.contains("--needs-review")
        withSecurity = options.contains("--with-security")
        if options.contains("--help") {
            guard positional.isEmpty, options.isSubset(of: ["--help", "--json"]) else { throw CLIProblem.invalidOptions }
            operation = .help
        } else {
            operation = command
        }
        if demo && (operation == .help || operation == .version) { throw CLIProblem.invalidOptions }
        if !json && (paths || demo) { throw CLIProblem.usage("--paths and --demo require --json.") }
        if !json && withSecurity { throw CLIProblem.usage("Use --with-security with --list --json.") }
        if openReview && options != ["--open-review", "--path"] {
            throw CLIProblem.usage("Use cull --plan --path /path/to/App.app --open-review by itself.")
        }

        func number<T: FixedWidthInteger>(_ key: String, minimum: T) throws -> T? {
            guard let raw = values[key] else { return nil }
            guard raw.utf8.allSatisfy({ (48...57).contains($0) }), let value = T(raw), value >= minimum
            else { throw CLIProblem.usage("\(key) needs a whole number of at least \(minimum).") }
            return value
        }
        unusedDays = try number("--unused-days", minimum: 1)
        minBytes = try number("--min-bytes", minimum: 0)
        limit = try number("--limit", minimum: 1)
        search = values["--search"]

        switch operation {
        case .inspect:
            guard positional.count == 1 else { throw CLIProblem.usage("Choose one .app path for --inspect.") }
            path = positional[0]
            names = []
        case .plan, .security:
            path = values["--path"]
            names = Set(positional.map { $0.lowercased() })
            if path != nil && !names.isEmpty { throw CLIProblem.invalidOptions }
            if operation == .plan && path == nil && (json || names.isEmpty) {
                throw CLIProblem.usage("Choose one copy with --plan --path /path/to/App.app. Find copies with --list --search NAME --paths --json.")
            }
        default:
            guard positional.isEmpty else { throw CLIProblem.invalidOptions }
            path = nil
            names = []
        }
        if let path, (json || operation != .inspect) && !path.hasPrefix("/") {
            throw CLIProblem.usage("Use the absolute path to one .app bundle.")
        }
    }

    static let help = """
    Cull for Mac

    cull                                                   Open Cull
    cull --list [--search TEXT] [--unused-days N] [--min-bytes N] [--limit N]
    cull --inspect /path/to/App.app                        Check one local copy without opening it
    cull --plan --path /path/to/App.app                    Preview the app and matched files
    cull --plan NAME [NAME ...]                            Text preview of every named copy
    cull --security [NAME ... | --path /path/to/App.app] [--needs-review] [--limit N]
    cull --version                                         Show the installed version
    cull --help                                            Show this guide

    Add --json for one read-only JSON response. Paths are omitted unless you add --paths.
    Add --with-security to --list --json to check every copy in the returned groups.
    Add --demo to a JSON query to use fictional apps. No inventory or signing history is read.
    Filtered lists show the largest apps first. Only unused suggestions exclude kept apps.
    A signing result cannot guarantee safety. The commands never remember a new signer.

    cull --plan --path /path/to/App.app --open-review      Ask Cull to open Review
    Only you can confirm Move to Trash in the window. There is no command to remove apps.
    """
}
