import Foundation

/// Independent, per-user schedules. Neither job runs between calendar events.
package enum NotificationJob: Sendable {
    case reminder, signingAlerts

    package var label: String {
        self == .reminder ? CullBuild.current.reminderLabel : CullBuild.current.signingAlertsLabel
    }
    package var plistURL: URL { URL.libraryDirectory.appending(path: "LaunchAgents/\(label).plist") }
    package var argument: String { self == .reminder ? "--nudge" : "--check-signers" }

    private var schedule: [String: Int] {
        self == .reminder
            ? ["Day": 1, "Hour": 10, "Minute": 0]
            : ["Hour": 11, "Minute": 0]
    }

    package func plist(executable: String) throws -> Data {
        return try PropertyListSerialization.data(
            fromPropertyList: [
                "Label": label,
                "ProgramArguments": [executable, argument],
                "StartCalendarInterval": schedule,
                "ProcessType": "Background",
            ], format: .xml, options: 0)
    }

    /// Only replace a schedule created for this feature and this build.
    package func executable(in data: Data) -> String? {
        guard let job = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              job.count == 4, job["Label"] as? String == label, job["ProcessType"] as? String == "Background",
              job["StartCalendarInterval"] as? [String: Int] == schedule,
              let args = job["ProgramArguments"] as? [String],
              args.count == 2, args[1] == argument, args[0].hasPrefix("/"),
              !args[0].contains("\0"), !args[0].split(separator: "/").contains(".."),
              args[0].hasSuffix("/Contents/MacOS/" + CullBuild.current.name) else { return nil }
        return args[0]
    }
}

/// The opt-in monthly reminder: a launchd job that runs `Cull --nudge`, which posts one
/// notification if apps have gone unused. Nothing runs in the background between those moments.
public enum NudgeAgent {
    public static let label = NotificationJob.reminder.label
    public static let plistURL = NotificationJob.reminder.plistURL

    /// A job that runs `<executable> --nudge` at 10:00 on the first of each month. launchd runs it
    /// at the next wake if the Mac was asleep then.
    public static func plist(executable: String) throws -> Data {
        try NotificationJob.reminder.plist(executable: executable)
    }

    /// What the reminder says, or nil when no app has been idle long enough to be worth one.
    public static func message(
        for apps: [AppInfo], idleDays: Int, idleLabel: String,
        excluding kept: KeptApps = KeptApps(), now: Date = .now
    ) -> (title: String, body: String)? {
        let idle = apps.filter { !kept.contains($0) && $0.usage != .running && $0.idleDays(now: now) >= idleDays }
        guard !idle.isEmpty else { return nil }
        let count = idle.count == 1 ? "1 app" : "\(idle.count) apps"
        let size = idle.allSatisfy(\.hasSize)
            ? "They take up \(idle.reduce(0) { $0 + $1.size }.formatted(.byteCount(style: .file))). " : ""
        return ("\(count) unused for \(idleLabel) or more", "\(size)Open \(CullBuild.current.name) to review them.")
    }
}
