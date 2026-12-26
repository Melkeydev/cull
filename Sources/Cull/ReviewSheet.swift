import CullCore
import SwiftUI

/// The primary action moves the apps and their matched files unless the user opts out.
struct ReviewSheet: View {
    let model: AppModel
    @State var plan: RemovalPlan
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Hairline()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach($plan.entries) { $entry in
                        ReviewEntry(entry: $entry, expanded: entry.id == plan.entries.first?.id)
                        if entry.id != plan.entries.last?.id { Hairline() }
                    }
                }
            }
            Hairline()
            footer
        }
        .disabled(model.isRemoving)
        .interactiveDismissDisabled(model.isRemoving)
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .frame(width: 640, height: sheetHeight)
        .preferredColorScheme(.dark)
    }

    // Compact single-app reviews, with enough room to expand the list without shifting the buttons.
    private var sheetHeight: CGFloat {
        guard plan.entries.count == 1, let app = plan.entries.first else { return 520 }
        return min(520, 246 + CGFloat(app.items.count) * 32)
    }

    private var header: some View {
        let caches = plan.userCaches
        let hasFiles = plan.entries.contains { !$0.items.isEmpty }
        let appOnly = plan.includedCount == 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Text(plan.entries.count == 1 ? "Review 1 app" : "Review \(plan.entries.count) apps")
                    .font(.heading).tracking(-0.4)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if hasFiles {
                    let title = plan.entries.count == 1 ? "App only" : "Apps only"
                    Button(appOnly ? "Include all files" : title) { plan.setAllFilesIncluded(appOnly) }
                        .buttonStyle(.plain).font(.small).foregroundStyle(Theme.emberSolid)
                        .help(appOnly ? "Include all related files" : "Uncheck all related files")
                }
                // One cache can already be toggled directly in its row.
                if caches.count > 1 {
                    let remaining = caches.filter { !$0.isIncluded }
                    let included = remaining.isEmpty
                    let action = included ? "Keep" : remaining.count == caches.count ? "Include" : "Add remaining"
                    let bytes = (included ? caches : remaining).reduce(0) { $0 + $1.size }
                    Button { plan.setUserCachesIncluded(!included) } label: {
                        Label("\(action) user caches · \(bytes.fileSize)",
                              systemImage: included ? "arrow.uturn.backward" : "plus")
                            .font(.geist(12, .medium)).foregroundStyle(Theme.emberSolid)
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(Theme.emberSolid.opacity(0.1), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .help("Only changes the checkboxes for ~/Library/Caches. Caches may contain downloads.")
                }
            }
            Text(hasFiles
                 ? "Uncheck anything you want to keep. Even caches can contain personal data."
                 : "No separate files found. Shared files stay in place.")
                .font(.body).foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, 18)
    }

    private var footer: some View {
        let count = plan.includedCount
        let summary = count == 0 ? (plan.entries.count == 1 ? "App only" : "Apps only")
            : (count == 1 ? "Includes 1 related item" : "Includes \(count) related items")
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(plan.totalBytes.fileSize) to the Trash")
                    .font(.geist(16, .semibold)).foregroundStyle(Theme.hero)
                    .help("\(plan.totalBytes.formatted()) bytes")
                Text(summary + (plan.needsPassword ? " · Finder may ask for a password" : " · Undo until you empty the Trash"))
                    .font(.small).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
            Button(model.isRemoving ? "Moving" : "Move to Trash", role: .destructive) {
                let reviewed = plan
                Task { await model.remove(reviewed) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(plan.entries.isEmpty)
        }
        .padding(.horizontal, Theme.gutter)
        .frame(height: 76)
    }
}

private struct ReviewEntry: View {
    @Binding var entry: RemovalPlan.Entry
    @State var expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                AppIcon(url: entry.app.url, size: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.app.name).font(.label).lineLimit(1)
                    ReviewPath(url: entry.app.url)
                }
                Spacer(minLength: 0)
                if !entry.items.isEmpty {
                    Button { expanded.toggle() } label: {
                        HStack(spacing: 6) {
                            Text("\(entry.includedCount) of \(entry.items.count) included")
                                .font(.small)
                            Image(systemName: expanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 10, weight: .semibold)).frame(width: 12)
                        }
                        .foregroundStyle(entry.includedCount > 0 ? Theme.emberSolid : Theme.secondary)
                        .frame(height: 36).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(expanded ? "Hide" : "Show") files for \(entry.app.name)")
                    .accessibilityValue("\(entry.includedCount) of \(entry.items.count) included")
                    .fixedSize()
                }
                Text(entry.app.size.fileSize).font(.geistMono(13)).fixedSize()
                    .frame(minWidth: 66, alignment: .trailing)
                RevealFile(url: entry.app.url)
            }
            .frame(height: 60)
            if expanded && !entry.items.isEmpty {
                ForEach($entry.items) { $item in
                    HStack(spacing: 12) {
                        Button { item.isIncluded.toggle() } label: {
                            HStack(spacing: 12) {
                                Checkbox(isOn: item.isIncluded)
                                ReviewPath(url: item.leftover.url, selected: item.isIncluded)
                                Spacer(minLength: 0)
                                Text(item.size.fileSize).font(.geistMono(12)).fixedSize()
                            }
                            .foregroundStyle(item.isIncluded ? Theme.text : Theme.secondary)
                            .frame(height: 32).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(item.isIncluded ? "Included" : "Kept")
                        RevealFile(url: item.leftover.url)
                    }
                    .padding(.leading, 42)
                }
                Color.clear.frame(height: 10)
            }
        }
        .padding(.horizontal, Theme.gutter)
    }
}

private struct ReviewPath: View {
    let url: URL
    var selected = false

    var body: some View {
        Text((url.path as NSString).abbreviatingWithTildeInPath)
            .font(.small)
            .foregroundStyle(selected ? Theme.text : Theme.secondary)
            .lineLimit(1).truncationMode(.middle)
            .help(url.path)
    }
}

private struct RevealFile: View {
    let url: URL

    var body: some View {
        Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
            Image(systemName: "magnifyingglass").font(.system(size: 12))
                .foregroundStyle(Theme.secondary).frame(width: 24, height: 28).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Show in Finder")
        .accessibilityLabel("Show \(url.lastPathComponent) in Finder")
    }
}
