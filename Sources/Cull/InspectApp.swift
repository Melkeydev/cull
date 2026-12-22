import CullCore
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    var canInspect: Bool { canScan && !isWelcoming }

    func hasOtherCopies(of app: AppInfo) -> Bool {
        guard let id = app.bundleID?.lowercased(), !id.isEmpty else { return false }
        return apps.contains { $0.id != app.id && $0.bundleID?.lowercased() == id }
    }

    /// Screen Time belongs to an identifier, including when a non-primary copy is dropped.
    func sharedActivity(for app: AppInfo) -> String? {
        guard app.usage != .running, hasOtherCopies(of: app) else { return nil }
        if let time = app.screenTimeText {
            return "Screen Time recorded \(time) across these copies. It can’t tell which one you used."
        }
        if case .activity = app.usage {
            return "File activity \(app.lastUsedText().lowercased()) may belong to another copy."
        }
        return nil
    }

    func chooseApp() {
        guard canInspect else { return }
        let picker = NSOpenPanel()
        picker.title = "Inspect an app"
        picker.prompt = "Inspect"
        picker.allowedContentTypes = [.applicationBundle]
        picker.resolvesAliases = false
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        picker.directoryURL = AppScanner.defaultRoots.first
        picker.begin { response in
            if response == .OK { self.inspect(picker.urls) }
        }
    }

    /// A single, read-only path into inspection for Finder, the file picker and list rows.
    @discardableResult
    func inspect(_ urls: [URL]) -> Task<Void, Never>? {
        guard canInspect else { return nil }
        isInspecting = true
        let inventory = apps
        return Task {
            let attempt = await Task.detached(priority: .userInitiated) {
                Result { try AppInspection.resolve(urls, in: inventory) }
            }.value
            isInspecting = false
            guard canInspect else { return }
            switch attempt {
            case .success(let target): inspection = target
            case .failure(let error): inspectionProblem = error.localizedDescription
            }
        }
    }
}

/// Inspection is read-only, including the signing history. Review always rebuilds the file list.
struct InspectAppSheet: View {
    let model: AppModel
    let target: AppInspection
    @Binding var reviewAfterDismiss: AppInspection?
    @State var sizes: AppSizes?
    @State var check: TrustCheck?
    @State private var historyUnavailable = false
    @Environment(\.dismiss) private var dismiss

    private var app: AppInfo { target.app }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                AppIcon(url: app.url, size: 46)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(app.name).font(.heading).lineLimit(1)
                        if let version = app.version {
                            Text("v\(version)").font(.small).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                    }
                    Text(app.url.path).lineLimit(1).truncationMode(.middle)
                        .font(.small).foregroundStyle(Theme.secondary).help(app.url.path)
                }
                Spacer(minLength: 0)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
                    .buttonStyle(.plain).font(.small).foregroundStyle(Theme.emberSolid)
            }
            .padding(Theme.gutter)
            Hairline()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        if let sizes {
                            StorageBar(sizes: sizes, listed: target.listed, grouped: model.hasOtherCopies(of: app))
                        } else {
                            Label("Measuring files…", systemImage: "internaldrive")
                                .font(.body).foregroundStyle(Theme.secondary)
                        }
                        if target.listed {
                            activity
                        }
                    }
                    Hairline()
                    if let check {
                        HStack {
                            Text("Signature").font(.label)
                            Spacer()
                            TrustLabel(result: check)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            if let signer = check.signer {
                                Text(signer.name).font(.geist(17, .semibold))
                                if check.signature != .apple {
                                    Text("Team \(signer.team)").font(.small).foregroundStyle(Theme.secondary)
                                }
                            }
                            if let old = check.previous, old.team != check.signer?.team {
                                Text("Previous signer  \(old.name) · \(old.team)").font(.body)
                            }
                            Text(check.explanation).font(.body)
                                .foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                            if check.signature == .developerID && check.changed {
                                Text("Notarization  \(check.notarizationText)").font(.small)
                            }
                            if historyUnavailable {
                                Text("Signing history unavailable.").font(.small).foregroundStyle(Theme.emberSolid)
                            }
                        }
                        .textSelection(.enabled)
                    } else {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Checking the signature on this Mac…").font(.body)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.gutter)
            }
            Hairline()
            HStack(spacing: 10) {
                Text(footnote).font(.small).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Done") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                if !model.isKept(app), target.canReview(in: model.apps, policy: model.policy) {
                    Button("Review removal") {
                        reviewAfterDismiss = target
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.isRemoving || model.isScanning)
                }
            }
            .padding(.horizontal, Theme.gutter)
            .frame(height: 82)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .frame(width: 580, height: 542)
        .task {
            guard sizes == nil else { return }
            let inventory = model.apps
            let task = Task.detached(priority: .utility) { [target] in target.sizes(in: inventory) }
            let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            if !Task.isCancelled { sizes = result }
        }
        .task {
            guard check == nil else { return }
            let url = target.id
            let result = await Task.detached(priority: .userInitiated) {
                let history = try? SigningHistory.load()
                let current = TrustCheck.inspect(url, previous: history?[url])
                return (current, history == nil)
            }.value
            guard !Task.isCancelled else { return }
            check = result.0
            historyUnavailable = result.1
        }
    }

    private var activity: some View {
        let kept = model.isKept(app)
        let grouped = model.hasOtherCopies(of: app)
        return HStack(spacing: 12) {
            if let shared = model.sharedActivity(for: app) {
                Text(shared).foregroundStyle(Theme.secondary)
            } else {
                let date = Text(app.lastUsedText()).foregroundStyle(Theme.text).fontWeight(.medium)
                Text("Last used  \(date)  ·  \(app.basisText)")
                    .foregroundStyle(Theme.secondary)
                    .help(app.basisExplanation)
            }
            Spacer(minLength: 0)
            Button { model.setKept(!kept, for: app) } label: {
                Label(kept ? "Suggest again" : grouped ? "Keep all copies" : "Keep",
                      systemImage: kept ? "bookmark.fill" : "bookmark")
                    .font(.geist(12, .semibold))
                    .foregroundStyle(Theme.emberSolid)
                    .frame(minHeight: 24)
                    .contentShape(.rect)
            }
            .fixedSize()
            .buttonStyle(.plain)
            .help(kept ? "Allow cleanup suggestions again" : "Skip this app in cleanup and reminders")
        }
        .font(.body)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var footnote: String {
        if !target.listed { return "Inspect only. Cull didn’t open the app. A signature can’t guarantee safety." }
        if model.isKept(app) { return "Kept. Cull skips this app in cleanup and reminders. Security still checks it." }
        if app.usage == .running { return "This app is running. Quit it and rescan to review removal." }
        if !target.canReview(in: model.apps, policy: model.policy) { return "Inspect only. Cull can’t remove this copy from its location." }
        return "A signature can’t guarantee safety. Nothing moves until you confirm."
    }
}

private struct StorageBar: View {
    let sizes: AppSizes
    let listed: Bool
    let grouped: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(sizes.total.fileSize).font(.geist(27, .semibold)).foregroundStyle(Theme.hero)
                Text(grouped ? "this copy · shared files excluded" : listed ? "estimated on disk" : "app only")
                    .font(.body).foregroundStyle(Theme.secondary)
            }
            if listed {
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        bar(sizes.bundle, in: proxy.size.width, color: Theme.emberSolid)
                        bar(sizes.caches, in: proxy.size.width, color: Color(hex: 0xB69DF3))
                        bar(sizes.other, in: proxy.size.width, color: Color(hex: 0x77D6B3))
                    }
                }
                .frame(height: 9).background(Theme.panel).clipShape(.capsule).accessibilityHidden(true)
                HStack(spacing: 20) {
                    key("App", bytes: sizes.bundle, color: Theme.emberSolid)
                    key("Caches", bytes: sizes.caches, color: Color(hex: 0xB69DF3))
                    key("Other files", bytes: sizes.other, color: Color(hex: 0x77D6B3))
                }
            }
        }
    }

    private func bar(_ bytes: Int64, in width: CGFloat, color: Color) -> some View {
        color.frame(width: width * CGFloat(bytes) / CGFloat(max(1, sizes.total)))
    }

    private func key(_ label: String, bytes: Int64, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).foregroundStyle(Theme.secondary)
            Text(bytes.fileSize)
        }
        .font(.small)
        .accessibilityElement(children: .combine)
    }
}
