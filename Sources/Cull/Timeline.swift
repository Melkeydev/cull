import CullCore
import SwiftUI

/// The centrepiece: a timeline running from today on the left to years ago on the right. Each app
/// sits at the moment it was last used, its icon as large as the space it takes. Point at one and
/// it crumbles as far as its age has earned. A cut line marks how long counts as unused; drag it,
/// and everything past it is a candidate.
struct Timeline: View {
    @Bindable var model: AppModel
    @State private var dust = Dust()

    /// Everything that can change how an icon is drawn.
    private struct Wake: Equatable {
        let hovered: URL?
        let selection: Set<URL>
        let apps: [AppInfo]
    }

    var body: some View {
        GeometryReader { proxy in
            let plot = CGRect(x: 20, y: 52, width: proxy.size.width - 64, height: proxy.size.height - 96)
            let apps = model.timelineApps
            let placed = dust.place(apps, in: plot)
            let cut = plot.minX + TimeScale.position(days: model.filter.days) * plot.width
            let showCut = model.mode == .unused && !model.isSearching
            ZStack(alignment: .topLeading) {
                ground(cut: showCut ? cut : nil, plot: plot)
                DustCanvas(
                    dust: dust, animates: model.animates,
                    wake: Wake(hovered: model.hovered, selection: model.selection, apps: apps),
                    emphasis: model.emphasis, target: model.crumble)
                ForEach(placed) { marks(for: $0) }
                axis(plot: plot, height: proxy.size.height)
                if showCut { cutLine(at: cut, plot: plot, width: proxy.size.width) }
                if let item = placed.first(where: { $0.id == model.hovered }) { note(for: item, in: proxy.size) }
            }
            .coordinateSpace(name: "timeline")
            .contentShape(.rect)
            .onContinuousHover { phase in
                let id: URL? = if case .active(let point) = phase { dust.app(at: point)?.id } else { nil }
                if model.hovered != id { model.hovered = id }
            }
            .gesture(SpatialTapGesture().onEnded { tap in
                guard let app = dust.app(at: tap.location) else { return }
                if model.mode == .unused {
                    model.activate(app)
                } else {
                    model.detail = app
                }
            })
        }
        .clipShape(.rect(cornerRadius: Theme.radius))
        .overlay { RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.border) }
        // The list beside the timeline holds the same apps and actions in a form VoiceOver can read.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Timeline of when each app was last used")
    }

    /// The ground the apps sit on: the heat of age rising to the right, stronger past the cut.
    private func ground(cut: CGFloat?, plot: CGRect) -> some View {
        let heat = LinearGradient(
            stops: Theme.heatStops.map { .init(color: Color(hex: $0.hex), location: pow($0.position, 1.25)) },
            startPoint: .leading, endPoint: .trailing)
        return ZStack(alignment: .leading) {
            Theme.panel
            heat.opacity(0.1)
            if let cut {
                heat.opacity(0.3)
                    .mask(alignment: .leading) { Rectangle().padding(.leading, cut) }
                    .animation(.snappy(duration: 0.25), value: cut)
            }
        }
    }

    /// Rings and badges over an icon: marked for removal, under the pointer, or flagged for review.
    @ViewBuilder
    private func marks(for item: Placed) -> some View {
        let side = item.rect.width
        let outline = RoundedRectangle(cornerRadius: side * 0.21)
        let isMarked = model.mode == .unused && model.isSelected(item.app)
        let check = model.mode == .security ? model.trust(for: item.app) : nil
        let warning = check?.needsReview == true ? check : nil
        if isMarked || warning != nil || model.hovered == item.id {
            outline
                .strokeBorder(warning?.tint ?? .white.opacity(isMarked ? 1 : 0.6), lineWidth: isMarked || warning != nil ? 2 : 1.5)
                .frame(width: side * 0.92, height: side * 0.92)
                .overlay(alignment: .topTrailing) {
                    if isMarked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 16, height: 16)
                            .background(.white, in: .circle)
                            .offset(x: 6, y: -6)
                    } else if let warning {
                        Image(systemName: "exclamationmark")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 17, height: 17)
                            .background(warning.tint, in: .circle)
                            .offset(x: 7, y: -7)
                    }
                }
                .position(x: item.rect.midX, y: item.rect.midY)
                .allowsHitTesting(false)
        }
    }

    /// The times named along the bottom. Clicking one moves the cut there.
    private func axis(plot: CGRect, height: CGFloat) -> some View {
        // In a narrow window the later times sit close together; a tick too near the one before
        // it is left out.
        var last = -CGFloat.infinity
        let ticks = IdleFilter.ticks.filter { tick in
            let x = TimeScale.position(days: tick.days) * plot.width
            guard x - last >= 58 else { return false }
            last = x
            return true
        }
        return ForEach(ticks) { tick in
            let x = plot.minX + TimeScale.position(days: tick.days) * plot.width
            let isCut = model.mode == .unused && !model.isSearching && model.filter == tick
            Button { model.filter = tick } label: {
                VStack(spacing: 5) {
                    Rectangle().fill(.white.opacity(isCut ? 0.9 : 0.25)).frame(width: 1, height: 6)
                    Text(tick.days == 0 ? "Today" : tick.label)
                        .font(.geist(11, isCut ? .semibold : .regular))
                        .foregroundStyle(isCut ? Theme.text : Theme.secondary)
                }
                .fixedSize()
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(model.mode != .unused || model.isSearching)
            .accessibilityLabel(tick.days == 0 ? "Show all apps" : "Unused for \(tick.label) or more")
            .position(x: x, y: height - 22)
        }
    }

    /// The cut: a line across the timeline with a handle that says what it means.
    private func cutLine(at x: CGFloat, plot: CGRect, width: CGFloat) -> some View {
        let drag = DragGesture(minimumDistance: 0, coordinateSpace: .named("timeline")).onChanged { value in
            let wanted = (value.location.x - plot.minX) / plot.width
            if let nearest = IdleFilter.stops.min(by: {
                abs(TimeScale.position(days: $0.days) - wanted) < abs(TimeScale.position(days: $1.days) - wanted)
            }), nearest != model.filter {
                model.filter = nearest
            }
        }
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(.white.opacity(0.85))
                .frame(width: 1.5, height: plot.height + 26)
                .shadow(color: Theme.emberSolid.opacity(0.8), radius: 6)
                .frame(width: 26)
                .contentShape(.rect)
                .position(x: x, y: plot.midY + 9)
            HStack(spacing: 7) {
                Image(systemName: "arrow.left.and.right").font(.system(size: 9, weight: .heavy))
                Text(model.filter == .all ? "All apps" : "Unused \(model.filter.label) or more")
                    .font(.geist(12, .semibold))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Theme.ember, in: .capsule)
            .shadow(color: Theme.emberSolid.opacity(0.45), radius: 10, y: 2)
            .fixedSize()
            .position(x: min(max(x, 96), width - 96), y: 24)
        }
        .gesture(drag)
        .animation(.snappy(duration: 0.25), value: model.filter)
        .help("Drag to choose how long counts as unused")
        .accessibilityHidden(true)
    }

    /// Names the app under the pointer, above its icon where there is room.
    private func note(for item: Placed, in size: CGSize) -> some View {
        let width = min(344, size.width - 16)
        let isAbove = item.rect.minY > 98
        return VStack(alignment: .leading, spacing: 2) {
            Text(item.app.name).font(.geist(12, .semibold)).lineLimit(1)
            Text(model.note(for: item.app)).font(.geistMono(11)).foregroundStyle(Theme.secondary).lineLimit(2)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(hex: 0x241A30), in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border) }
        .frame(width: width)
        .position(
            x: min(max(item.rect.midX, width / 2 + 8), size.width - width / 2 - 8),
            y: isAbove ? item.rect.minY - 32 : item.rect.maxY + 32)
        .allowsHitTesting(false)
    }
}
