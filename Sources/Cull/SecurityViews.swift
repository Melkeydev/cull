import CullCore
import SwiftUI

/// The security view's list: apps with known vulnerabilities, worst first, then the ones that
/// came back clear.
struct SecurityList: View {
    let model: AppModel

    var body: some View {
        let vulnerable = model.vulnerable
        let clear = model.clearApps
        let failed = model.apps.filter { model.securityFailed.contains($0.url) }
        VStack(spacing: 0) {
            HStack {
                Text("Known vulnerabilities").font(.label)
                Spacer()
                if let checkedAt = model.cache.checkedAt {
                    Text("Checked \(checkedAt.formatted(.relative(presentation: .named)))")
                        .font(.small)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            Hairline()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if vulnerable.isEmpty && clear.isEmpty && failed.isEmpty {
                        explanation
                    }
                    ForEach(vulnerable) { app in
                        if let advisory = model.advisory(for: app) {
                            VulnerableRow(app: app, advisory: advisory, isHovered: model.hovered == app.id) {
                                model.detail = app
                            }
                            .onHover { model.hovered = $0 ? app.id : nil }
                        }
                    }
                    if !failed.isEmpty {
                        heading("Could not be checked, try again")
                        ForEach(failed) { quietRow($0, note: "Lookup failed", tint: Theme.unchecked) }
                    }
                    if !clear.isEmpty {
                        heading("Nothing known against these")
                        ForEach(clear) { quietRow($0, note: "Clear", tint: Theme.allClear) }
                    }
                }
            }
        }
        .panel()
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.securityProgress == nil ? "Not checked yet" : "Checking")
                .font(.label)
            Text("Cull compares the version of each app it recognises with the public record of security flaws, and tells you which ones to update.")
            Text("Only product names go to nvd.nist.gov. Versions are compared on this Mac.")
        }
        .font(.body)
        .foregroundStyle(Theme.secondary)
        .padding(14)
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.small)
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 6)
    }

    private func quietRow(_ app: AppInfo, note: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            AppIcon(url: app.url, size: 22)
            Text(app.name).font(.body).lineLimit(1)
            Text(app.version ?? "").font(.geistMono(11)).foregroundStyle(Theme.secondary).lineLimit(1)
            Spacer(minLength: 8)
            Circle().fill(tint).frame(width: 8, height: 8)
            Text(note).font(.small).foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(model.hovered == app.id ? Theme.hover : .clear)
        .onHover { model.hovered = $0 ? app.id : nil }
    }
}

private struct VulnerableRow: View {
    let app: AppInfo
    let advisory: Advisory
    let isHovered: Bool
    let open: () -> Void

    var body: some View {
        let count = advisory.vulnerabilities.count
        Button(action: open) {
            HStack(spacing: 10) {
                AppIcon(url: app.url, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.label).lineLimit(1)
                    Text(advisory.fixedIn.map { "Update to \($0) or later" } ?? "Update to the latest version")
                        .font(.small)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    SeverityPill(severity: advisory.worst)
                    Text(count == 1 ? "1 known" : "\(count) known")
                        .font(.geistMono(11))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 58)
            .background(isHovered ? Theme.hover : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the vulnerabilities")
    }
}

struct SeverityPill: View {
    let severity: Severity

    var body: some View {
        Text(severity.label)
            .font(.geist(11, .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(height: 18)
            .background(severity.color, in: .capsule)
    }
}

/// Everything known against one app: what to do first, then the evidence.
struct AdvisorySheet: View {
    let app: AppInfo
    let advisory: Advisory
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let count = advisory.vulnerabilities.count
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                AppIcon(url: app.url, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(advisory.fixedIn.map { "Update \(app.name) to \($0) or later" } ?? "Update \(app.name) to the latest version")
                        .font(.heading)
                        .tracking(-0.4)
                        .accessibilityAddTraits(.isHeader)
                    Text("Version \(app.version ?? "unknown") is installed. \(count == 1 ? "1 known vulnerability affects" : "\(count) known vulnerabilities affect") it.")
                        .font(.body)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .padding(Theme.gutter)

            Hairline()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(advisory.vulnerabilities) { vulnerability in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                SeverityPill(severity: vulnerability.severity)
                                Link(vulnerability.id, destination: URL(string: "https://nvd.nist.gov/vuln/detail/\(vulnerability.id)")!)
                                    .font(.geistMono(13))
                                    .foregroundStyle(Theme.text)
                                    .underline()
                                Spacer()
                                Text(vulnerability.fixedIn.map { "Fixed in \($0)" } ?? "No fixed version listed")
                                    .font(.small)
                                    .foregroundStyle(Theme.secondary)
                            }
                            Text(vulnerability.summary)
                                .font(.geist(13))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, Theme.gutter)
                        .padding(.vertical, 14)
                        if vulnerability.id != advisory.vulnerabilities.last?.id { Hairline() }
                    }
                }
            }

            Hairline()
            HStack(spacing: 8) {
                Text("Matched by version against the National Vulnerability Database, which can be late or incomplete.")
                    .font(.small)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 16)
                Button(app.isAppStore ? "Open App Store" : "Open \(app.name)") {
                    NSWorkspace.shared.open(app.isAppStore ? URL(string: "macappstore://showUpdatesPage")! : app.url)
                }
                .buttonStyle(SecondaryButtonStyle())
                .help(app.isAppStore ? "Updates for this app come from the App Store" : "Most apps update from their own menu")
                Button("Done") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, Theme.gutter)
            .frame(height: 76)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .frame(width: 640, height: 520)
        .preferredColorScheme(.dark)
    }
}
