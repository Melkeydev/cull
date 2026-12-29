import CullCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var panel: Panel?
    @State private var draggingApp = false
    @State private var inspectAfterDismiss: URL?
    @State private var reviewAfterDismiss: AppInspection?
    @State private var handoff: ReviewHandoff?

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
                        SecurityList(model: model).id(model.signingReviewID)
                    }
                }
                .frame(width: 430)
            }
            .padding(.horizontal, Theme.gutter)
            footer
        }
        .foregroundStyle(Theme.text)
        .background(Backdrop())
        .disabled(model.isReviewing || model.isRemoving)
        .accessibilityHidden(model.isWelcoming)
        .overlay {
            if model.isWelcoming { Welcome(model: model).transition(.opacity) }
        }
        .overlay {
            if draggingApp {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Theme.background.opacity(0.94))
                    .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.emberSolid, lineWidth: 2) }
                    .overlay {
                        VStack(spacing: 12) {
                            Image(systemName: "arrow.down.app").font(.system(size: 42)).foregroundStyle(Theme.emberSolid)
                            Text("Drop one app to inspect it").font(.heading)
                            Text("Check its signature and size without opening it.").font(.body).foregroundStyle(Theme.secondary)
                        }
                    }
                    .padding(14).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard model.canInspect else { return false }
            model.inspect(urls)
            return true
        } isTargeted: { draggingApp = $0 && model.canInspect }
        .preferredColorScheme(.dark)
        .onChange(of: canOpenSigningAlert, initial: true) { _, ready in
            if ready { Task { await model.openSigningAlert() } }
        }
        .sheet(isPresented: $model.showingAgentSkills) { AgentSkillSheet(skills: .current) }
        .sheet(item: $model.inspection, onDismiss: {
            if let target = reviewAfterDismiss {
                reviewAfterDismiss = nil
                Task { await model.review(only: target) }
            }
        }) { target in
            InspectAppSheet(model: model, target: target, reviewAfterDismiss: $reviewAfterDismiss)
        }
        .alert("Can’t inspect this item", isPresented: .init(get: { model.inspectionProblem != nil }, set: {
            if !$0 { model.inspectionProblem = nil }
        })) {
            Button("OK") {}
        } message: { Text(model.inspectionProblem ?? "") }
        .onOpenURL { url in
            guard let incoming = ReviewHandoff.receive(url) else { return }
            guard handoff == nil, panel == nil, !model.started || model.canInspect else {
                incoming.finish(shown: false)
                return
            }
            handoff = incoming
        }
        .task(id: model.started ? handoff?.request.id : nil) {
            guard model.started, let incoming = handoff else { return }
            await prepareReview(incoming)
        }
        .sheet(item: $model.plan) { plan in
            ReviewSheet(model: model, plan: plan)
                .onAppear {
                    guard let incoming = handoff else { return }
                    incoming.finish(shown: plan.entries.count == 1 && incoming.request.matches(plan.entries[0].app))
                    handoff = nil
                }
        }
        .sheet(item: $model.inspectingCopies, onDismiss: {
            if let url = inspectAfterDismiss {
                inspectAfterDismiss = nil
                model.inspect([url])
            }
        }) { app in
            CopiesSheet(model: model, app: app, inspectAfterDismiss: $inspectAfterDismiss)
        }
        .sheet(item: $model.detail) { app in
            TrustSheet(model: model, app: app)
        }
        .alert("Not everything moved", isPresented: .init(get: { model.outcome != nil }, set: { if !$0 { model.outcome = nil } })) {
            if !model.stranded.isEmpty {
                Button("Show in Trash") { NSWorkspace.shared.activateFileViewerSelecting(model.stranded) }
            }
            Button("OK") {}
        } message: {
            Text(model.outcome ?? "")
        }
    }

    private var canOpenSigningAlert: Bool {
        model.canOpenSigningAlert && panel == nil && handoff == nil
            && reviewAfterDismiss == nil && inspectAfterDismiss == nil
    }

    /// Cold and warm launches both use a fresh inventory. Never merge a request with
    /// other selections, replace an open sheet or accept a caller's list of files.
    private func prepareReview(_ incoming: ReviewHandoff) async {
        if model.canInspect && panel == nil && incoming.isPreparing {
            await model.scan()
            if !Task.isCancelled && model.canInspect && panel == nil && incoming.isPreparing,
               let target = incoming.request.resolve(in: model.apps, policy: model.policy, kept: model.keptApps) {
                await model.review(only: target, handoff: incoming)
                if model.plan != nil { return }
            }
        }
        incoming.finish(shown: false)
        handoff = nil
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
                Text(CullBuild.current.name).font(.geist(15, .semibold))
            }
            HStack(spacing: 20) {
                ModeTab(title: "Unused apps", isSelected: model.mode == .unused) { model.mode = .unused }
                ModeTab(
                    title: "Security", state: model.securityState, badge: model.reviewCount,
                    isSelected: model.mode == .security
                ) { model.openSecurity() }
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
                .disabled(!model.canScan)
                .opacity(model.canScan ? 1 : 0.4)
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

    /// Show the space idle apps hold or how many apps need review.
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
            HStack(spacing: 12) {
                Text("Drop an app to inspect it or").font(.body).foregroundStyle(Theme.secondary)
                Button(model.isInspecting ? "Inspecting…" : "Choose an app…") { model.chooseApp() }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(!model.canInspect)
                    .help("Check one app’s signature and size without opening it (⌘O)")
            }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let removal = model.lastRemoval { undoAction(removal) }
            if model.mode == .unused { removalFooter } else { securityFooter }
        }
        .animation(.snappy(duration: 0.25), value: model.selection)
        .padding(.horizontal, Theme.gutter)
        .frame(height: 76)
    }

    /// An inspection can lead to removal from either tab, even with other apps selected.
    private func undoAction(_ removal: Removal) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.emberSolid).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(removal.count == 1 ? "Moved 1 app to Trash" : "Moved \(removal.count) apps to Trash").font(.label)
                Text(removal.bytes.fileSize).font(.geistMono(12)).foregroundStyle(Theme.secondary)
            }
            Button(model.isRemoving ? "Putting back" : "Undo") { Task { await model.restore(removal.receipts) } }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut("z")
                .disabled(!model.canScan)
            IconButton(symbol: "xmark", label: "Dismiss this message. Undo stays in the top bar.") {
                model.lastRemoval = nil
            }
        }
        .fixedSize()
        .padding(.trailing, 8)
    }

    @ViewBuilder
    private var removalFooter: some View {
        let selected = model.selected
        if !selected.isEmpty {
            Text(selected.count == 1 ? "1 app selected" : "\(selected.count) apps selected")
                .font(.label)
            if model.hiddenCount > 0 {
                Text("\(model.hiddenCount) hidden by filter").font(.small).foregroundStyle(Theme.secondary)
            }
            Text(selected.contains(where: \.isSizePending) ? "Measuring…" :
                    selected.allSatisfy(\.hasSize) ? selected.reduce(0) { $0 + $1.size }.fileSize : "Size unknown")
                .font(.geistMono(14))
                .foregroundStyle(Theme.emberSolid)
                .contentTransition(.numericText())
            Button("Clear") { model.selection = [] }
                .buttonStyle(.plain)
                .font(.body)
                .foregroundStyle(Theme.secondary)
        } else if model.lastRemoval == nil {
            Text("Select apps to review their caches and related files. Nothing moves until you confirm.")
                .font(.body)
                .foregroundStyle(Theme.secondary)
        }
        Spacer()
        Button(model.isReviewing ? "Preparing…" : "Review selection") { Task { await model.review() } }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(selected.isEmpty || !model.canScan)
            .keyboardShortcut(.delete)
    }

    @ViewBuilder
    private var securityFooter: some View {
        Text(model.historyProblem ?? (model.lastRemoval == nil
            ? "Checks run on this Mac. Signing and notarization can’t guarantee an app is safe."
            : "A signature can’t guarantee safety."))
            .font(.body)
            .foregroundStyle(model.historyProblem == nil ? Theme.secondary : Theme.emberSolid)
        Spacer()
        if model.checking {
            Button("Stop") { model.stopSecurityCheck() }
                .buttonStyle(SecondaryButtonStyle())
        } else {
            Button(model.checks.isEmpty ? "Check apps" : "Check again") { model.startSecurityCheck() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.apps.isEmpty || model.isScanning)
        }
    }
}
