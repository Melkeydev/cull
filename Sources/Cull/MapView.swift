import CullCore
import SwiftUI

/// Every installed app as a tile whose area is its size on disk. In the unused view colour is how
/// long the app has sat idle and a click ticks it; in the security view colour is the worst known
/// vulnerability and a click opens the details. Apps the view has nothing to say about are dimmed,
/// not hidden, so the map always shows the whole folder.
struct MapView: View {
    let model: AppModel

    var body: some View {
        GeometryReader { proxy in
            let apps = model.apps
            let rects = Treemap.layout(apps.map { Double($0.size) }, in: CGRect(origin: .zero, size: proxy.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(zip(apps, rects)), id: \.0.id) { app, rect in
                    tile(app, rect.size)
                        .onHover { model.hovered = $0 ? app.id : nil }
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                }
            }
            .animation(.snappy(duration: 0.3), value: model.filter)
            .animation(.snappy(duration: 0.3), value: model.mode)
        }
        .clipShape(.rect(cornerRadius: Theme.radius))
    }

    private func tile(_ app: AppInfo, _ size: CGSize) -> Tile {
        let isHovered = model.hovered == app.id
        guard model.mode == .security else {
            let isSelected = model.selection.contains(app.id)
            let used = app.usage == .running ? "in use" : "last used: \(app.lastUsedText().lowercased())"
            return Tile(
                app: app, size: size, fill: Theme.heat(idleDays: app.idleDays()), caption: app.size.fileSize,
                summary: "\(app.name), \(app.size.fileSize), \(used)",
                isLit: model.isCandidate(app) || isSelected, isSelected: isSelected, isHovered: isHovered
            ) { model.toggle(app) }
        }
        let advisory = model.advisory(for: app)
        let isChecked = model.isChecked(app)
        let finding = advisory.map { "\($0.vulnerabilities.count) known, worst \($0.worst.label.lowercased())" }
            ?? (isChecked ? "No known vulnerabilities" : "Not checked")
        return Tile(
            app: app, size: size, fill: advisory?.worst.color ?? (isChecked ? Theme.allClear : Theme.unchecked),
            caption: advisory.map { "\($0.vulnerabilities.count) known" } ?? (isChecked ? "Clear" : app.size.fileSize),
            summary: "\(app.name) \(app.version ?? ""), \(finding)",
            isLit: isChecked, isSelected: false, isHovered: isHovered
        ) { if advisory != nil { model.detail = app } }
    }
}

private struct Tile: View {
    let app: AppInfo
    let size: CGSize
    let fill: Color
    /// The line under the name.
    let caption: String
    /// The whole tile in words, for the tooltip and VoiceOver.
    let summary: String
    let isLit: Bool
    let isSelected: Bool
    let isHovered: Bool
    let action: () -> Void

    var body: some View {
        let shortSide = min(size.width, size.height)
        let shape = RoundedRectangle(cornerRadius: min(10, shortSide / 4))
        Button(action: action) {
            shape
                .fill(fill.opacity(isLit ? 1 : 0.34))
                .overlay { label(shortSide: shortSide).opacity(isLit ? 1 : 0.72) }
                .overlay {
                    shape.strokeBorder(.white.opacity(isSelected ? 1 : isHovered ? 0.6 : 0), lineWidth: isSelected ? 2 : 1.5)
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected && shortSide > 34 {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 18, height: 18)
                            .background(.white, in: .circle)
                            .padding(7)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(1.5)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.2), value: isSelected)
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .help(summary)
        .accessibilityLabel(summary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// As much as the tile has room for: icon, name and caption; just the icon; or nothing.
    @ViewBuilder
    private func label(shortSide: CGFloat) -> some View {
        if size.width > 104 && size.height > 76 {
            VStack(alignment: .leading, spacing: 2) {
                AppIcon(url: app.url, size: min(44, max(24, shortSide * 0.26)))
                Spacer(minLength: 4)
                Text(app.name)
                    .font(.geist(shortSide > 170 ? 16 : 13, .semibold))
                    .lineLimit(1)
                Text(caption)
                    .font(.geistMono(shortSide > 170 ? 12 : 11))
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if shortSide > 30 {
            AppIcon(url: app.url, size: min(26, shortSide - 12))
        }
    }
}
