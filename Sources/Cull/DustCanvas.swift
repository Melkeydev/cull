import CullCore
import SwiftUI

/// Draws what a `Dust` holds, and keeps redrawing only while something is still moving.
struct DustCanvas<Wake: Equatable>: View {
    let dust: Dust
    var animates = true
    /// Changes whenever the picture has somewhere new to go.
    let wake: Wake
    var emphasis: (AppInfo) -> Double = { _ in 1 }
    /// How crumbled each icon should end up, from 0 (whole) to 1 (gone).
    let target: (AppInfo) -> Double
    @State private var isAwake = false

    var body: some View {
        let _ = animates ? () : dust.settle(at: target)
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !isAwake)) { timeline in
            let pieces = dust.pieces(emphasis: emphasis)
            Canvas { context, _ in
                for piece in pieces {
                    context.opacity = piece.opacity
                    if let intact = piece.intact {
                        context.drawLayer { layer in
                            layer.clip(to: intact)
                            layer.draw(piece.image, in: piece.rect)
                        }
                    } else {
                        context.draw(piece.image, in: piece.rect)
                    }
                }
                context.opacity = 1
                for piece in pieces {
                    for speck in piece.specks { context.fill(Path(speck.rect), with: .color(speck.color)) }
                }
            }
            .onChange(of: timeline.date) { isAwake = dust.advance(toward: target) }
        }
        .onAppear { isAwake = true }
        .onChange(of: wake) { isAwake = true }
    }
}

/// One app's icon on its own, crumbling to `amount`: 0 is whole, 1 is gone. The dust it sheds
/// drifts past the icon's own square, to the right.
struct CrumbleIcon: View {
    let app: AppInfo
    let side: CGFloat
    let amount: Double
    var animates = true
    @State private var dust = Dust()

    var body: some View {
        let _ = dust.hold([Placed(app: app, rect: CGRect(x: 0, y: side / 2, width: side, height: side))])
        Color.clear
            .frame(width: side, height: side)
            .overlay(alignment: .topLeading) {
                DustCanvas(dust: dust, animates: animates, wake: amount) { _ in amount }
                    .frame(width: side * 2.5, height: side * 2)
                    .offset(y: -side / 2)
                    .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
    }
}
