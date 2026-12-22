import CullCore
import SwiftUI

/// A way back after an app disappears from suggestions.
struct KeptPanel: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let apps = model.kept.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Kept apps").font(.label)
                Text("Cull skips these apps in cleanup and reminders. Security still checks every copy.")
                    .font(.small).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(apps) { app in
                        Hairline()
                        HStack(spacing: 10) {
                            AppIcon(url: app.url, size: 24)
                            Text(app.name).font(.body).lineLimit(1).help(app.url.path)
                            if let copies = model.inventory.copies[app.id] {
                                Text("\(copies.count) copies").font(.small).foregroundStyle(Theme.secondary)
                            }
                            Spacer(minLength: 0)
                            Button("Suggest again") {
                                if apps.count == 1 { dismiss() }
                                model.setKept(false, for: app)
                            }
                            .buttonStyle(.plain).font(.geist(12, .semibold))
                            .foregroundStyle(Theme.emberSolid)
                            .accessibilityLabel("Suggest \(app.name) again")
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                    }
                }
            }
            .frame(height: CGFloat(min(apps.count, 6)) * 45)
        }
        .frame(width: 340)
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .preferredColorScheme(.dark)
    }
}
