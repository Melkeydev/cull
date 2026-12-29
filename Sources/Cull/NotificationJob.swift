import CullCore
import Foundation
@preconcurrency import UserNotifications

extension NotificationJob {
    private var schedule: NotificationSchedule {
        NotificationSchedule(job: self, file: plistURL, launch: NotificationSchedule.launchctl)
    }

    private var appExecutable: String? {
        guard Bundle.main.bundleIdentifier == CullBuild.current.rawValue,
              Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return Bundle.main.executablePath
    }

    var isInstalled: Bool { schedule.installedExecutable != nil }
    var isCurrent: Bool { appExecutable != nil && schedule.installedExecutable == appExecutable }

    /// Only a switch in the window asks for permission. Scheduled runs never prompt.
    func enable() async -> String? {
        guard let appExecutable else { return "Open \(CullBuild.current.name) as an app to enable notifications." }
        let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) ?? false
        guard allowed else {
            return "Notifications are off for \(CullBuild.current.name). Allow them in System Settings, then turn this on again."
        }
        return schedule.install(appExecutable)
    }

    func disable() -> String? {
        if let issue = schedule.remove() { return issue }
        if self == .signingAlerts {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [label])
        }
        return nil
    }

    /// Follow a move of an already configured app. Don't recreate a deleted schedule.
    func refresh() -> String? {
        guard let appExecutable, let prior = schedule.installedExecutable, prior != appExecutable else { return nil }
        return schedule.install(appExecutable)
    }
}

/// Tests supply a private folder and a stand-in for launchctl.
struct NotificationSchedule {
    let job: NotificationJob
    let file: URL
    let launch: ([String]) -> Int32
    private var domain: String { "gui/\(getuid())" }

    private var installed: Data? {
        // macOS exposes some base paths through system links. Pin the actual
        // LaunchAgents folder and reject links at both the folder and the file.
        let folder = file.deletingLastPathComponent()
        guard folder.resolvingSymlinksInPath().path == folder.path else { return nil }
        let directory = open(folder.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard directory >= 0 else { return nil }
        defer { close(directory) }
        let fd = openat(directory, file.lastPathComponent, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_size > 0, info.st_size <= 64 * 1024,
              let data = try? handle.read(upToCount: Int(info.st_size) + 1), data.count == info.st_size,
              job.executable(in: data) != nil else { return nil }
        return data
    }

    var installedExecutable: String? { installed.flatMap(job.executable) }

    private func unload() -> Bool {
        let service = "\(domain)/\(job.label)"
        return launch(["bootout", service]) == 0 || launch(["print", service]) > 0
    }

    func remove() -> String? {
        guard let prior = installed else { return nil }
        guard unload(), installed == prior, unlink(file.path) == 0 else {
            return "Couldn’t remove this schedule. Check your LaunchAgents folder."
        }
        return nil
    }

    func install(_ executable: String) -> String? {
        let folder = file.deletingLastPathComponent()
        let prior = installed
        func load(_ expected: Data) -> Bool {
            installed == expected && launch(["bootstrap", domain, file.path]) == 0
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard folder.resolvingSymlinksInPath().path == folder.path else {
                return "The LaunchAgents folder is redirected. Cull left it alone."
            }
            let data = try job.plist(executable: executable)
            guard job.executable(in: data) == executable else { return "Open the installed app to enable notifications." }
            // An unrelated item, including a link, can never be the first install.
            if let prior {
                guard installed == prior, unload(), installed == prior else { return "Couldn’t update this schedule." }
                do { try data.write(to: file, options: .atomic) }
                catch {
                    _ = load(prior)
                    throw error
                }
            } else {
                try data.write(to: file, options: .withoutOverwriting)
            }
            guard load(data) else {
                if installed == data {
                    if let prior {
                        // The previous job was unloaded before the move. Restoring
                        // its file alone would leave it inactive until next login.
                        try prior.write(to: file, options: .atomic)
                        _ = load(prior)
                    } else { _ = unlink(file.path) }
                }
                return "macOS did not accept this schedule. Check Login Items in System Settings."
            }
            return nil
        } catch { return "Couldn’t write this schedule. Check your LaunchAgents folder." }
    }

    static func launchctl(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
