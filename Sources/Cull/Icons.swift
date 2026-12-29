import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Each app's icon, drawn once at the size it is shown and kept. The system hands back an icon
/// with every size up to 1024 pixels; drawing that directly keeps megabytes per app in memory.
@MainActor
enum Icons {
    private struct Key: Hashable {
        let url: URL
        let pixels: Int
    }

    private static var cache: [Key: CGImage] = [:]
    /// Icons handed in rather than read from an app on disk: the made-up apps in pictures.
    private static var supplied: [URL: NSImage] = [:]
    private static let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2

    /// The icon for display at `points` wide.
    static func image(for url: URL, points: CGFloat) -> Image {
        guard let bitmap = bitmap(for: url, points: points) else { return Image(nsImage: NSImage()) }
        return Image(decorative: bitmap, scale: scale)
    }

    static func bitmap(for url: URL, points: CGFloat) -> CGImage? {
        // A few fixed sizes, so a window resize does not redraw every icon.
        let wanted = Int((points * scale).rounded(.up))
        let key = Key(url: url, pixels: [32, 64, 128, 256].first { $0 >= wanted } ?? 512)
        if let ready = cache[key] { return ready }
        // A path with nothing at it (the tour's example app) gets the system's plain app icon.
        let drawn = autoreleasepool {
            let icon = supplied[url] ?? (FileManager.default.fileExists(atPath: url.path)
                ? NSWorkspace.shared.icon(forFile: url.path) : NSWorkspace.shared.icon(for: .applicationBundle))
            return draw(icon, pixels: key.pixels)
        }
        cache[key] = drawn
        return drawn
    }

    static func use(_ icon: NSImage, for url: URL) {
        supplied[url] = icon
    }

    /// Forgets icons for apps that are no longer installed.
    static func keep(_ urls: Set<URL>) {
        cache = cache.filter { urls.contains($0.key.url) }
    }

    /// `icon` as a square bitmap, `pixels` on a side.
    static func draw(_ icon: NSImage, pixels: Int) -> CGImage? {
        guard let context = context(pixels) else { return nil }
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        graphics.imageInterpolation = .high
        icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// `bitmap` shrunk to `side` by `side` pixels, as premultiplied RGBA bytes, top row first.
    static func sample(_ bitmap: CGImage, side: Int) -> [UInt8]? {
        guard let context = context(side), let bytes = context.data else { return nil }
        context.interpolationQuality = .high
        context.draw(bitmap, in: CGRect(x: 0, y: 0, width: side, height: side))
        return Array(UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt8.self), count: side * side * 4))
    }

    private static func context(_ pixels: Int) -> CGContext? {
        CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
}
