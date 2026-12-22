import AppKit
import CullCore
import SwiftUI
import Testing
@testable import Cull

/// Supply a private drag pasteboard to a real SwiftUI window without moving the user's mouse.
@MainActor
private final class SampleDrag: NSObject, NSDraggingInfo {
    var draggingDestinationWindow: NSWindow?
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggingLocation = NSPoint(x: 300, y: 350)
    var draggedImageLocation: NSPoint { draggingLocation }
    nonisolated var draggedImage: NSImage? { nil }
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource: Any? { nil }
    var draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    func resetSpringLoading() {}
    func slideDraggedImage(to screenPoint: NSPoint) {}
    override nonisolated func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }

    func enumerateDraggingItems(
        options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {
        var stop = ObjCBool(false)
        let items = draggingPasteboard.readObjects(forClasses: classArray, options: searchOptions) ?? []
        for (index, item) in items.enumerated() {
            guard let writer = item as? NSPasteboardWriting else { continue }
            block(NSDraggingItem(pasteboardWriter: writer), index, &stop)
            if stop.boolValue { return }
        }
    }
}

/// Requires a Mac with a window server. The default suite also works on headless builders.
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["CULL_UI_TESTS"] == "1"))
struct DropSmokeTests {
    private func destination(in view: NSView) -> NSView? {
        if !view.registeredDraggedTypes.isEmpty { return view }
        for child in view.subviews {
            if let target = destination(in: child) { return target }
        }
        return nil
    }

    @Test func droppingAnUnlistedAppOnlyInspectsIt() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let temp = FileManager.default.temporaryDirectory.appending(path: "drop-\(UUID().uuidString)")
        let app = temp.appending(path: "Studio Reel.app", directoryHint: .isDirectory)
        let contents = app.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let plist = try PropertyListEncoder().encode(["CFBundleIdentifier": "test.example.studio"])
        try plist.write(to: contents.appending(path: "Info.plist"))

        let model = AppModel(receiptStore: nil, preferences: nil)
        model.stage([])
        model.animates = false
        let host = NSHostingView(rootView: ContentView(model: model))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        for _ in 0..<100 where destination(in: host) == nil { try await Task.sleep(for: .milliseconds(20)) }
        let target = try #require(destination(in: host))
        let info = SampleDrag()
        info.draggingDestinationWindow = window
        defer { info.draggingPasteboard.releaseGlobally() }
        let item = NSPasteboardItem()
        try #require(item.setString(app.absoluteString, forType: .fileURL))
        try #require(info.draggingPasteboard.writeObjects([item]))
        try #require(!target.draggingEntered(info).isEmpty)
        try #require(target.prepareForDragOperation(info))
        try #require(target.performDragOperation(info))
        target.concludeDragOperation(info)
        for _ in 0..<100 where model.inspection == nil && model.inspectionProblem == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.inspection?.id.path == app.standardizedFileURL.path)
        #expect(model.inspection?.listed == false)
        #expect(model.selection.isEmpty)
        #expect(model.plan == nil)
        #expect(try Data(contentsOf: contents.appending(path: "Info.plist")) == plist)
        model.inspection = nil
    }
}
