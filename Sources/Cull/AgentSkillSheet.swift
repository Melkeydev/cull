import CullCore
import SwiftUI

struct AgentSkillSheet: View {
    @Environment(\.dismiss) private var dismiss
    let skills: AgentSkills

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    BrandMark(size: 14)
                    Text("Install Cull Skill").font(.heading).accessibilityAddTraits(.isHeader)
                }
                Text("Find unused apps, check signatures and preview a cleanup in chat.")
                    .font(.body).foregroundStyle(Theme.secondary)
            }
            VStack(spacing: 0) {
                ForEach(AgentSkills.Client.allCases) { client in
                    if client != .codex { Hairline() }
                    ClientRow(client: client, skills: skills)
                }
            }
            .panel()
            VStack(alignment: .leading, spacing: 5) {
                Text("Try it in a new chat").font(.small).foregroundStyle(Theme.emberSolid)
                Text("“\(AgentSkills.question)”").font(.label).textSelection(.enabled)
            }
            Hairline()
            HStack(alignment: .bottom, spacing: 20) {
                Text("Each link works across your projects. Your agent may send results to its provider. Only you can confirm Move to Trash in Cull.")
                    .font(.small).foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(Theme.gutter)
        .frame(width: 550)
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
    }
}

private struct ClientRow: View {
    let client: AgentSkills.Client
    let skills: AgentSkills
    @Environment(\.scenePhase) private var phase
    @State private var status: AgentSkills.Status
    @State private var copied = false

    init(client: AgentSkills.Client, skills: AgentSkills) {
        self.client = client
        self.skills = skills
        _status = State(initialValue: skills.status(for: client))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(client.rawValue).font(.label)
                        if status == .installed {
                            Label("Installed", systemImage: "checkmark.circle.fill")
                                .font(.small).foregroundStyle(Theme.emberSolid)
                        }
                    }
                    Text(status == .installed ? "Use \(client.command) in a new chat" : client.location)
                        .font(.geistMono(12)).foregroundStyle(Theme.secondary)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 0)
                controls
            }
            if let note {
                Text(note).font(.small).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .onChange(of: phase) { if phase == .active { refresh() } }
    }

    private var note: String? {
        switch status {
        case .occupied: "Something else already uses this path. Cull left it in place."
        case .inaccessible: "Cull couldn’t access this folder. Check its permissions and any folder links."
        case .missingSkill: "Open a build of Cull that includes the skill."
        case .brokenLink: "This link points to an incomplete skill. Remove it and reinstall from a complete build."
        default: nil
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch status {
        case .available:
            Button("Install") { status = skills.install(for: client) }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityLabel("Install Cull skill for \(client.rawValue)")
        case .installed, .brokenLink:
            Button("Remove link") {
                copied = false
                status = skills.remove(for: client)
            }
            .buttonStyle(.plain).font(.small).foregroundStyle(Theme.secondary)
            .accessibilityLabel("Remove the Cull skill link for \(client.rawValue)")
            .help(client.location)
            if status == .installed {
                Button(copied ? "Copied" : "Copy prompt") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    copied = pasteboard.setString(client.prompt, forType: .string)
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityLabel(copied ? "Prompt copied for \(client.rawValue)" : "Copy prompt for \(client.rawValue)")
                .help(client.prompt)
            }
        case .occupied, .inaccessible, .missingSkill:
            Button("Check again") { refresh() }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityLabel("Check the Cull skill for \(client.rawValue) again")
        }
    }

    private func refresh() {
        copied = false
        status = skills.status(for: client)
    }
}
