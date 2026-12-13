import CullCore
import SwiftUI

/// What Cull has written down about its own work, and the switch that stops it writing.
struct LogPanel: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(get: { model.keepsLog }, set: { model.setKeepsLog($0) })) {
                    Text("Activity log")
                        .font(.label)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.emberSolid)
                Text("Every scan, every file moved to the Trash or put back, and every switch you flip, written to a text file on this Mac. Cull never sends it anywhere.")
                    .font(.small)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            if !model.logEntries.isEmpty {
                Hairline()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(model.logEntries.enumerated()), id: \.offset) { row($0.element) }
                    }
                    .padding(.vertical, 6)
                }
                .frame(maxHeight: 320)
                Hairline()
                HStack {
                    Button("Show in Finder") {
                        if let file = model.activity?.file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                    }
                    Spacer()
                    Button("Clear") { model.clearLog() }
                }
                .buttonStyle(.plain)
                .font(.geist(12, .semibold))
                .foregroundStyle(Theme.emberSolid)
                .padding(.horizontal, 16)
                .frame(height: 40)
            }
        }
        .frame(width: 400)
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .preferredColorScheme(.dark)
    }

    private func row(_ entry: ActivityLog.Entry) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.event.prefix(1).uppercased() + entry.event.dropFirst())
                    .font(.geist(12, .semibold))
                    .foregroundStyle(entry.event == ActivityLog.Event.problem.rawValue ? Theme.emberSolid : Theme.text)
                Spacer()
                Text(entry.date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                    .font(.geistMono(11))
                    .foregroundStyle(Theme.secondary)
            }
            if !entry.detail.isEmpty {
                Text(entry.detail)
                    .font(.small)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .help(entry.detail)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}
