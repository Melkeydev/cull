import CullCore
import SwiftUI

/// The last look before anything moves: every app and every related file, each file optional.
struct ReviewSheet: View {
    let model: AppModel
    @State var plan: RemovalPlan
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(plan.entries.count == 1 ? "Move 1 app to the Trash" : "Move \(plan.entries.count) apps to the Trash")
                    .font(.heading)
                    .tracking(-0.4)
                    .accessibilityAddTraits(.isHeader)
                Text("Nothing is deleted. Everything stays in the Trash until you empty it.")
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
            }
            .padding(Theme.gutter)

            Hairline()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach($plan.entries) { $entry in
                        HStack(spacing: 10) {
                            AppIcon(url: entry.app.url, size: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.app.name).font(.label).lineLimit(1)
                                if let id = entry.app.bundleID,
                                   model.apps.contains(where: { $0.id != entry.id && $0.bundleID?.lowercased() == id.lowercased() }) {
                                    Text(entry.app.url.path).font(.small).foregroundStyle(Theme.secondary)
                                        .lineLimit(1).truncationMode(.middle).help(entry.app.url.path)
                                }
                            }
                            Spacer(minLength: 12)
                            Text(entry.app.size.fileSize).font(.geistMono(13))
                        }
                        .padding(.horizontal, Theme.gutter)
                        .frame(height: 44)
                        ForEach($entry.items) { $item in
                            LeftoverRow(item: $item)
                        }
                        if entry.id != plan.entries.last?.id { Hairline() }
                    }
                }
            }

            Hairline()
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(plan.totalBytes.fileSize) will move to the Trash")
                        .font(.geist(16, .semibold))
                        .foregroundStyle(Theme.hero)
                    if plan.needsPassword {
                        Text("Finder will ask for your password.")
                            .font(.small)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(model.isRemoving ? "Moving" : "Move to Trash") { Task { await model.remove(plan) } }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(plan.entries.isEmpty || model.isRemoving)
            }
            .padding(.horizontal, Theme.gutter)
            .frame(height: 76)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .frame(width: 640, height: 520)
        .preferredColorScheme(.dark)
    }
}

private struct LeftoverRow: View {
    @Binding var item: RemovalPlan.Item

    var body: some View {
        // What kind of data it is leads; the file name is the audit detail.
        let kind = item.leftover.isSystem ? "/Library/\(item.leftover.category)" : item.leftover.category
        Button { item.isIncluded.toggle() } label: {
            HStack(spacing: 0) {
                Checkbox(isOn: item.isIncluded)
                Text(kind)
                    .font(.body)
                    .lineLimit(1)
                    .frame(width: 170, alignment: .leading)
                    .padding(.leading, 12)
                Text(item.leftover.url.lastPathComponent)
                    .font(.geistMono(12))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 12)
                Text(item.size.fileSize)
                    .font(.geistMono(13))
                    .frame(width: 80, alignment: .trailing)
            }
            // Indented so each file's checkbox sits under its app's name.
            .padding(.leading, Theme.gutter + 34)
            .padding(.trailing, Theme.gutter)
            .frame(height: 32)
            .foregroundStyle(item.isIncluded ? Theme.text : Theme.secondary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(item.isIncluded ? "Included" : "Kept")
        .help(item.leftover.url.path)
    }
}
