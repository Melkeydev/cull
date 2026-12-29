import Foundation

/// The opt-in monthly reminder: a launchd job that runs `Cull --nudge`, which posts one
/// notification if apps have gone unused. Nothing runs in the background between those moments.
public enum NudgeAgent {
    public static let label = CullBuild.current.reminderLabel
    public static let plistURL = URL.libraryDirectory.appending(path: "LaunchAgents/\(label).plist")

    /// A job that runs `<executable> --nudge` at 10:00 on the first of each month. launchd runs it
    /// at the next wake if the Mac was asleep then.
    public static func plist(executable: String) throws -> Data {
        try PropertyListSerialization.data(
            fromPropertyList: [
                "Label": label,
                "ProgramArguments": [executable, "--nudge"],
                "StartCalendarInterval": ["Day": 1, "Hour": 10, "Minute": 0],
                "ProcessType": "Background",
            ], format: .xml, options: 0)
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
