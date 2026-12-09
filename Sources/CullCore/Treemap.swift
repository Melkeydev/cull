import CoreGraphics

public enum Treemap {
    /// Tiles `bounds` with one rectangle per weight, in the order given, each with an area
    /// proportional to its weight and as close to square as the squarified algorithm gets it.
    /// Weights of zero or less get an empty rectangle.
    public static func layout(_ weights: [Double], in bounds: CGRect) -> [CGRect] {
        var rects = [CGRect](repeating: .zero, count: weights.count)
        let total = weights.filter { $0 > 0 }.reduce(0, +)
        guard total > 0, bounds.width > 0, bounds.height > 0 else { return rects }

        let scale = Double(bounds.width * bounds.height) / total
        let order = weights.indices.filter { weights[$0] > 0 }.sorted { weights[$0] > weights[$1] }
        func area(_ position: Int) -> Double { weights[order[position]] * scale }

        var free = bounds
        var start = 0
        while start < order.count {
            // A row runs along the shorter side. Keep adding tiles while its worst aspect ratio improves.
            let side = Double(min(free.width, free.height))
            var end = start + 1
            var sum = area(start)
            var worst = worstRatio(sum: sum, largest: area(start), smallest: area(start), side: side)
            while end < order.count {
                let candidate = worstRatio(sum: sum + area(end), largest: area(start), smallest: area(end), side: side)
                if candidate > worst { break }
                sum += area(end)
                worst = candidate
                end += 1
            }

            let thickness = CGFloat(sum / side)
            let isWide = free.width >= free.height
            var offset: CGFloat = 0
            for position in start..<end {
                let length = CGFloat(area(position)) / thickness
                rects[order[position]] = isWide
                    ? CGRect(x: free.minX, y: free.minY + offset, width: thickness, height: length)
                    : CGRect(x: free.minX + offset, y: free.minY, width: length, height: thickness)
                offset += length
            }
            free = free.divided(atDistance: thickness, from: isWide ? .minXEdge : .minYEdge).remainder
            start = end
        }
        return rects
    }

    private static func worstRatio(sum: Double, largest: Double, smallest: Double, side: Double) -> Double {
        let sideSquared = side * side
        return max(sideSquared * largest / (sum * sum), sum * sum / (sideSquared * smallest))
    }
}
