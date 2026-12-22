import CullCore
import SwiftUI

/// The tour shown the first time Cull opens, and again from the question mark in the top bar.
/// Each stop explains one thing in a sentence or two and shows it happening beside the words.
struct Welcome: View {
    enum Stop: Int, CaseIterable, Identifiable {
        case intro, undo, screenTime, reminder
        var id: Int { rawValue }

        var title: String {
            switch self {
            case .intro: "Welcome"
            case .undo: "Undo"
            case .screenTime: "Screen Time"
            case .reminder: "Reminder"
            }
        }
    }

    let model: AppModel
    @State var stop = Stop.intro
    /// Starts the stage in its second state. The image snapshots use it; a person never does.
    var startsPlayed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                BrandMark()
                Text("Cull").font(.geist(15, .semibold))
                Spacer()
                Button("Skip the tour", action: model.finishWelcome)
                    .buttonStyle(.plain)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .keyboardShortcut(.cancelAction)
            }
            .frame(height: 40)
            Spacer(minLength: 12)
            HStack(alignment: .center, spacing: 44) {
                words.frame(width: 384, alignment: .leading)
                stage
                    .frame(width: 460, height: 344)
                    .panel()
            }
            .id(stop)
            .transition(.opacity.combined(with: .offset(x: 18)))
            Spacer(minLength: 12)
            rail
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.top, 4)
        .foregroundStyle(Theme.text)
        .background(Backdrop())
        .contentShape(.rect)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(kicker)
                .font(.geist(11, .semibold))
                .tracking(1.3)
                .foregroundStyle(Theme.emberSolid)
            Text(headline)
                .font(.geist(35, .semibold))
                .tracking(-1.1)
                .lineSpacing(-2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(explanation)
                .font(.geist(15))
                .lineSpacing(4)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            switch stop {
            case .intro, .undo: EmptyView()
            case .screenTime: choice(.screenTime, "You can change this later from Screen Time in the top bar.")
            case .reminder: choice(.reminder, "You can change this later from Reminder in the top bar.")
            }
        }
    }

    /// The real switch for an optional feature, so it can be turned on right here.
    private func choice(_ option: OptionPanel.Option, _ footnote: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            OptionPanel(model: model, option: option, isInline: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Theme.hover, in: .rect(cornerRadius: 12))
            Text(footnote).font(.small).foregroundStyle(Theme.secondary)
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var stage: some View {
        switch stop {
        case .intro: IntroStage(apps: model.tourApps, animates: model.animates)
        case .undo: UndoStage(app: model.tourApps.last ?? .example, animates: model.animates, isGone: startsPlayed)
        case .screenTime: ScreenTimeStage(animates: model.animates, usesHistory: model.usesHistory, showsHistory: startsPlayed)
        case .reminder: ReminderStage(message: model.reminderPreview, animates: model.animates)
        }
    }

    /// Where you are in the tour, drawn like the tabs in the top bar, with the way on and back.
    private var rail: some View {
        HStack(spacing: 22) {
            ForEach(Stop.allCases) { item in
                Button { go(to: item) } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        Capsule()
                            .fill(item.rawValue <= stop.rawValue ? AnyShapeStyle(Theme.ember) : AnyShapeStyle(Theme.border))
                            .frame(width: 84, height: 2)
                        Text(item.title)
                            .font(.geist(13, item == stop ? .semibold : .regular))
                            .foregroundStyle(item == stop ? Theme.text : Theme.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == stop ? .isSelected : [])
            }
            Spacer()
            if let previous = Stop(rawValue: stop.rawValue - 1) {
                Button("Back") { go(to: previous) }.buttonStyle(SecondaryButtonStyle())
            }
            Button(stop == .reminder ? "Start using Cull" : stop == .intro ? "Show me" : "Next") {
                if let next = Stop(rawValue: stop.rawValue + 1) { go(to: next) } else { model.finishWelcome() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.defaultAction)
        }
        .frame(height: 76)
    }

    private func go(to next: Stop) {
        withAnimation(model.animates ? .snappy(duration: 0.3) : nil) { stop = next }
    }

    private var kicker: String {
        switch stop {
        case .intro: "WELCOME TO CULL"
        case .undo: "UNDO · ALWAYS ON"
        case .screenTime: "SCREEN TIME · YOUR CHOICE"
        case .reminder: "REMINDER · YOUR CHOICE"
        }
    }

    private var headline: String {
        switch stop {
        case .intro:
            let idle = model.availableApps.filter { $0.idleDays() >= IdleFilter.halfYear.days && $0.usage != .running }
            if model.isScanning && model.apps.isEmpty { return "Looking through your apps." }
            return switch idle.count {
            case 0: "Nothing here has gathered dust yet."
            case 1: "1 app has been gathering dust."
            default: "\(idle.count) apps have been gathering dust."
            }
        case .undo: return "Remove now. Change your mind later."
        case .screenTime: return "Some apps work without ever being opened."
        case .reminder: return "One nudge a month. Silence in between."
        }
    }

    private var explanation: String {
        switch stop {
        case .intro:
            let idle = model.availableApps.filter { $0.idleDays() >= IdleFilter.halfYear.days && $0.usage != .running }
            let held = idle.isEmpty
                ? "" : "You have not used \(idle.count == 1 ? "it" : "them") in six months, and \(idle.count == 1 ? "it holds" : "together they hold") \(idle.reduce(0) { $0 + $1.size }.fileSize). "
            return held + "Cull shows when you last used each app and moves the ones you pick to the Trash, along with the files they left around your Mac. Three things make that safe and easy."
        case .undo:
            return "Everything Cull removes goes to the Trash, and Cull notes where each file came from. One click on Undo puts the app and all of its files back exactly where they were, any time before you empty the Trash."
        case .screenTime:
            return "An app that opens at login may look unused. Screen Time helps Cull spot recent use on this Mac. It’s optional and requires Full Disk Access."
        case .reminder:
            return "On the 1st of each month Cull takes one look. If apps have sat unused for \(Nudge.idleLabel) you get a single notification. If not, you hear nothing. Cull never stays running in the background."
        }
    }
}

extension AppInfo {
    /// A stand-in used where the tour needs an app that is not one of yours.
    static let example = AppInfo(
        url: URL(filePath: "/Applications/Example.app"), name: "Example", bundleID: nil,
        usage: .opened(.now.addingTimeInterval(-270 * 86_400)))
}

extension AppModel {
    /// Up to four of your own apps for the tour to show: the largest ones gathering dust, or the
    /// longest unused if none are, ordered from most recently used to least.
    var tourApps: [AppInfo] {
        let resting = availableApps.filter { $0.usage != .running }
        let dusty = resting.filter { $0.idleDays() >= IdleFilter.halfYear.days }.sorted { $0.size > $1.size }
        let chosen = dusty.isEmpty ? Array(resting.sorted { $0.idleSince < $1.idleSince }.prefix(4)) : Array(dusty.prefix(4))
        return chosen.sorted { $0.idleSince > $1.idleSince }
    }

    /// The notification the reminder would send today, and whether it is the real one.
    var reminderPreview: (title: String, body: String, isReal: Bool) {
        if let real = NudgeAgent.message(
            for: inventory.apps, idleDays: Nudge.idleDays, idleLabel: Nudge.idleLabel, excluding: keptApps
        ) {
            return (real.title, real.body, true)
        }
        return ("3 apps unused for \(Nudge.idleLabel) or more", "They take up 4.2 GB. Open Cull to review them.", false)
    }

    func finishWelcome() {
        UserDefaults.standard.set(true, forKey: Preference.welcomed)
        withAnimation(animates ? .snappy(duration: 0.35) : nil) { isWelcoming = false }
    }
}
