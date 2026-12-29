import Foundation
import Security
import Testing
@testable import CullCore

@Suite struct TrustTests {
    let first = SigningIdentity(team: "A123", name: "Studio")
    let other = SigningIdentity(team: "B456", name: "Studio")

    @Test func firstCheckAndCertificateRenewalAreNotChanges() {
        let original = TrustCheck(.developerID, signer: first)
        #expect(!original.changed)
        #expect(!original.needsReview)
        let renewal = SigningIdentity(team: first.team, name: "New company name")
        #expect(!TrustCheck(.developerID, signer: renewal, previous: first).changed)
        let changed = TrustCheck(.developerID, signer: other, previous: first, notarized: true)
        #expect(changed.changed)
        #expect(changed.needsReview)
        #expect(changed.label == "Signer changed")
        #expect(changed.reviewPriority > TrustCheck(.adHoc).reviewPriority)
        #expect(TrustCheck(.invalid).reviewPriority > TrustCheck(.unsigned).reviewPriority)
    }

    @Test func separatesTheDeveloperNameFromTheCertificateTypeAndTeam() {
        let subject = "Developer ID Application: Studio (A123)"
        #expect(SigningIdentity.developer(team: "A123", subject: subject) == first)
        #expect(SigningIdentity.developer(team: "B456", subject: subject).name == "Studio (A123)")
        #expect(SigningIdentity.developer(team: "A123", subject: nil).name == "Team A123")
    }

    @Test func notarizationNeedsPositiveEvidence() {
        let signed = TrustCheck(.developerID, signer: first)
        #expect(signed.label == "Signed")
        #expect(signed.notarizationText == "Unconfirmed offline")
        #expect(TrustCheck(.developerID, signer: first, notarized: true).label == "Notarized")
        #expect(TrustCheck(.appStore, signer: first).notarizationText == "Not required")
        for type in [TrustCheck.Signature.adHoc, .unsigned, .unavailable, .invalid, .unverified, .development] {
            #expect(TrustCheck(type).needsReview)
        }
    }

    @Test func localHistorySurvivesUpdatesAndFailuresWithoutMixingCopies() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let file = box.root.appending(path: "Cull/signers.json")
        let url = try box.makeApp("Test.app", bundleID: "com.example.test")
        let copy = try box.makeApp("Build/Test.app", bundleID: "com.example.test")
        var history = try SigningHistory.load(from: file)
        #expect(history[url] == nil)
        history.record([url: TrustCheck(.developerID, signer: first), copy: TrustCheck(.appStore, signer: other)])
        try history.save(to: file)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        var loaded = try SigningHistory.load(from: file)
        loaded.record([url: TrustCheck(.unavailable), copy: TrustCheck(.unsigned)])
        #expect(loaded[url] == first)
        #expect(loaded[copy] == other)
        #expect(TrustCheck(.developerID, signer: other, previous: loaded[url]).changed)
        try Data("invalid".utf8).write(to: file)
        #expect(throws: DecodingError.self) { try SigningHistory.load(from: file) }
    }

    @Test func macOSRecognisesItsOwnSignature() {
        let system = TrustCheck.inspect(URL(fileURLWithPath: "/usr/bin/true"))
        #expect(system.signature == .apple)
        #expect(system.signer?.name == "Apple")
        #expect(!system.needsReview)
    }

    @Test func missingFilesAreNotReportedAsUnsignedOrInvalid() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let missing = TrustCheck.inspect(box.root.appending(path: "Missing.app"))
        #expect(missing.signature == .unavailable)
        #expect(TrustCheck.failure(errSecCSUnsigned, previous: nil).signature == .unsigned)
        #expect(TrustCheck.failure(errSecCSBadResource, previous: nil).signature == .invalid)
        #expect(TrustCheck.failure(errSecCSBadNestedCode, previous: nil).signature == .invalid)
        #expect(TrustCheck.failure(errSecCSSignatureUntrusted, previous: nil).signature == .unverified)
    }

    @Test func checksAThrowawayBundleWithoutRunningIt() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try box.makeApp("Sample.app", bundleID: "com.example.sample")
        let contents = app.appending(path: "Contents")
        let info = contents.appending(path: "Info.plist")
        let plist = ["CFBundleIdentifier": "com.example.sample", "CFBundleExecutable": "Sample", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: info)
        let executable = try box.touch("MacOS/Sample", in: contents)
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let resource = try box.touch("Resources/Example.txt", in: contents)
        #expect(TrustCheck.inspect(app).signature == .unsigned)
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--sign", "-", app.path]
        try sign.run()
        sign.waitUntilExit()
        try #require(sign.terminationStatus == 0)
        let result = TrustCheck.inspect(app)
        #expect(result.signature == .adHoc)
        #expect(result.signer == nil)
        try Data("changed after signing".utf8).write(to: resource)
        #expect(TrustCheck.inspect(app).signature == .invalid)
    }

    @Test func checksEveryPathEvenWithoutVersionOrBundleID() async {
        let apps = ["Main", "Other"].map { AppInfo(url: URL(fileURLWithPath: "/\($0).app"), name: $0, bundleID: nil) }
        let results = Results()
        await TrustScanner.scan(apps, history: SigningHistory(), inspect: { _, _ in TrustCheck(.adHoc) }) { url, _ in
            await results.add(url)
        }
        #expect(await results.urls == Set(apps.map(\.id)))
    }

    @Test func cancellingStopsDelivery() async {
        let apps = (1...10).map { AppInfo(url: URL(fileURLWithPath: "/\($0).app"), name: "Sample", bundleID: nil) }
        let results = Results()
        let task = Task {
            await TrustScanner.scan(apps, history: SigningHistory(), inspect: { _, _ in TrustCheck(.adHoc) }) { url, _ in
                await results.add(url)
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        await task.value
        #expect(await results.urls.count == 1)
    }

    @Test func batchesKeepEveryCopyAndRepeatVerificationOnRescan() async {
        let apps = (1...25).map { AppInfo(url: URL(fileURLWithPath: "/\($0).app"), name: "Same", bundleID: "org.test") }
        for signature in [TrustCheck.Signature.developerID, .unsigned] {
            let results = Results()
            await TrustScanner.scanBatches(apps, history: SigningHistory(), inspect: { _, _ in TrustCheck(signature) }) { batch in
                #expect((1...12).contains(batch.count))
                for (url, result) in batch {
                    #expect(result.signature == signature)
                    await results.add(url)
                }
            }
            #expect(await results.urls == Set(apps.map(\.id)))
        }
    }

    private actor Results {
        var urls: Set<URL> = []
        func add(_ url: URL) { urls.insert(url) }
    }
}
