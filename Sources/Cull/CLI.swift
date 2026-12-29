import CullCore
import Foundation

/// One JSON document on stdout, including for errors. Exit 0 means a query completed,
/// not that an app is trustworthy or eligible for removal.
enum CLI {
    private struct Response<Payload: Encodable>: Encodable {
        let schemaVersion = 1
        let command: String?
        let demo: Bool
        let ok: Bool
        let result: Payload?
        let error: CLIProblem?
    }

    private static func emit(_ response: some Encodable) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(response)
        data.append(10)
        try FileHandle.standardOutput.write(contentsOf: data)
    }

    static func execute(_ arguments: [String]) async -> Int32 {
        var parsed: CLIRequest?
        do {
            let request = try CLIRequest(arguments)
            parsed = request
            try await run(request)
            return 0
        } catch {
            let problem = (error as? CLIProblem) ?? CLIProblem(code: "failed", message: "Cull couldn’t complete the request.")
            if arguments.contains("--json") {
                try? emit(Response<String>(command: parsed?.operation.rawValue, demo: arguments.contains("--demo"),
                                           ok: false, result: nil, error: problem))
            } else {
                FileHandle.standardError.write(Data((problem.message + "\n").utf8))
            }
            return problem.exitCode
        }
    }

    private static func run(_ request: CLIRequest) async throws {
        func report(_ result: some Encodable, text: () -> Void) throws {
            if request.json {
                try emit(Response(command: request.operation.rawValue, demo: request.demo, ok: true,
                                  result: result, error: nil))
            } else {
                text()
            }
        }
        switch request.operation {
        case .help:
            try report(["usage": CLIRequest.help]) { print(CLIRequest.help) }
        case .version:
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "source"
            try report(["name": CullBuild.current.name, "version": version]) {
                print("\(CullBuild.current.name) \(version)")
            }
        case .list:
            if !request.json && request.unusedDays == nil && request.minBytes == nil
                && request.limit == nil && request.search == nil {
                Main.printInventory()
                return
            }
            let result = await CLIInventory.load(for: request).list(request)
            try report(result) {
                for group in result.apps {
                    let copies = group.copies.count == 1 ? "1 copy" : "\(group.copies.count) copies"
                    print("\(group.name)  \(group.sizeBytes.fileSize)  \(group.usage.basis)  \(copies)")
                }
            }
        case .inspect:
            guard let path = request.path else { throw CLIProblem.invalidOptions }
            if !request.json {
                do { try Main.printInspection(of: URL(filePath: path)) }
                catch { throw CLIProblem.invalidApp }
                return
            }
            let inventory = CLIInventory.load(for: request)
            let result = inventory.inspect(try inventory.resolve(path), paths: request.paths)
            try report(result) {}
        case .plan:
            guard let path = request.path else {
                Main.printPlan(for: request.names)
                return
            }
            let inventory = CLIInventory.load(for: request)
            let target = try inventory.resolve(path)
            if request.openReview {
                try await ReviewHandoff.open(ReviewRequest(target, in: inventory))
                print("Review opened in \(CullBuild.current.name). Only you can confirm Move to Trash.")
                return
            }
            let plan = try inventory.plan(target, paths: request.paths || !request.json)
            try report(plan) {
                print("\(target.id.path)  \(plan.app.eligibility.rawValue)")
                for file in plan.files { print("    Included  \(file.path ?? file.category)  \(file.sizeBytes.fileSize)") }
                print("\(plan.totalBytes.fileSize) to the Trash")
            }
        case .security:
            if !request.json && !request.needsReview && request.limit == nil && request.path == nil {
                await Main.printSecurity(for: request.names)
                return
            }
            let result = try await CLIInventory.load(for: request).security(request)
            try report(result) {
                for record in result.apps {
                    print("\(record.app.name)  \(record.security.signature)  \(record.security.comparison)")
                }
                if result.incomplete { print("Some checks or signing history are unavailable.") }
            }
        }
    }
}
