import CullCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var panel: Panel?

    private enum Panel {
        case removed, screenTime, reminder, log
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar
            hero
            HStack(spacing: 16) {
                Timeline(model: model)
                Group {
                    if model.mode == .unused {
                        CandidateList(model: model)
                    } else {
                        SecurityList(model: model)
                    }
                }
                .frame(width: 430)
            }
            .padding(.horizontal, Theme.gutter)
            footer
        }
        .foregroundStyle(Theme.text)
        .background(Backdrop())
        .accessibilityHidden(model.isWelcoming)
        .overlay {
            if model.isWelcoming { Welcome(model: model).transition(.opacity) }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $model.plan) { ReviewSheet(model: model, plan: $0) }
        .sheet(item: $model.inspectingCopies) { app in
            CopiesSheet(model: model, app: app)
        }
        .sheet(item: $model.detail) { app in
            if let advisory = model.advisory(for: app) { AdvisorySheet(app: app, advisory: advisory) }
        }
        .alert("Not everything moved", isPresented: .init(get: { model.outcome != nil }, set: { if !$0 { model.outcome = nil } })) {
            if !model.stranded.isEmpty {
                Button("Show in Trash") { NSWorkspace.shared.activateFileViewerSelecting(model.stranded) }
            }
            Button("OK") {}
        } message: {
            Text(model.outcome ?? "")
        }
        .alert("Check your apps for known vulnerabilities?", isPresented: $model.isAskingConsent) {
            Button("Check now") { model.startSecurityCheck() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.consentText)
        }
    }

    /// The two views on the left; on the right, each thing Cull does beyond removing apps, by
    /// name, with where it stands. A window too narrow for all of that keeps the names.
    private var topBar: some View {
        ViewThatFits(in: .horizontal) {
            topBar(isCompact: false)
            topBar(isCompact: true)
        }
    }

    private func topBar(isCompact: Bool) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                BrandMark()
                Text("Cull").font(.geist(15, .semibold))
            }
            HStack(spacing: 20) {
                ModeTab(title: "Unused apps", isSelected: model.mode == .unused) { model.mode = .unused }
                ModeTab(
                    title: "Security", state: model.securityState, badge: model.vulnerable.count,
                    isSelected: model.mode == .security
                ) { model.mode = .security }
            }
            .padding(.leading, 22)
            .padding(.top, 8)

            Spacer(minLength: 12)
            FeatureChip(symbol: "arrow.uturn.backward", title: "Undo", state: model.undoState, isLit: !model.receipts.isEmpty, isCompact: isCompact) {
                panel = .removed
            }
            .popover(isPresented: showing(.removed), arrowEdge: .bottom) { HistoryPanel(model: model) }
            FeatureChip(symbol: "hourglass", title: "Screen Time", state: model.historyState, isLit: model.usesHistory, isCompact: isCompact) {
                panel = .screenTime
            }
            .popover(isPresented: showing(.screenTime), arrowEdge: .bottom) { OptionPanel(model: model, option: .screenTime) }
            FeatureChip(symbol: "bell.fill", title: "Reminder", state: model.nudgeEnabled ? "monthly" : "off", isLit: model.nudgeEnabled, isCompact: isCompact) {
                panel = .reminder
            }
            .popover(isPresented: showing(.reminder), arrowEdge: .bottom) { OptionPanel(model: model, option: .reminder) }
            FeatureChip(symbol: "list.bullet", title: "Log", state: model.keepsLog ? "on" : "off", isLit: model.keepsLog, isCompact: isCompact) {
                model.readLog()
                panel = .log
            }
            .popover(isPresented: showing(.log), arrowEdge: .bottom) { LogPanel(model: model) }
            IconButton(symbol: "arrow.clockwise", label: "Rescan") { Task { await model.scan() } }
                .disabled(model.isScanning)
                .opacity(model.isScanning ? 0.4 : 1)
            IconButton(symbol: "questionmark", label: "Show the tour") {
                withAnimation(.snappy(duration: 0.3)) { model.isWelcoming = true }
            }
        }
        .animation(.snappy(duration: 0.2), value: model.mode)
        .padding(.horizontal, Theme.gutter)
        .padding(.top, 4)
    }

    private func showing(_ which: Panel) -> Binding<Bool> {
        Binding(get: { panel == which }, set: { if !$0 && panel == which { panel = nil } })
    }

    /// The answer first: the space idle apps hold, or how many apps need an update.
    private var hero: some View {
        let figure = model.heroFigure
        let caption = model.heroCaption
        return HStack(alignment: .lastTextBaseline, spacing: 16) {
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(figure.value)
                    .font(.geist(76, .semibold))
                    .tracking(-3.4)
                    .contentTransition(.numericText())
                Text(figure.unit)
                    .font(.geist(30, .semibold))
                    .tracking(-0.8)
            }
            .foregroundStyle(Theme.hero)
            .animation(.snappy(duration: 0.35), value: figure.value)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 1) {
                Text(caption.lead).font(.geist(17, .medium))
                Text(caption.detail).font(.geist(15)).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 16)
            if model.mode == .unused {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Each app sits where you last used it. Bigger icon, more space.")
                    Text("Point at one to see how far it has crumbled.")
                }
                .font(.small)
                .foregroundStyle(Theme.secondary)
            } else {
                SeverityLegend()
            }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if model.mode == .unused { removalFooter } else { securityFooter }
        }
        .animation(.snappy(duration: 0.25), value: model.selection)
        .padding(.horizontal, Theme.gutter)
        .frame(height: 76)
    }

    @ViewBuilder
    private var removalFooter: some View {
        let selected = model.selected
        if !selected.isEmpty {
            Text(selected.count == 1 ? "1 app selected" : "\(selected.count) apps selected")
                .font(.label)
            Text(selected.reduce(0) { $0 + $1.size }.fileSize)
                .font(.geistMono(14))
                .foregroundStyle(Theme.emberSolid)
                .contentTransition(.numericText())
            Button("Clear") { model.selection = [] }
                .buttonStyle(.plain)
                .font(.body)
                .foregroundStyle(Theme.secondary)
        } else if let removal = model.lastRemoval {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.emberSolid)
                .accessibilityHidden(true)
            Text(removal.count == 1 ? "Moved 1 app to the Trash" : "Moved \(removal.count) apps to the Trash")
                .font(.label)
            Text(removal.bytes.fileSize)
                .font(.geistMono(14))
                .foregroundStyle(Theme.secondary)
            if !removal.receipts.isEmpty {
                Button(model.isRemoving ? "Putting back" : "Undo") { Task { await model.restore(removal.receipts) } }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut("z")
                    .disabled(model.isRemoving)
            }
        } else {
            Text("Click an app on the timeline or in the list to select it. Whatever you remove can be put back with Undo.")
                .font(.body)
                .foregroundStyle(Theme.secondary)
        }
        Spacer()
        Button("Review and remove") { Task { await model.review() } }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(selected.isEmpty)
            .keyboardShortcut(.delete)
    }

    @ViewBuilder
    private var securityFooter: some View {
        let uncovered = model.apps.count - model.checkable.count
        Text("\(uncovered) of \(model.apps.count) apps are not in the database and cannot be checked.")
            .font(.body)
            .foregroundStyle(Theme.secondary)
        Spacer()
        if model.securityProgress != nil {
            Button("Stop") { model.stopSecurityCheck() }
                .buttonStyle(SecondaryButtonStyle())
        } else {
            Button(model.cache.checkedAt == nil ? "Check now" : "Check again") { model.requestSecurityCheck() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.checkable.isEmpty)
        }
    }
}

private struct SeverityLegend: View {
    var body: some View {
        HStack(spacing: 12) {
            ForEach([Severity.critical, .high, .medium, .low], id: \.self) { severity in
                key(severity.label, severity.color)
            }
        }
        .font(.small)
        .foregroundStyle(Theme.secondary)
    }

    private func key(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(title)
        }
    }
}
