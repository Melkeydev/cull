import CoreGraphics

public enum Swarm {
    /// Centres for circles that each want a given x. Larger circles get first choice.
    /// Sideways motion costs three times as much as vertical motion.
    public static func place(_ wanted: [(x: Double, radius: Double)], in bounds: CGRect, gap: Double = 4) -> [CGPoint] {
        var centers = wanted.map { CGPoint(x: $0.x, y: bounds.midY) }
        guard !wanted.isEmpty, bounds.width > 0, bounds.height > 0 else { return centers }

        // Visit nearby columns and rows first. Sorting the axes separately avoids making
        // and sorting every possible (x, y) pair for each resize or batch of app sizes.
        func offsets(_ length: CGFloat) -> [CGFloat] {
            stride(from: -length, through: length, by: 5).sorted {
                (abs($0), $0) < (abs($1), $1)
            }
        }
        let columns = offsets(bounds.width)
        let rows = offsets(bounds.height)
        var placed: [Int] = []
        var obstacles: [(y: CGFloat, squared: CGFloat)] = []
        for index in wanted.indices.sorted(by: { (wanted[$0].radius, $1) > (wanted[$1].radius, $0) }) {
            let radius = wanted[index].radius
            let home = min(max(wanted[index].x, bounds.minX + radius), max(bounds.minX + radius, bounds.maxX - radius))
            var best: (cost: CGFloat, dx: CGFloat, dy: CGFloat)?
            for dx in columns {
                let cost = abs(dx) * 3
                if let best, cost > best.cost { break }
                let x = home + dx
                guard x - radius >= bounds.minX, x + radius <= bounds.maxX else { continue }

                // Only circles reaching this column can block a row in it.
                obstacles.removeAll(keepingCapacity: true)
                for other in placed {
                    let distance = radius + wanted[other].radius + gap
                    let horizontal = x - centers[other].x
                    if abs(horizontal) < distance {
                        obstacles.append((centers[other].y, distance * distance - horizontal * horizontal))
                    }
                }
                for dy in rows {
                    let rank = (cost + abs(dy), dx, dy)
                    if let best, rank >= best { break }
                    let y = bounds.midY + dy
                    guard y - radius >= bounds.minY, y + radius <= bounds.maxY else { continue }
                    if obstacles.contains(where: { (y - $0.y) * (y - $0.y) < $0.squared }) { continue }
                    best = rank
                    break
                }
            }
            centers[index] = CGPoint(x: home + (best?.dx ?? 0), y: bounds.midY + (best?.dy ?? 0))
            placed.append(index)
        }
        return centers
    }
}
