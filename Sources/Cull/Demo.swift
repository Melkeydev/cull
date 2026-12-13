import AppKit
import CullCore

/// A made-up Mac, for pictures: invented apps with drawn icons, so a screenshot in the README
/// shows nobody's real apps. `Cull --snapshot <folder> --demo` draws every screen from it.
@MainActor
enum Demo {
    private struct Sample {
        let name: String
        let symbol: String
        /// Hue of the icon, 0 to 1; nil for a graphite one.
        let hue: Double?
        let megabytes: Int
        /// Days since it was last used. Zero is running now.
        let idle: Int
        var neverOpened = false
    }

    private static let samples = [
        Sample(name: "Fathom Browser", symbol: "globe", hue: 0.58, megabytes: 890, idle: 0),
        Sample(name: "Kiln Code", symbol: "chevron.left.forwardslash.chevron.right", hue: nil, megabytes: 620, idle: 0),
        Sample(name: "Harbor Mail", symbol: "envelope.fill", hue: 0.6, megabytes: 310, idle: 1),
        Sample(name: "Tessera Boards", symbol: "square.grid.2x2.fill", hue: 0.76, megabytes: 180, idle: 1),
        Sample(name: "Parley", symbol: "bubble.left.and.bubble.right.fill", hue: 0.38, megabytes: 240, idle: 2),
        Sample(name: "Quire Notes", symbol: "note.text", hue: 0.13, megabytes: 95, idle: 3),
        Sample(name: "Drydock", symbol: "shippingbox.fill", hue: 0.55, megabytes: 2300, idle: 5),
        Sample(name: "Sundial Timer", symbol: "clock.fill", hue: 0.07, megabytes: 40, idle: 6),
        Sample(name: "Ledger Leaf", symbol: "chart.bar.fill", hue: 0.33, megabytes: 210, idle: 11),
        Sample(name: "Paint Shed", symbol: "paintpalette.fill", hue: 0.9, megabytes: 1400, idle: 17),
        Sample(name: "Signal Tower", symbol: "antenna.radiowaves.left.and.right", hue: 0.47, megabytes: 130, idle: 23),
        Sample(name: "Wayfinder", symbol: "map.fill", hue: 0.28, megabytes: 320, idle: 38),
        Sample(name: "Lens Lab", symbol: "camera.aperture", hue: 0.98, megabytes: 1100, idle: 52),
        Sample(name: "Paper Plane", symbol: "paperplane.fill", hue: 0.53, megabytes: 150, idle: 64),
        Sample(name: "Sum Total", symbol: "sum", hue: nil, megabytes: 30, idle: 80),
        Sample(name: "Framewright", symbol: "film.fill", hue: 0.7, megabytes: 3600, idle: 105),
        Sample(name: "Wavelength", symbol: "waveform", hue: 0.83, megabytes: 900, idle: 128),
        Sample(name: "Hearth Games", symbol: "gamecontroller.fill", hue: 0.02, megabytes: 5200, idle: 150),
        Sample(name: "Lintel Build", symbol: "hammer.fill", hue: 0.62, megabytes: 260, idle: 166),
        Sample(name: "Studio Reel", symbol: "video.fill", hue: 0.74, megabytes: 5450, idle: 215),
        Sample(name: "Night Orrery", symbol: "moon.stars.fill", hue: 0.68, megabytes: 700, idle: 250),
        Sample(name: "Draft Table", symbol: "ruler.fill", hue: 0.57, megabytes: 1200, idle: 285),
        Sample(name: "Marginalia", symbol: "book.fill", hue: 0.09, megabytes: 340, idle: 320),
        Sample(name: "Tinker Box", symbol: "wrench.and.screwdriver.fill", hue: nil, megabytes: 85, idle: 345),
        Sample(name: "Query Bench", symbol: "cylinder.split.1x2.fill", hue: 0.12, megabytes: 343, idle: 400),
        Sample(name: "Mail Crate", symbol: "tray.full.fill", hue: 0.04, megabytes: 310, idle: 470),
        Sample(name: "Zip Tie", symbol: "doc.zipper", hue: 0.36, megabytes: 12, idle: 520),
        Sample(name: "Type Foundry", symbol: "textformat", hue: 0.5, megabytes: 96, idle: 640, neverOpened: true),
        Sample(name: "Snapgrid", symbol: "rectangle.split.2x2.fill", hue: 0.6, megabytes: 8, idle: 730),
        Sample(name: "Shell Shed", symbol: "terminal.fill", hue: nil, megabytes: 98, idle: 760),
        Sample(name: "Slidewright", symbol: "play.rectangle.fill", hue: 0.57, megabytes: 550, idle: 790, neverOpened: true),
        Sample(name: "Cutting Room", symbol: "scissors", hue: 0.78, megabytes: 3410, idle: 790, neverOpened: true),
    ]

    /// The invented apps, with their icons ready to draw.
    static func apps(now: Date = .now) -> [AppInfo] {
        samples.enumerated().map { index, sample in
            let url = url(sample.name)
            Icons.use(icon(sample), for: url)
            let date = now.addingTimeInterval(-Double(sample.idle) * 86_400)
            let usage: Usage = sample.idle == 0 ? .running
                : sample.neverOpened ? .never
                : index.isMultiple(of: 3) ? .activity(date) : .opened(date)
            return AppInfo(
                url: url, name: sample.name, bundleID: identifier(sample.name), version: "\(2 + index % 7).\(index % 10)",
                size: Int64(sample.megabytes) * 1_000_000, usage: usage,
                installed: sample.neverOpened ? date : date.addingTimeInterval(-200 * 86_400),
                isAppStore: sample.neverOpened, needsAdmin: sample.neverOpened)
        }
    }

    /// What reviewing `apps` would show: each with the kind of files an app leaves behind.
    static func plan(for apps: [AppInfo]) -> RemovalPlan {
        let kinds: [(folder: String, suffix: String, bytes: Int64)] = [
            ("Preferences", ".plist", 4_096), ("Caches", "", 48_300_000), ("Application Support", "", 212_000_000),
            ("Saved Application State", ".savedState", 57_000), ("HTTPStorages", "", 86_000),
        ]
        return RemovalPlan(entries: apps.enumerated().map { index, app in
            let items = kinds.enumerated().filter { ($0.offset + index) % 3 != 2 }.map { _, kind in
                let file = URL.libraryDirectory.appending(path: "\(kind.folder)/\(app.bundleID ?? app.name)\(kind.suffix)")
                return RemovalPlan.Item(
                    leftover: Leftover(url: file, category: kind.folder, isSystem: false), size: kind.bytes / Int64(index + 1))
            }
            return RemovalPlan.Entry(app: app, items: items)
        })
    }

    private static func url(_ name: String) -> URL { URL(filePath: "/Applications/\(name).app") }

    private static func identifier(_ name: String) -> String {
        "com.example." + name.lowercased().replacing(" ", with: "")
    }

    /// An icon in the shape macOS gives apps: a rounded tile in the sample's colour with a white symbol.
    private static func icon(_ sample: Sample) -> NSImage {
        NSImage(size: NSSize(width: 256, height: 256), flipped: false) { bounds in
            let tile = NSBezierPath(roundedRect: bounds.insetBy(dx: 25, dy: 25), xRadius: 47, yRadius: 47)
            let top = sample.hue.map { NSColor(hue: $0, saturation: 0.62, brightness: 0.97, alpha: 1) } ?? NSColor(white: 0.42, alpha: 1)
            let bottom = sample.hue.map { NSColor(hue: $0 + 0.03, saturation: 0.8, brightness: 0.66, alpha: 1) } ?? NSColor(white: 0.16, alpha: 1)
            NSGradient(starting: top, ending: bottom)?.draw(in: tile, angle: -90)
            let style = NSImage.SymbolConfiguration(pointSize: 88, weight: .semibold)
                .applying(.init(paletteColors: [.white]))
            if let symbol = NSImage(systemSymbolName: sample.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(style) {
                let size = symbol.size
                symbol.draw(in: NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height))
            }
            return true
        }
    }
}
