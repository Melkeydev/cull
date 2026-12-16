import CullCore
import SwiftUI

/// Multiple versions can share a single Screen Time record. Only a specific path can be selected.
struct CopiesSheet: View {
    let model: AppModel
    let app: AppInfo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let copies = model.inventory.copies[app.id] ?? []
        let policy = RemovalPolicy()
        VStack(alignment: .leading, spacing: 12) {
            Text("\(copies.count) copies on this Mac").font(.heading)
            Text(app.screenTimeText.map { "Screen Time recorded \($0) across these copies in recent weeks. It can’t tell which one you used." }
                ?? "The timeline shows the most recent activity across these copies.")
                .font(.body).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(copies) { copy in
                        let canRemove = policy.permitsApp(copy.url)
                        let running = copy.usage == .running
                        Hairline()
                        HStack(spacing: 10) {
                            Button { model.toggleCopy(copy) } label: {
                                Checkbox(isOn: model.selection.contains(copy.id))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Select \(copy.url.path)")
                            .disabled(running || !canRemove)
                            .opacity(running || !canRemove ? 0.3 : 1)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(copy.url.path).font(.body).lineLimit(1).truncationMode(.middle).help(copy.url.path)
                                HStack {
                                    if let version = copy.version { Text("v\(version)") }
                                    Text(copy.size.fileSize)
                                    if running { Text("Running") }
                                    else if !canRemove { Text("Outside Cull’s removal folders") }
                                }
                                .font(.small).foregroundStyle(Theme.secondary)
                            }
                            Spacer(minLength: 4)
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([copy.url]) }
                                .buttonStyle(.plain).font(.small).foregroundStyle(Theme.emberSolid)
                        }
                        .frame(height: 58)
                    }
                }
            }
            .frame(height: CGFloat(min(copies.count, 5)) * 59)
            Button("Done") { dismiss() }
                .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .foregroundStyle(Theme.text)
        .padding(Theme.gutter)
        .frame(width: 620)
        .background(Theme.background)
    }
}

/// The apps past the cut, as a table: a click on a column heading sorts by that column, and a
/// second click reverses it.
struct CandidateList: View {
    @Bindable var model: AppModel

    private static let lastUsedWidth: CGFloat = 92
    private static let sizeWidth: CGFloat = 72

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .accessibilityHidden(true)
                TextField("Find an app", text: $model.search)
                    .textFieldStyle(.plain)
                    .font(.body)
                Text("Sorted: \(model.sortDescription)")
                    .font(.small)
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            Hairline()
            HStack(spacing: 0) {
                Button(action: model.toggleAll) { Checkbox(isOn: model.allSelected) }
                    .buttonStyle(.plain)
                    .help("Select individual apps. Choose copies separately.")
                    .accessibilityLabel("Select all")
                heading("App", .name)
                    .padding(.leading, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                heading("Last used", .lastUsed)
                    .frame(width: Self.lastUsedWidth, alignment: .leading)
                heading("Size", .size)
                    .frame(width: Self.sizeWidth, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(Color.white.opacity(0.03))
            Hairline()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.visible) { app in
                        Row(
                            app: app, advisory: model.advisory(for: app),
                            copyCount: model.inventory.copies[app.id]?.count ?? 1,
                            isSelected: model.isSelected(app), isHovered: model.hovered == app.id,
                            toggle: { model.toggle(app) }, showDetails: { model.detail = app }
                        )
                        .onHover { model.hovered = $0 ? app.id : nil }
                    }
                    if model.visible.isEmpty && !model.isScanning {
                        Text(model.search.isEmpty ? "Nothing has been unused that long." : "No app matches that name.")
                            .font(.body)
                            .foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                    }
                }
            }
        }
        .panel()
    }

    /// A column heading. The column the list is sorted by is bright and carries an arrow.
    private func heading(_ title: String, _ key: SortKey) -> some View {
        let isActive = model.sort == key
        return Button { model.sort(by: key) } label: {
            HStack(spacing: 4) {
                Text(title).font(.geist(12, isActive ? .semibold : .regular))
                Image(systemName: isActive ? (model.ascending ? "arrow.up" : "arrow.down") : "arrow.up.arrow.down")
                    .font(.system(size: 8, weight: .bold))
                    .opacity(isActive ? 1 : 0.5)
            }
            .foregroundStyle(isActive ? Theme.text : Theme.secondary)
            .frame(height: 34)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(isActive ? "Sorted by this column, \(model.sortDescription). Click to reverse." : "Click to sort by this column")
        .accessibilityLabel(isActive ? "\(title), sorted, \(model.sortDescription)" : "Sort by \(title)")
    }

    private struct Row: View {
        let app: AppInfo
        let advisory: Advisory?
        let copyCount: Int
        let isSelected: Bool
        let isHovered: Bool
        let toggle: () -> Void
        let showDetails: () -> Void

        private static let badgeColumn: CGFloat = 60
        private static let inset: CGFloat = 14

        var body: some View {
            let isRunning = app.usage == .running
            Button(action: toggle) {
                HStack(spacing: 0) {
                    if copyCount > 1 {
                        Image(systemName: "square.stack")
                            .foregroundStyle(isSelected ? Theme.emberSolid : Theme.secondary)
                            .frame(width: 16)
                    } else {
                        Checkbox(isOn: isSelected)
                            .opacity(isRunning ? 0.35 : 1)
                    }
                    AppIcon(url: app.url, size: 28)
                        .padding(.horizontal, 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name)
                            .font(.label)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Theme.heat(idleDays: app.idleDays()))
                                .strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
                                .frame(width: 8, height: 8)
                            if copyCount > 1 {
                                Text("\(copyCount) copies ›").foregroundStyle(Theme.emberSolid)
                            } else {
                                Text(app.evidenceText).foregroundStyle(Theme.secondary).minimumScaleFactor(0.9)
                            }
                        }
                        .font(.small)
                        .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, advisory == nil ? 0 : Self.badgeColumn)
                    Text(app.lastUsedText())
                        .font(.geist(13))
                        .lineLimit(1)
                        .frame(width: CandidateList.lastUsedWidth, alignment: .leading)
                    Text(app.size.fileSize)
                        .font(.geistMono(12))
                        .frame(width: CandidateList.sizeWidth, alignment: .trailing)
                }
                .foregroundStyle(isRunning ? Theme.secondary : Theme.text)
                .padding(.horizontal, Self.inset)
                .frame(height: 54)
                .background(isHovered ? Theme.hover : .clear)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(copyCount > 1 ? "View each copy and its location" : app.basisExplanation)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .contextMenu {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
            }
            // Keep the warning separate from the button that selects an app for removal.
            .overlay(alignment: .trailing) {
                if let advisory {
                    let count = advisory.vulnerabilities.count
                    let title = count == 1 ? "1 security warning for \(app.name)" : "\(count) security warnings for \(app.name)"
                    Button(action: showDetails) {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.shield.fill")
                            Text(count > 99 ? "99+" : "\(count)")
                        }
                        .font(.geist(12, .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 24)
                        .background(advisory.worst.color, in: .capsule)
                        .frame(width: Self.badgeColumn)
                        .frame(maxHeight: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                    .accessibilityHint("Shows security details")
                    .help("Show details for \(title)")
                    .padding(.trailing, Self.inset + CandidateList.sizeWidth + CandidateList.lastUsedWidth)
                }
            }
        }
    }
}
