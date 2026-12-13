import CoreGraphics

public enum Swarm {
    /// Centres for circles that each want a given x. Every circle lands inside `bounds`, none
    /// overlap, and a circle gives up height before it gives up its place along x. Larger circles
    /// choose first, so they hold the middle line and smaller ones gather above and below.
    public static func place(_ wanted: [(x: Double, radius: Double)], in bounds: CGRect, gap: Double = 4) -> [CGPoint] {
        var centers = wanted.map { CGPoint(x: $0.x, y: bounds.midY) }
        guard bounds.width > 0, bounds.height > 0 else { return centers }

        // Every move a circle may make from where it wants to be, cheapest first. Sideways costs
        // three times as much as up or down.
        let step = 5.0
        var moves: [(dx: Double, dy: Double, cost: Double)] = []
        for dx in stride(from: -bounds.width, through: bounds.width, by: step) {
            for dy in stride(from: -bounds.height, through: bounds.height, by: step) {
                moves.append((dx, dy, abs(dx) * 3 + abs(dy)))
            }
        }
        moves.sort { ($0.cost, $0.dx, $0.dy) < ($1.cost, $1.dx, $1.dy) }

        var placed: [Int] = []
        for index in wanted.indices.sorted(by: { (wanted[$0].radius, $1) > (wanted[$1].radius, $0) }) {
            let radius = wanted[index].radius
            let home = min(max(wanted[index].x, bounds.minX + radius), max(bounds.minX + radius, bounds.maxX - radius))
            centers[index].x = home
            for move in moves {
                let (x, y) = (home + move.dx, bounds.midY + move.dy)
                guard x - radius >= bounds.minX, x + radius <= bounds.maxX,
                      y - radius >= bounds.minY, y + radius <= bounds.maxY else { continue }
                let isTaken = placed.contains {
                    hypot(x - centers[$0].x, y - centers[$0].y) < radius + wanted[$0].radius + gap
                }
                if !isTaken {
                    centers[index] = CGPoint(x: x, y: y)
                    break
                }
            }
            placed.append(index)
        }
        return centers
    }
}
