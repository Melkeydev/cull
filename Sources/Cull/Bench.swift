import AppKit
import CullCore
import SwiftUI

/// `Cull --bench`: times the work the app does on this Mac and prints it. Read-only. It draws the
/// first screen offscreen, so the launch figure covers everything but putting a window up. Memory
/// is not reported: drawing offscreen costs more of it than the real window does.
@MainActor
enum Bench {
    static func run() {
        let clock = ContinuousClock()
        let startup = Date.now.timeIntervalSince(processStart())
        // Before AppKit starts: after that macOS counts a process with no window as a background
        // app and gives it less of the processor, which the real app, in front, does not suffer.
        let scanner = AppScanner()
        var scans = (0..<5).map { _ in clock.measure { _ = scanner.scan() } }
        // The first has nothing warmed up for it; after `sudo purge` or a restart it is the cold scan.
        let first = scans[0]
        scans.sort()
        let discoveries = (0..<5).map { _ in clock.measure { _ = scanner.discover() } }.sorted()

        NSApplication.shared.setActivationPolicy(.accessory)
        Task {
            // What a launch costs: the scan, then laying out and drawing the first screen.
            let model = AppModel()
            model.animates = false
            model.isWelcoming = false
            model.activity = nil
            var pending = 0
            let start = clock.now
            let screen = await clock.measure {
                await model.scan()
                pending = model.apps.filter(\.isSizePending).count
                draw(ContentView(model: model), CGSize(width: 1100, height: 720))
            }
            let launch = startup + seconds(screen)
            await model.sizeTask?.value
            let complete = clock.now - start
            let rescan = await clock.measure {
                await model.scan()
                await model.sizeTask?.value
            }
            let reused = model.apps.filter { $0.sizeState == .cached }.count
            let unavailable = model.apps.filter { !$0.hasSize }.count

            // The review step for the five largest unused apps: find their leftovers, size them.
            model.selection = Set(model.idle.filter { $0.usage != .running }.sorted { $0.size > $1.size }.prefix(5).map(\.id))
            let review = await clock.measure { await model.review() }
            let leftovers = model.plan?.entries.reduce(0) { $0 + $1.items.count } ?? 0

            let binary = (try? FileManager.default.attributesOfItem(atPath: CommandLine.arguments[0])[.size] as? Int64) ?? 0
            print("""
                Cull on this Mac, \(model.apps.count) apps
                  Launch to first screen   \(milliseconds(launch))   discovery, layout and first draw, \(pending) pending sizes
                  Window and sizes         \(milliseconds(complete))   first scan through background completion
                  Rescan and sizes         \(milliseconds(rescan))   \(reused) sizes reused, \(unavailable) unavailable
                  Discovery alone          \(milliseconds(discoveries[discoveries.count / 2]))   median of \(discoveries.count)
                  First complete scan      \(milliseconds(first))   first in this process
                  Complete scan            \(milliseconds(scans[scans.count / 2]))   median of \(scans.count), no size cache
                  Review 5 largest         \(milliseconds(review))   \(leftovers) leftover items found and sized
                  Program on disk          \(binary.fileSize)
                """)
            exit(0)
        }
        NSApplication.shared.run()
    }

    private static func draw(_ view: some View, _ size: CGSize) {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: bitmap)
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    private static func milliseconds(_ duration: Duration) -> String {
        milliseconds(seconds(duration))
    }

    private static func milliseconds(_ seconds: TimeInterval) -> String {
        String(format: "%5.0f ms", seconds * 1000)
    }

    /// When the kernel started this process.
    private static func processStart() -> Date {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0 else { return .now }
        let start = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1e6)
    }
}
