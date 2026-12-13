import CullCore
import SwiftUI

/// One of the two things Cull only does when asked to: what it is, a switch, and where it stands.
struct OptionPanel: View {
    enum Option {
        case screenTime, reminder
    }

    let model: AppModel
    let option: Option
    /// Only the switch and where it stands, for the tour, which says the rest in its own words.
    var isInline = false
    @State private var isWorking = false

    var body: some View {
        if isInline {
            content
        } else {
            content
                .padding(18)
                .frame(width: 330)
                .foregroundStyle(Theme.text)
                .background(Theme.background)
                .preferredColorScheme(.dark)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { isOn }, set: { newValue in
                isWorking = true
                Task {
                    switch option {
                    case .screenTime: await model.setUsesHistory(newValue)
                    case .reminder: await model.setNudge(newValue)
                    }
                    isWorking = false
                }
            })) {
                Text(option == .screenTime ? "Screen Time history" : "Monthly reminder")
                    .font(.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.emberSolid)
            .disabled(isWorking)

            if !isInline {
                Text(explanation)
                    .font(.small)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            status
        }
    }

    private var isOn: Bool { option == .screenTime ? model.usesHistory : model.nudgeEnabled }

    private var explanation: String {
        switch option {
        case .screenTime:
            "Reads the Mac's own usage log, so apps that open at login count as used and each app shows the time you spent in it. macOS only allows this with Full Disk Access."
        case .reminder:
            "On the 1st of each month, one notification if apps have gone unused for \(Nudge.idleLabel). Nothing runs in between."
        }
    }

    @ViewBuilder
    private var status: some View {
        switch option {
        case .reminder:
            if let problem = model.nudgeProblem { note(problem) }
        case .screenTime:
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
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.small)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Every removal that can still be undone.
struct HistoryPanel: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Undo").font(.label)
                Text("Every app you remove stays here, with its files, until you empty the Trash.")
                    .font(.small)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            if !model.receipts.isEmpty {
                Hairline()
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
