import AppKit
import CullCore
import SwiftUI

/// Where an idle time sits along the timeline, from 0 (today) to 1 (three years or more).
/// Logarithmic, then eased, so a week, a month, six months and two years are each visibly apart.
enum TimeScale {
    static func position(days: Int) -> Double {
        pow(min(1, log(1 + Double(max(0, days))) / log(1096)), 1.25)
    }
}

/// One app on the timeline: its icon's square.
struct Placed: Identifiable {
    let app: AppInfo
    let rect: CGRect
    var id: URL { app.url }
}

/// Draws each app's icon, and shows how it has weathered when asked to. An app used this week
/// stays whole. The longer one has sat unused, the more of its icon breaks off, from the trailing
/// edge, into specks that drift down the timeline and take on the heat of its age.
@MainActor
final class Dust {
    /// What to draw for one app this frame.
    struct Piece {
        let image: Image
        let rect: CGRect
        /// The part of the icon still standing; nil when all of it is.
        let intact: Path?
        let opacity: Double
        var specks: [(rect: CGRect, color: Color)] = []
    }

    /// One square of an icon, small enough to break off on its own.
    private struct Cell {
        let column: Int
        let row: Int
        let red: Double
        let green: Double
        let blue: Double
        let alpha: Double
        /// When this cell lets go, from about 0 (first) to 1 (last).
        let order: Double
        /// How far it travels once loose, and how far it rises or sinks, relative to its neighbours.
        let drift: Double
        let lift: Double
    }

    private struct Sprite {
        let side: Int
        let cells: [Cell]
        let image: Image
    }

    private struct Key: Equatable {
        let apps: [AppInfo]
        let days: [Int]
        let plot: CGRect
    }

    private var key: Key?
    private var placed: [Placed] = []
    private var sprites: [URL: Sprite] = [:]
    /// How crumbled each icon is drawn right now, easing toward where it should be.
    private var shown: [URL: Double] = [:]

    /// How much of an icon has gone: nothing within a week, two thirds at three years, so that
    /// even the oldest app keeps enough of its icon to be known by.
    static func dissolve(days: Int) -> Double {
        let age = min(1, log(1 + Double(max(0, days))) / log(1096))
        let week = log(8.0) / log(1096.0)
        return pow(max(0, (age - week) / (1 - week)), 1.15) * 0.66
    }

    /// Puts each app where it was last used, its icon sized by the space it takes.
    func place(_ apps: [AppInfo], in plot: CGRect) -> [Placed] {
        let new = Key(apps: apps, days: apps.map { $0.idleDays() }, plot: plot)
        guard new != key else { return placed }
        key = new
        let largest = Double(max(1, apps.lazy.filter(\.hasSize).map(\.size).max() ?? 1))
        let tallest = min(112, plot.height * 0.3, plot.width * 0.17)
        let sides = apps.map { $0.hasSize ? max(24, (Double($0.size) / largest).squareRoot() * tallest) : 24 }
        let wanted = zip(new.days, sides).map { days, side in
            (x: plot.minX + TimeScale.position(days: days) * plot.width, radius: side / 2)
        }
        let centers = Swarm.place(wanted, in: plot, gap: 7)
        placed = zip(apps, zip(centers, sides)).map { app, spot in
            Placed(app: app, rect: CGRect(
                x: spot.0.x - spot.1 / 2, y: spot.0.y - spot.1 / 2, width: spot.1, height: spot.1))
        }
        if !shown.isEmpty || !sprites.isEmpty {
            let ids = Set(apps.map(\.id))
            shown = shown.filter { ids.contains($0.key) }
            sprites = sprites.filter { ids.contains($0.key) }
        }
        return placed
    }

    /// Shows these icons exactly where they are given, instead of laying apps out along the timeline.
    func hold(_ items: [Placed]) {
        key = nil
        placed = items
    }

    /// Moves every icon a step toward how crumbled it should be. Returns false once all are there.
    func advance(toward target: (AppInfo) -> Double) -> Bool {
        var isMoving = false
        for item in placed {
            let goal = target(item.app)
            let now = shown[item.id] ?? 0
            if goal == 0 && now == 0 { continue }
            // Breaking up is slow enough to watch; coming back together is quick.
            let next = abs(goal - now) < 0.004 ? goal : now + (goal - now) * (goal > now ? 0.07 : 0.16)
            if next == 0 {
                shown.removeValue(forKey: item.id)
                sprites.removeValue(forKey: item.id)
            } else {
                shown[item.id] = next
            }
            if next != goal { isMoving = true }
        }
        return isMoving
    }

    /// Jumps straight to the finished picture, for when nothing can animate.
    func settle(at target: (AppInfo) -> Double) {
        for item in placed { shown[item.id] = target(item.app) }
    }

    func pieces(emphasis: (AppInfo) -> Double) -> [Piece] {
        placed.map { item in
            let amount = shown[item.id] ?? 0
            let opacity = emphasis(item.app)
            // Sampling every pixel for the dust effect is only needed on hover.
            guard amount > 0.004 else {
                let image = Icons.image(for: item.app.url, points: item.rect.width)
                return Piece(image: image, rect: item.rect, intact: nil, opacity: opacity)
            }
            let sprite = sprite(for: item)
            let side = item.rect.width
            let cell = side / CGFloat(sprite.side)
            // Cells whose turn comes before the front have let go.
            let front = amount * 1.25 - 0.125
            let heat = Theme.heatComponents(idleDays: item.app.idleDays())
            var intact = Path()
            var specks: [(rect: CGRect, color: Color)] = []
            for part in sprite.cells {
                let home = CGRect(
                    x: item.rect.minX + CGFloat(part.column) * cell, y: item.rect.minY + CGFloat(part.row) * cell,
                    width: cell, height: cell)
                let loose = front - part.order
                guard loose > 0 else {
                    intact.addRect(home.insetBy(dx: -0.2, dy: -0.2))
                    continue
                }
                // A loose speck shrinks, fades and takes on the heat of the app's age as it goes.
                let fade = max(0, 1 - loose / 0.95)
                let size = min(cell, 2.4) * (0.45 + 0.4 * fade)
                let warm = min(0.9, 0.3 + loose * 1.3)
                specks.append((
                    CGRect(
                        x: home.midX + side * (0.05 + 0.85 * pow(loose, 1.3)) * part.drift - size / 2,
                        y: home.midY + side * loose * part.lift - size / 2, width: size, height: size),
                    Color(
                        .sRGB, red: part.red + (min(1, heat.red * 1.4) - part.red) * warm,
                        green: part.green + (min(1, heat.green * 1.4) - part.green) * warm,
                        blue: part.blue + (min(1, heat.blue * 1.4) - part.blue) * warm,
                        opacity: part.alpha * (0.1 + 0.8 * fade) * opacity)
                ))
            }
            return Piece(image: sprite.image, rect: item.rect, intact: intact, opacity: opacity, specks: specks)
        }
    }

    /// The app whose icon is under a point, the smallest if several are.
    func app(at point: CGPoint) -> AppInfo? {
        placed.lazy.filter { $0.rect.insetBy(dx: -3, dy: -3).contains(point) }
            .min { $0.rect.width < $1.rect.width }?.app
    }

    private func sprite(for item: Placed) -> Sprite {
        let side = min(46, max(9, Int(item.rect.width / 2.6)))
        if let ready = sprites[item.id], ready.side == side { return ready }
        let bitmap = Icons.bitmap(for: item.app.url, points: item.rect.width)
        var generator = Seeded(state: item.app.url.path.unicodeScalars.reduce(UInt64(17)) { $0 &* 31 &+ UInt64($1.value) })
        var cells: [Cell] = []
        if let pixels = bitmap.flatMap({ Icons.sample($0, side: side) }) {
            for row in 0..<side {
                for column in 0..<side {
                    let offset = (row * side + column) * 4
                    let alpha = Double(pixels[offset + 3]) / 255
                    guard alpha > 0.2 else { continue }
                    // The trailing edge goes first, the top a little before the bottom.
                    let across = (Double(column) + 0.5) / Double(side)
                    let down = (Double(row) + 0.5) / Double(side)
                    cells.append(Cell(
                        column: column, row: row,
                        red: Double(pixels[offset]) / 255 / alpha, green: Double(pixels[offset + 1]) / 255 / alpha,
                        blue: Double(pixels[offset + 2]) / 255 / alpha, alpha: alpha,
                        order: 1 - (0.78 * across + 0.22 * (1 - down)) + .random(in: -0.125...0.125, using: &generator),
                        drift: .random(in: 0.5...1.5, using: &generator),
                        lift: .random(in: -0.46...0.2, using: &generator)))
                }
            }
        }
        let sprite = Sprite(side: side, cells: cells, image: Icons.image(for: item.app.url, points: item.rect.width))
        sprites[item.id] = sprite
        return sprite
    }
}

/// A fixed sequence, so an icon breaks up the same way every launch.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
