import CoreGraphics
import Testing
@testable import CullCore

@Suite struct SwarmTests {
    let bounds = CGRect(x: 20, y: 40, width: 560, height: 400)

    /// Crowded at the near end and thin at the far end, like apps along a timeline.
    var wanted: [(x: Double, radius: Double)] {
        (0..<50).map { step -> (x: Double, radius: Double) in
            let x = 20 + Double(step * step % 23) * (step < 30 ? 6 : 24)
            let radius = 12 + 44 / Double(1 + step % 9)
            return (x, radius)
        }
    }

    @Test func nothingOverlapsOrLeavesTheBounds() {
        let centers = Swarm.place(wanted, in: bounds, gap: 6)
        for (a, first) in wanted.enumerated() {
            #expect(centers[a].x - first.radius >= bounds.minX && centers[a].x + first.radius <= bounds.maxX)
            #expect(centers[a].y - first.radius >= bounds.minY && centers[a].y + first.radius <= bounds.maxY)
            for (b, second) in wanted.enumerated() where b > a {
                let distance = hypot(centers[a].x - centers[b].x, centers[a].y - centers[b].y)
                #expect(distance >= first.radius + second.radius + 6 - 0.001, "circles \(a) and \(b) overlap")
            }
        }
    }

    @Test func aCircleWithRoomKeepsItsPlaceOnTheMiddleLine() {
        let centers = Swarm.place([(x: 300, radius: 20)], in: bounds)
        #expect(centers == [CGPoint(x: 300, y: bounds.midY)])
    }

    @Test func circlesWantingTheSameSpotStackBeforeTheySlide() {
        let centers = Swarm.place(Array(repeating: (x: 300.0, radius: 20.0), count: 5), in: bounds, gap: 4)
        #expect(centers.allSatisfy { $0.x == 300 })
        #expect(Set(centers.map(\.y)).count == 5)
    }

    @Test func equalCostPositionsPreferLeftThenAbove() {
        let points = Swarm.place(Array(repeating: (x: 50.0, radius: 10.0), count: 3),
                                 in: CGRect(x: 0, y: 0, width: 100, height: 60), gap: 5)
        #expect(points == [CGPoint(x: 50, y: 30), CGPoint(x: 35, y: 10), CGPoint(x: 35, y: 50)])
    }

    @Test func sameInputSameAnswer() {
        #expect(Swarm.place(wanted, in: bounds) == Swarm.place(wanted, in: bounds))
    }
}
