import CullCore
import SwiftUI

extension TrustCheck {
    func displayLabel(grouped: Bool) -> String {
        if grouped && !needsReview { return "All signed" }
        return signature == .adHoc ? "No signer ID" : label
    }

    var tint: Color {
        if changed || becameUnsigned || signature == .invalid { return Color(hex: 0xFF7288) }
        if needsReview { return Theme.emberSolid }
        return Color(hex: 0x77D6B3)
    }

    var signatureText: String {
        switch signature {
        case .apple: "Valid · Apple"
        case .appStore: "Valid · Mac App Store"
        case .developerID: "Valid · Developer ID"
        case .development: "Valid · Development"
        case .adHoc: "Valid · Ad hoc"
        case .unsigned: "No signature"
        case .unverified: "Intact · Unverified signer"
        case .invalid: "Invalid"
        case .unavailable: "Couldn’t verify"
        }
    }

    var explanation: String {
        if changed { return "The signing team changed. Check with the developer to confirm the change was expected." }
        if becameUnsigned { return "A signed app was here before. This copy has no signature. Check with the developer before opening it." }
        switch signature {
        case .apple: return "Apple signed this app."
        case .appStore: return "Apple signed this App Store copy. The team ID identifies its developer."
        case .developerID:
            return notarized ? "macOS confirmed Apple’s notarization using local records."
                : "The signature is valid. This Mac has no local confirmation of notarization."
        case .development: return "This app uses a development certificate. Make sure you expected a test build."
        case .adHoc: return "The files match their signature, but it doesn’t identify a developer. This is common for local builds."
        case .unsigned: return "There’s no signature to identify the developer. Check where you got this app before opening it."
        case .unverified: return "Cull couldn’t verify the developer’s identity. Check where you got this app."
        case .invalid: return "The app failed signature validation. Get a fresh copy from the developer before opening it."
        case .unavailable: return "macOS couldn’t complete this check. Make sure the app is still installed and readable."
        }
    }
}

struct TrustLabel: View {
    let result: TrustCheck
    var grouped = false

    var body: some View {
        Text(result.displayLabel(grouped: grouped))
            .font(.geist(12, .semibold))
            .foregroundStyle(result.tint)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(result.tint.opacity(0.12), in: .capsule)
            .fixedSize()
    }
}

struct SecurityList: View {
    let model: AppModel
    @State private var search = ""
    @State private var showingAlerts = false

    var body: some View {
        let sorted = model.securityResults(matching: search).sorted { a, b in
            // Keep the rows still while results arrive.
            if !model.checking {
                let first = model.trust(for: a)?.reviewPriority ?? 0
                let second = model.trust(for: b)?.reviewPriority ?? 0
                if first != second { return first > second }
            }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        VStack(spacing: 0) {
            HStack {
                AppSearch(prompt: "Search apps or signers", query: $search)
                if !search.isEmpty {
                    Text("\(sorted.count) of \(model.inventory.apps.count) apps").font(.small).foregroundStyle(Theme.secondary)
                }
                Button { showingAlerts = true } label: {
                    Label(model.alertsEnabled ? "Daily alerts" : "Alerts off",
                          systemImage: model.alertsEnabled ? "bell.fill" : "bell")
                        .font(.small)
                        .foregroundStyle(model.alertsEnabled ? Theme.emberSolid : Theme.secondary)
                }
                .fixedSize()
                .buttonStyle(.plain)
                .help("Get notified when an app’s signing team changes or it becomes unsigned")
                .popover(isPresented: $showingAlerts, arrowEdge: .bottom) {
                    OptionPanel(model: model, option: .signingAlerts)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            if model.checking {
                ProgressView(value: Double(model.checks.count), total: Double(max(1, model.apps.count)))
                    .tint(Theme.emberSolid).accessibilityLabel("Signature checks")
            } else { Hairline() }
            ScrollView {
                LazyVStack(spacing: 0) {
                    if sorted.isEmpty && !search.isEmpty {
                        Text(model.checking ? "No matches yet. Still checking signatures…" : "No app or signer matches this search.")
                            .font(.body).foregroundStyle(Theme.secondary).padding()
                        Button("Clear search") { search = "" }.buttonStyle(SecondaryButtonStyle())
                    } else if sorted.isEmpty {
                        Text(model.isScanning ? "Finding apps…" : "No apps to check.")
                            .font(.body).foregroundStyle(Theme.secondary).padding()
                    }
                    ForEach(sorted) { app in
                        let result = model.trust(for: app)
                        Button { model.detail = app } label: {
                            HStack(spacing: 10) {
                                AppIcon(url: app.url, size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.name).font(.label).lineLimit(1)
                                    Text(subtitle(app, result)).font(.small).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                if let result {
                                    TrustLabel(result: result, grouped: model.inventory.copies[app.id] != nil)
                                } else {
                                    Text(model.checking ? "Checking…" : "Not checked").font(.small).foregroundStyle(Theme.secondary)
                                }
                                Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.secondary)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 54)
                            .background(model.hovered == app.id ? Theme.hover : .clear)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Show signing details")
                        .onHover { model.hovered = $0 ? app.id : nil }
                    }
                }
            }
        }
        .panel()
    }

    private func subtitle(_ app: AppInfo, _ result: TrustCheck?) -> String {
        if let copies = model.inventory.copies[app.id] { return "\(copies.count) copies · View each signature" }
        if let signer = result?.signer { return signer.name }
        return app.version.map { "Version \($0)" } ?? app.url.lastPathComponent
    }
}

struct TrustSheet: View {
    let model: AppModel
    let app: AppInfo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let copies = (model.inventory.copies[app.id] ?? [app]).sorted {
            (model.checks[$0.id]?.reviewPriority ?? 0) > (model.checks[$1.id]?.reviewPriority ?? 0)
        }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                AppIcon(url: app.url, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.name).font(.heading).lineLimit(1)
                    Text(copies.count == 1 ? "Signing details" : "Signing details for \(copies.count) copies")
                        .font(.body).foregroundStyle(Theme.secondary)
                }
            }
            .padding(Theme.gutter)
            Hairline()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(copies) { copy in
                        details(copy)
                        if copy.id != copies.last?.id { Hairline() }
                    }
                }
            }
            Hairline()
            HStack(spacing: 16) {
                Text(model.historyProblem ?? "A signature can show whether signed files changed. It can’t guarantee an app is safe.")
                    .font(.small).foregroundStyle(model.historyProblem == nil ? Theme.secondary : Theme.emberSolid)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, Theme.gutter)
            .frame(height: 76)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .frame(width: 580, height: 480)
    }

    private func details(_ copy: AppInfo) -> some View {
        let check = model.checks[copy.id]
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(copy.url.path).font(.small).lineLimit(1).truncationMode(.middle).help(copy.url.path)
                Spacer()
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([copy.url]) }
                    .buttonStyle(.plain).font(.small).foregroundStyle(Theme.emberSolid)
            }
            if let check {
                HStack(alignment: .top, spacing: 12) {
                    TrustLabel(result: check)
                    Text(check.explanation).font(.body).fixedSize(horizontal: false, vertical: true)
                }
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 7) {
                    field("Signature", check.signatureText)
                    field("Signed by", check.signer?.name ?? "No verified identity")
                    if let signer = check.signer, check.signature != .apple { field("Team ID", signer.team) }
                    field("Notarization", check.notarizationText)
                    if let previous = check.previous {
                        field("Previous signer", previous.team == check.signer?.team ? "Same signing team" : "\(previous.name) · \(previous.team)")
                    } else if check.signer != nil && model.historyProblem == nil {
                        field("Previous signer", "First verified signature at this location")
                    }
                    if let error = check.error, check.signature != .unsigned { field("macOS", error) }
                }
                .font(.geist(13)).textSelection(.enabled)
                if check.changed, model.checkedAt != nil, model.historyProblem == nil {
                    HStack(spacing: 14) {
                        Button("Remember new team") { model.rememberSigner(check, for: copy.id) }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(model.checking).opacity(model.checking ? 0.5 : 1)
                        Text("Cull will use this team for future checks of this copy on this Mac.")
                            .font(.small).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                Text(model.checking ? "Waiting for this signature…" : "This copy hasn’t been checked.").font(.body)
            }
        }
        .padding(Theme.gutter)
    }

    private func field(_ name: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(Theme.secondary)
            Text(value).fixedSize(horizontal: false, vertical: true)
        }
    }
}
