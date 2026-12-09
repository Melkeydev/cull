import CoreGraphics
import Testing
@testable import CullCore

@Suite struct TreemapTests {
    let bounds = CGRect(x: 10, y: 20, width: 600, height: 400)

    @Test func tilesFillTheBoundsInProportionWithoutOverlapping() {
        let weights: [Double] = [5450, 4030, 3410, 1810, 1550, 1070, 978, 643, 0, 97, 8, 0.004]
        let rects = Treemap.layout(weights, in: bounds)
        let total = weights.reduce(0, +)
        #expect(rects.count == weights.count)

        for (weight, rect) in zip(weights, rects) {
            let expected = weight / total * Double(bounds.width * bounds.height)
            #expect(abs(Double(rect.width * rect.height) - expected) < 0.01)
            #expect(bounds.insetBy(dx: -0.001, dy: -0.001).contains(rect) || weight == 0)
        }
        for (index, rect) in rects.enumerated() {
            for other in rects[(index + 1)...] {
                let overlap = rect.intersection(other)
                #expect(overlap.isNull || overlap.width * overlap.height < 0.001)
            }
        }
    }

    @Test func largeTilesStayCloseToSquare() {
        let rects = Treemap.layout([6, 6, 4, 3, 2, 2, 1], in: CGRect(x: 0, y: 0, width: 600, height: 400))
        for rect in rects {
            #expect(max(rect.width / rect.height, rect.height / rect.width) < 3)
        }
    }

    @Test func emptyInputsProduceEmptyRects() {
        #expect(Treemap.layout([], in: bounds).isEmpty)
        #expect(Treemap.layout([0, 0], in: bounds) == [.zero, .zero])
        #expect(Treemap.layout([1, 2], in: .zero) == [.zero, .zero])
    }
}
