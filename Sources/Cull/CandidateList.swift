import CullCore
import SwiftUI

/// The apps idle long enough for the current filter, with the exact figures the map only suggests.
struct CandidateList: View {
    @Bindable var model: AppModel
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.visible) { app in
                        Row(
                            app: app,
                            isSelected: model.selection.contains(app.id),
                            isHovered: model.hovered == app.id
                        ) {
                            model.toggle(app)
                        }
                        .onHover { model.hovered = $0 ? app.id : nil }
                    }
                    if model.visible.isEmpty && !model.isScanning {
                        Text(model.search.isEmpty ? "Nothing has been idle that long." : "No app matches that name.")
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

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: model.toggleAll) { Checkbox(isOn: model.allSelected) }
                .buttonStyle(.plain)
                .accessibilityLabel("Select all")
            TextField("Search \(model.idle.count) apps", text: $model.search)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($isSearching)
            sortButton("Idle", .lastUsed)
            sortButton("Size", .size)
            sortButton("Name", .name)
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
    }

    private func sortButton(_ title: String, _ key: SortKey) -> some View {
        let isActive = model.sort == key
        return Button { model.sort(by: key) } label: {
            Text(isActive ? "\(title) \(model.ascending ? "↑" : "↓")" : title)
                .font(.geist(12, isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Theme.text : Theme.secondary)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Sorts the list")
    }
}

private struct Row: View {
    let app: AppInfo
    let isSelected: Bool
    let isHovered: Bool
    let toggle: () -> Void

    var body: some View {
        let isRunning = app.usage == .running
        Button(action: toggle) {
            HStack(spacing: 10) {
                Checkbox(isOn: isSelected)
                    .opacity(isRunning ? 0.35 : 1)
                AppIcon(url: app.url, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name)
                        .font(.label)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Theme.heat(idleDays: app.idleDays()))
                            .strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
                            .frame(width: 8, height: 8)
                        Text(app.usage == .never ? app.basisText : "\(app.lastUsedText()) · \(app.basisText)")
                            .font(.small)
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text(app.size.fileSize)
                    .font(.geistMono(12))
            }
            .foregroundStyle(isRunning ? Theme.secondary : Theme.text)
            .padding(.horizontal, 14)
            .frame(height: 54)
            .background(isHovered ? Theme.hover : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(app.basisExplanation)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
        }
    }
}
