import CullCore
import SwiftUI

/// Multiple versions can share a single Screen Time record. Only a specific path can be selected.
struct CopiesSheet: View {
    let model: AppModel
    let app: AppInfo
    @Binding var inspectAfterDismiss: URL?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let copies = model.inventory.copies[app.id] ?? []
        VStack(alignment: .leading, spacing: 12) {
            Text("\(copies.count) copies on this Mac").font(.heading)
            Text(app.screenTimeText.map { "Screen Time recorded \($0) across these copies in recent weeks. It can’t tell which one you used." }
                ?? "The timeline shows the most recent activity across these copies.")
                .font(.body).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(copies) { copy in
                        let canRemove = model.removable.contains(copy.id)
                        let running = copy.usage == .running
                        let kept = model.isKept(copy)
                        let disabled = running || !canRemove || kept
                        Hairline()
                        HStack(spacing: 10) {
                            Button { model.toggleCopy(copy) } label: {
                                Checkbox(isOn: !kept && model.selection.contains(copy.id))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Select \(copy.url.path)")
                            .disabled(disabled)
                            .opacity(disabled ? 0.3 : 1)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(copy.url.path).font(.body).lineLimit(1).truncationMode(.middle).help(copy.url.path)
                                HStack {
                                    if let version = copy.version { Text("v\(version)") }
                                    Text(copy.sizeText)
                                    if kept { Text("Kept").foregroundStyle(Theme.emberSolid) }
                                    else if running { Text("Running") }
                                    else if !canRemove { Text("Outside Cull’s removal folders") }
                                }
                                .font(.small).foregroundStyle(Theme.secondary)
                            }
                            Spacer(minLength: 4)
                            Button("Inspect") {
                                inspectAfterDismiss = copy.url
                                dismiss()
                            }
                            .buttonStyle(.plain).font(.small).foregroundStyle(Theme.emberSolid)
                            .accessibilityLabel("Inspect \(copy.url.path)")
                            .help("Check the signature and size of this copy")
                            Button { NSWorkspace.shared.activateFileViewerSelecting([copy.url]) } label: {
                                Image(systemName: "magnifyingglass").frame(width: 26, height: 28).contentShape(.rect)
                            }
                            .buttonStyle(.plain).font(.small).foregroundStyle(Theme.secondary)
                            .accessibilityLabel("Show \(copy.url.path) in Finder")
                            .help("Show in Finder")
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

struct AppSearch: View {
    let prompt: String
    @Binding var query: String
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button { searchFocused = true } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondary)
            }
            .accessibilityLabel(prompt).help("\(prompt) (⌘F)")
            .buttonStyle(.plain).keyboardShortcut("f")
            TextField(prompt, text: $query)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($searchFocused)
                .onExitCommand { query = ""; searchFocused = false }
            if !query.isEmpty {
                Button {
                    query = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
    }
}

/// The apps past the cut, as a table. Click a heading to sort or again to reverse.
struct CandidateList: View {
    @Bindable var model: AppModel
    @State private var showingKept = false

    private static let lastUsedWidth: CGFloat = 92
    private static let sizeWidth: CGFloat = 72

    var body: some View {
        let visible = model.visible
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                AppSearch(prompt: "Search all apps", query: $model.search)
                if model.isSearching {
                    Text("All apps").font(.small).foregroundStyle(Theme.secondary)
                } else {
                    Menu {
                        Picker("Unused for at least", selection: $model.filter) {
                            ForEach(IdleFilter.stops) { filter in
                                Text(filter.label).tag(filter)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Text(model.filter == .all ? "All apps" : "Unused \(model.filter.label)+")
                            .font(.geist(12, .medium))
                    }
                    .fixedSize()
                    .menuStyle(.borderlessButton)
                    .help("Choose how long an app must be unused")
                }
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
                let count = model.kept.count
                if count > 0 {
                    Button { showingKept = true } label: {
                        Label("\(count) kept", systemImage: "bookmark.fill")
                            .font(.geist(12, .medium)).foregroundStyle(Theme.emberSolid)
                    }
                    .buttonStyle(.plain)
                    .help("Show kept apps and allow suggestions again")
                    .padding(.trailing, 12)
                    .popover(isPresented: $showingKept) { KeptPanel(model: model) }
                }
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
                    ForEach(visible) { app in
                        Row(
                            app: app, trust: model.trust(for: app),
                            copyCount: model.inventory.copies[app.id]?.count ?? 1,
                            isRemovable: model.removable.contains(app.id),
                            isSelected: model.isSelected(app), isHovered: model.hovered == app.id,
                            isKept: model.isKept(app), toggleKeep: { model.setKept(!model.isKept(app), for: app) },
                            toggle: { model.activate(app) }, showDetails: { model.detail = app },
                            inspect: { model.inspect([app.url]) }
                        )
                        .onHover { model.hovered = $0 ? app.id : nil }
                    }
                    if visible.isEmpty && !model.isScanning {
                        VStack(alignment: .leading, spacing: 14) {
                            if model.isSearching {
                                Text("No app matches this search.")
                                Button("Clear search") { model.search = "" }
                                    .buttonStyle(SecondaryButtonStyle())
                            } else if model.filter != .all && !model.apps.isEmpty {
                                Text("No apps to review at this cutoff.")
                                Button("See all apps by size") {
                                    model.filter = .all
                                    model.sort = .size
                                    model.ascending = false
                                }
                                .buttonStyle(SecondaryButtonStyle())
                            } else {
                                Text("No apps found. Try rescanning.")
                            }
                        }
                        .font(.body)
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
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
        let trust: TrustCheck?
        let copyCount: Int
        let isRemovable: Bool
        let isSelected: Bool
        let isHovered: Bool
        let isKept: Bool
        let toggleKeep: () -> Void
        let toggle: () -> Void
        let showDetails: () -> Void
        let inspect: () -> Void

        @FocusState private var keepFocused: Bool
        private static let keepColumn: CGFloat = 46
        private static let badgeColumn: CGFloat = 34
        private static let inset: CGFloat = 14

        var body: some View {
            let isRunning = app.usage == .running
            let showKeep = isHovered || isKept || keepFocused
            let keepTitle = isKept ? "Suggest again" : copyCount > 1 ? "Keep all copies" : "Keep"
            let keepPadding = showKeep ? Self.keepColumn : 0
            let trailingSpace: CGFloat = trust?.needsReview == true ? Self.badgeColumn : (showKeep ? 8 : 0)
            Button(action: toggle) {
                HStack(spacing: 0) {
                    if isKept {
                        Image(systemName: "bookmark.fill").foregroundStyle(Theme.emberSolid).frame(width: 16)
                    } else if copyCount > 1 {
                        Image(systemName: "square.stack")
                            .foregroundStyle(isSelected ? Theme.emberSolid : Theme.secondary)
                            .frame(width: 16)
                    } else {
                        Checkbox(isOn: isSelected)
                            .opacity(isRemovable ? 1 : 0.3)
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
                                Text(isRemovable || isRunning ? app.evidenceText : "Finder only")
                                    .foregroundStyle(Theme.secondary).minimumScaleFactor(0.9)
                            }
                        }
                        .font(.small)
                        .lineLimit(1)
                        .padding(.trailing, keepPadding)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, trailingSpace)
                    Text(app.lastUsedText())
                        .font(.geist(13))
                        .lineLimit(1)
                        .frame(width: CandidateList.lastUsedWidth, alignment: .leading)
                    Text(app.sizeText)
                        .font(app.hasSize ? .geistMono(12) : .geist(12))
                        .lineLimit(1)
                        .frame(width: CandidateList.sizeWidth, alignment: .trailing)
                }
                .foregroundStyle(copyCount == 1 && !isRemovable ? Theme.secondary : Theme.text)
                .padding(.horizontal, Self.inset)
                .frame(height: 54)
                .background(isHovered ? Theme.hover : .clear)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(copyCount > 1 ? "View each copy and its location" :
                isRemovable || isRunning ? app.basisExplanation : "This app is outside the folders Cull can remove from.")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityAction(named: Text(keepTitle), toggleKeep)
            .contextMenu {
                if copyCount > 1 {
                    Button("View copies", action: toggle)
                } else {
                    Button("Inspect app", action: inspect)
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
                }
                Button(keepTitle, action: toggleKeep)
            }
            // Independent controls. Neither action can select this row for removal.
            .overlay(alignment: .bottomTrailing) {
                Button(action: toggleKeep) {
                    Text(isKept ? "Kept" : "Keep")
                        .font(.geist(12, .medium))
                        .foregroundStyle(Theme.emberSolid)
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(Theme.emberSolid.opacity(0.12), in: .capsule)
                        .frame(width: Self.keepColumn, height: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .focused($keepFocused)
                .accessibilityLabel(isKept ? "Suggest \(app.name) again" : "Keep \(app.name)")
                .help(isKept ? "Suggest this app again" : "\(keepTitle) and skip future reminders")
                .opacity(showKeep ? 1 : 0)
                .allowsHitTesting(showKeep)
                .padding(.bottom, 5)
                .padding(.trailing, Self.inset + CandidateList.sizeWidth + CandidateList.lastUsedWidth + trailingSpace)
            }
            .overlay(alignment: .trailing) {
                if let trust, trust.needsReview {
                    let title = "\(app.name) · \(trust.displayLabel(grouped: copyCount > 1))"
                    Button(action: showDetails) {
                        Image(systemName: "exclamationmark.shield.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(trust.tint)
                            .frame(width: 26, height: 26)
                            .background(trust.tint.opacity(0.13), in: .circle)
                            .frame(width: Self.badgeColumn)
                            .frame(maxHeight: .infinity)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                    .accessibilityHint("Shows signing details")
                    .help(title)
                    .padding(.trailing, Self.inset + CandidateList.sizeWidth + CandidateList.lastUsedWidth)
                }
            }
        }
    }
}
