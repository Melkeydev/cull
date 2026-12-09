import CullCore
import SwiftUI

/// The two things Cull only does when asked to.
struct OptionsPanel: View {
    let model: AppModel
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            option(
                "Screen Time history",
                "Reads the Mac's own usage log, so apps that open at login count as used and you see time spent. macOS only allows this with Full Disk Access.",
                isOn: model.usesHistory
            ) { isOn in await model.setUsesHistory(isOn) } status: {
                switch model.historyStatus {
                case .off: EmptyView()
                case .reading(let count): note("On. The log covers \(count) apps over the last few weeks.")
                case .unreadable: note("The usage log could not be read on this version of macOS.")
                case .noAccess:
                    note("Waiting for Full Disk Access. Add Cull there, then reopen it.")
                    Button("Open Privacy settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                    }
                    .buttonStyle(.plain)
                    .font(.geist(12, .semibold))
                    .foregroundStyle(Theme.emberSolid)
                }
            }
            Hairline()
            option(
                "Monthly reminder",
                "On the 1st of each month, one notification if apps have gone unused for \(Nudge.idleLabel). Nothing runs in between.",
                isOn: model.nudgeEnabled
            ) { isOn in await model.setNudge(isOn) } status: {
                if let problem = model.nudgeProblem { note(problem) }
            }
        }
        .padding(18)
        .frame(width: 340)
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .preferredColorScheme(.dark)
    }

    private func option(
        _ title: String, _ explanation: String, isOn: Bool,
        set: @escaping (Bool) async -> Void, @ViewBuilder status: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { isOn }, set: { newValue in
                isWorking = true
                Task {
                    await set(newValue)
                    isWorking = false
                }
            })) {
                Text(title).font(.label).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.emberSolid)
            .disabled(isWorking)
            Text(explanation)
                .font(.small)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            status()
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.small)
            .foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Every removal that can still be undone.
struct HistoryPanel: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Removed apps")
                .font(.label)
                .padding(.horizontal, 16)
                .frame(height: 44)
            Hairline()
            if model.receipts.isEmpty {
                Text("Nothing to put back. Apps you remove are listed here until the Trash is emptied.")
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.receipts) { receipt in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(receipt.appName).font(.label).lineLimit(1)
                                    Text("\(receipt.date.formatted(.relative(presentation: .named))) · \(receipt.bytes.fileSize) · \(receipt.items.count == 1 ? "1 item" : "\(receipt.items.count) items")")
                                        .font(.small)
                                        .foregroundStyle(Theme.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Button("Put back") { Task { await model.restore([receipt]) } }
                                    .buttonStyle(.plain)
                                    .font(.geist(12, .semibold))
                                    .foregroundStyle(Theme.emberSolid)
                                    .disabled(model.isRemoving)
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 52)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
        }
        .frame(width: 360)
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .preferredColorScheme(.dark)
    }
}
