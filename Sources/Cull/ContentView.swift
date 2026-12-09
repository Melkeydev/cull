import CullCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var showsOptions = false
    @State private var showsHistory = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar
            hero
            HStack(spacing: 16) {
                MapView(model: model)
                Group {
                    if model.mode == .unused {
                        CandidateList(model: model)
                    } else {
                        SecurityList(model: model)
                    }
                }
                .frame(width: 410)
            }
            .padding(.horizontal, Theme.gutter)
            footer
        }
        .foregroundStyle(Theme.text)
        .background(Backdrop())
        .preferredColorScheme(.dark)
        .sheet(item: $model.plan) { ReviewSheet(model: model, plan: $0) }
        .sheet(item: $model.detail) { app in
            if let advisory = model.advisory(for: app) { AdvisorySheet(app: app, advisory: advisory) }
        }
        .alert("Not everything moved", isPresented: .init(get: { model.outcome != nil }, set: { if !$0 { model.outcome = nil } })) {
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

    private var topBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Circle().fill(Theme.ember).frame(width: 9, height: 9)
                Text("Cull").font(.geist(15, .semibold))
            }
            HStack(spacing: 2) {
                Segment(title: "Unused", isSelected: model.mode == .unused) { model.mode = .unused }
                Segment(title: "Security", isSelected: model.mode == .security, badge: model.vulnerable.count) {
                    model.mode = .security
                }
            }
            .padding(4)
            .background(Theme.hover, in: .capsule)
            .padding(.leading, 8)

            Spacer()
            if model.mode == .unused {
                FilterControl(selection: $model.filter)
                Spacer()
            }
            IconButton(symbol: "clock.arrow.circlepath", label: "Removed apps", badge: !model.receipts.isEmpty) {
                showsHistory = true
            }
            .popover(isPresented: $showsHistory, arrowEdge: .bottom) { HistoryPanel(model: model) }
            IconButton(symbol: "slider.horizontal.3", label: "Options") { showsOptions = true }
                .popover(isPresented: $showsOptions, arrowEdge: .bottom) { OptionsPanel(model: model) }
            IconButton(symbol: "arrow.clockwise", label: "Rescan") { Task { await model.scan() } }
                .disabled(model.isScanning)
                .opacity(model.isScanning ? 0.4 : 1)
        }
        .animation(.snappy(duration: 0.2), value: model.mode)
        .padding(.horizontal, Theme.gutter)
        .padding(.top, 4)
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
            if model.mode == .unused { HeatLegend() } else { SeverityLegend() }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    @ViewBuilder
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
            Text("Pick tiles or rows to remove")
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

private struct FilterControl: View {
    @Binding var selection: IdleFilter

    var body: some View {
        HStack(spacing: 2) {
            Text("Unused for")
                .font(.geist(13))
                .foregroundStyle(Theme.secondary)
                .padding(.leading, 12)
                .padding(.trailing, 6)
            ForEach(IdleFilter.allCases) { option in
                Segment(title: option.label, isSelected: selection == option) { selection = option }
            }
        }
        .padding(4)
        .background(Theme.hover, in: .capsule)
        .animation(.snappy(duration: 0.2), value: selection)
    }
}

/// Reads the map's colour: the same scale the tiles and the list's dots use.
private struct HeatLegend: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Used lately")
            LinearGradient(
                stops: Theme.heatStops.map { .init(color: Color(hex: $0.hex), location: $0.position) },
                startPoint: .leading, endPoint: .trailing
            )
            .frame(width: 120, height: 6)
            .clipShape(.capsule)
            Text("Idle for years")
        }
        .font(.small)
        .foregroundStyle(Theme.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Colour shows how long an app has been idle, from used lately to idle for years")
    }
}

private struct SeverityLegend: View {
    var body: some View {
        HStack(spacing: 12) {
            ForEach([Severity.critical, .high, .medium, .low], id: \.self) { severity in
                key(severity.label, severity.color)
            }
            key("Clear", Theme.allClear)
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
