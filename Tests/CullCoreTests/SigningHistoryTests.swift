import Foundation
import Testing
@testable import CullCore

@Suite struct SigningHistoryTests {
    private let first = SigningIdentity(team: "STUDIO1234", name: "Studio")
    private let next = SigningIdentity(team: "STUDIO5678", name: "Studio")

    /// The same app in two places, in the format written by Cull 0.1.4.
    private func fixture(in box: Sandbox) throws -> (file: URL, app: URL, copy: URL) {
        let file = box.root.appending(path: "signers.json")
        let app = box.apps.appending(path: "Studio.app")
        let copy = box.apps.appending(path: "Other/Studio.app")
        let team = ["team": first.team, "name": first.name]
        try JSONSerialization.data(withJSONObject: ["signers": [app.path: team, copy.path: team]]).write(to: file)
        return (file, app, copy)
    }

    @Test func repeatedScansKeepTheWarningUntilThisCopyIsConfirmed() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let (file, app, copy) = try fixture(in: box)
        let original = try Data(contentsOf: file)
        for _ in 0..<3 {
            var history = try SigningHistory.load(from: file)
            let result = TrustCheck(.developerID, signer: next, previous: history[app], notarized: true)
            #expect(result.changed)
            history.record([app: result, copy: TrustCheck(.developerID, signer: next, previous: history[copy])])
            try history.save(to: file)
            #expect(try Data(contentsOf: file) == original)
        }

        let shown = TrustCheck(.developerID, signer: next, previous: first, notarized: true)
        let confirmed = try await SigningHistory.remember(shown, for: app, in: file) { path, previous in
            #expect(path == app)
            #expect(previous == first)
            return shown
        }
        #expect(!confirmed.changed)
        #expect(confirmed.notarized)
        let loaded = try SigningHistory.load(from: file)
        #expect(loaded[app] == next)
        #expect(loaded[copy] == first)
        #expect(TrustCheck(.developerID, signer: next, previous: loaded[copy]).changed)
        let data = try Data(contentsOf: file)
        let json = try JSONDecoder().decode([String: [String: SigningIdentity]].self, from: data)
        #expect(json == ["signers": [app.path: next, copy.path: first]])
    }

    @Test func firstVerifiedTeamAndCertificateRenewalsAreAutomatic() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.apps.appending(path: "Studio.app")
        let file = box.root.appending(path: "signers.json")
        var history = try SigningHistory.load(from: file)
        history.record([app: TrustCheck(.developerID, signer: first)])
        try history.save(to: file)
        #expect(try SigningHistory.load(from: file)[app] == first)
        history.record([app: TrustCheck(.developerID, signer: next)])
        #expect(history[app] == first)
        let renewal = SigningIdentity(team: first.team, name: "Renamed Studio")
        history.record([app: TrustCheck(.developerID, signer: renewal, previous: first)])
        try history.save(to: file)
        #expect(try SigningHistory.load(from: file)[app] == renewal)
    }

    @Test func rememberingTheTeamDoesNotDismissADevelopmentWarning() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let (file, app, _) = try fixture(in: box)
        let shown = TrustCheck(.development, signer: next, previous: first)
        let confirmed = try await SigningHistory.remember(shown, for: app, in: file) { _, _ in shown }
        #expect(!confirmed.changed)
        #expect(confirmed.needsReview)
        #expect(confirmed.signature == .development)
    }

    @Test func unverifiedIdentitiesCannotBeRecordedOrConfirmed() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let (file, app, _) = try fixture(in: box)
        let shown = TrustCheck(.developerID, signer: next, previous: first)
        for signature in [TrustCheck.Signature.adHoc, .unsigned, .unverified, .invalid, .unavailable] {
            var history = SigningHistory()
            history.record([app: TrustCheck(signature, signer: next)])
            #expect(history[app] == nil)
            let rejected = TrustCheck(signature, signer: next, previous: first)
            #expect(!rejected.changed)
            await #expect(throws: SigningHistory.Conflict.app) {
                try await SigningHistory.remember(rejected, for: app, in: file) { _, _ in shown }
            }
            await #expect(throws: SigningHistory.Conflict.app) {
                try await SigningHistory.remember(shown, for: app, in: file) { _, _ in rejected }
            }
        }
        #expect(try SigningHistory.load(from: file)[app] == first)
    }

    @Test func aDifferentTeamAtConfirmationRequiresAnotherCheck() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let (file, app, _) = try fixture(in: box)
        let shown = TrustCheck(.developerID, signer: next, previous: first)
        await #expect(throws: SigningHistory.Conflict.app) {
            try await SigningHistory.remember(shown, for: app, in: file) { _, previous in
                TrustCheck(.developerID, signer: .init(team: "THIRDTEAM1", name: "Studio"), previous: previous)
            }
        }
        #expect(try SigningHistory.load(from: file)[app] == first)
    }

    @Test func staleScansAndConfirmationsCannotOverwriteAnotherDecision() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let (file, app, _) = try fixture(in: box)
        var stale = try SigningHistory.load(from: file)
        let shown = TrustCheck(.developerID, signer: next, previous: first)
        _ = try await SigningHistory.remember(shown, for: app, in: file) { _, _ in shown }
        let other = box.apps.appending(path: "Player.app")
        stale.record([other: TrustCheck(.appStore, signer: first)])
        #expect(throws: SigningHistory.Conflict.history) { try stale.save(to: file) }
        await #expect(throws: SigningHistory.Conflict.history) {
            try await SigningHistory.remember(shown, for: app, in: file) { _, _ in shown }
        }
        let final = try SigningHistory.load(from: file)
        #expect(final[app] == next)
        #expect(final[other] == nil)
    }

    @Test func corruptHistoryIsNeverReplaced() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let (file, app, _) = try fixture(in: box)
        var history = try SigningHistory.load(from: file)
        history.record([box.apps.appending(path: "Player.app"): TrustCheck(.appStore, signer: first)])
        let corrupt = Data("bad JSON".utf8)
        try corrupt.write(to: file)
        #expect(throws: DecodingError.self) { try history.save(to: file) }
        let shown = TrustCheck(.developerID, signer: next, previous: first)
        await #expect(throws: DecodingError.self) {
            try await SigningHistory.remember(shown, for: app, in: file) { _, _ in shown }
        }
        #expect(try Data(contentsOf: file) == corrupt)
    }

    @Test func aFailedWriteCanBeRetriedWithoutLosingTheRecord() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.apps.appending(path: "Studio.app")
        let blocked = try box.touch("A regular file", in: box.root)
        var history = SigningHistory()
        history.record([app: TrustCheck(.developerID, signer: first)])
        #expect(throws: CocoaError.self) { try history.save(to: blocked.appending(path: "signers.json")) }
        #expect(try Data(contentsOf: blocked) == Data("x".utf8))
        let file = box.root.appending(path: "signers.json")
        try history.save(to: file)
        #expect(try SigningHistory.load(from: file)[app] == first)
    }

    @Test func cancellationLeavesTheWarningIntact() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let (file, app, _) = try fixture(in: box)
        let shown = TrustCheck(.developerID, signer: next, previous: first)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await SigningHistory.remember(shown, for: app, in: file) { _, _ in shown }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try SigningHistory.load(from: file)[app] == first)
    }
}
