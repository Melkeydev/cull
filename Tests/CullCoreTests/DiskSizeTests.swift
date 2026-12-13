import Foundation
import Testing
@testable import CullCore

@Suite struct DiskSizeTests {
    private func allocated(_ url: URL) throws -> Int64 {
        Int64(try url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize ?? 0)
    }

    @Test func aFolderIsTheSumOfItsFilesAndLinksAreNotFollowed() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let folder = sandbox.root.appending(path: "Sized")
        try FileManager.default.createDirectory(at: folder.appending(path: "Deep/Deeper"), withIntermediateDirectories: true)
        let big = folder.appending(path: "Deep/Deeper/big")
        let small = folder.appending(path: "small")
        try Data(repeating: 7, count: 300_000).write(to: big)
        try Data(repeating: 7, count: 10).write(to: small)
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "link"), withDestinationURL: big)

        #expect(try DiskSize.of(big) == allocated(big))
        #expect(try DiskSize.of(folder) == allocated(big) + allocated(small))
        #expect(DiskSize.of(folder.appending(path: "missing")) == 0)
    }

    @Test func sizingManyAtOnceKeepsTheirOrder() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let files = try (1...40).map { index -> URL in
            let url = sandbox.root.appending(path: "file-\(index)")
            try Data(repeating: 7, count: index * 20_000).write(to: url)
            return url
        }
        #expect(DiskSize.of(files) == files.map { DiskSize.of($0) })
        #expect(DiskSize.of(files).last! > DiskSize.of(files).first!)
    }
}
