import CullCore
import SwiftUI

/// A switch for an optional feature, with its explanation and status.
struct OptionPanel: View {
    enum Option {
        case screenTime, reminder, signingAlerts
    }

    let model: AppModel
    let option: Option
    /// Only the switch and where it stands, for the tour, which says the rest in its own words.
    var isInline = false
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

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
                    case .signingAlerts: await model.setSigningAlerts(newValue)
                    }
                    isWorking = false
                }
            })) {
                Text(title)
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

    private var title: String {
        switch option {
        case .screenTime: "Use Screen Time"
        case .reminder: "Monthly reminder"
        case .signingAlerts: "Daily signing alerts"
        }
    }

    private var isOn: Bool {
        switch option {
        case .screenTime: model.usesHistory
        case .reminder: model.nudgeEnabled
        case .signingAlerts: model.alertsEnabled
        }
    }

    private var explanation: String {
        switch option {
        case .screenTime:
            "Cull uses the last few weeks of activity on this Mac to keep recently used apps out of the unused list. Requires Full Disk Access."
        case .reminder:
            "On the 1st of each month, one notification if apps have gone unused for \(Nudge.idleLabel). Nothing runs in between."
        case .signingAlerts:
            "At 11 a.m., check apps in both Applications folders on this Mac. Notify me if a verified signing team changes or a signed app becomes unsigned. The first check remembers verified teams."
        }
    }

    @ViewBuilder
    private var status: some View {
        switch option {
        case .reminder:
            if let problem = model.nudgeProblem { note(problem) }
        case .signingAlerts:
            if let problem = model.alertsProblem { note(problem) }
        case .screenTime:
            switch model.historyStatus {
            case .off: EmptyView()
            case .reading:
                let matched = model.inventory.historyCount
                if matched == 0 {
                    note("No recent Screen Time records match your apps.")
                } else {
                    note("Recent usage recorded for \(matched) of \(model.inventory.apps.count) apps.")
                    if !isInline {
                        Button("Show all apps, most recent first") {
                            model.mode = .unused
                            model.filter = .all
                            model.sort = .lastUsed
                            model.ascending = false
                            model.search = ""
                            dismiss()
                        }
                        .buttonStyle(.plain)
                        .font(.geist(12, .semibold))
                        .foregroundStyle(Theme.emberSolid)
                    }
                }
            case .unreadable: note("The usage log could not be read on this version of macOS.")
            case .noAccess:
                note("Waiting for Full Disk Access. Add \(CullBuild.current.name) there, then reopen it.")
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
                Text("Put an app and its files back while they’re still in the Trash.")
                    .font(.small)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if model.receipts.contains(where: \.requiresManualRestore) {
                    Text("Older removals only recorded paths. Verify those items in Finder before using Put Back.")
                        .font(.small).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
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
                                Button(receipt.requiresManualRestore ? "Show in Trash" : "Put back") {
                                    if receipt.requiresManualRestore {
                                        let urls = receipt.locationsInTrash(under: model.policy)
                                        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
                                        else { Task { await model.scan() } }
                                    } else {
                                        Task { await model.restore([receipt]) }
                                    }
                                }
                                    .buttonStyle(.plain)
                                    .font(.geist(12, .semibold))
                                    .foregroundStyle(Theme.emberSolid)
                                    .fixedSize()
                                    .disabled(!model.canScan)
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
