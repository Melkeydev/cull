# How Cull works, in detail

The short version is in the [README](../README.md). This page is the reference: what Cull looks
at, what it will and will not touch, and where it keeps things.

- [Which apps it finds](#which-apps-it-finds)
- [How it decides an app is unused](#how-it-decides-an-app-is-unused)
- [What it removes](#what-it-removes)
- [Undo](#undo)
- [Security check](#security-check)
- [Monthly reminder](#monthly-reminder)
- [Activity log](#activity-log)
- [Why it is quick](#why-it-is-quick)
- [Known limits](#known-limits)
- [Odds and ends](#odds-and-ends)

## Which apps it finds

There is no list of folders and no depth limit. Cull joins two sources:

- **The Applications folders**, the shared one and yours, walked all the way down. This works
  whether or not Spotlight is on.
- **Spotlight**, which knows every app bundle on every indexed disk: in Downloads, on an external
  drive, in a folder of your own.

An app from either source is listed when it stands on its own. Left out are apps inside another
app or bundle, in a hidden folder (the Trash, updaters' staging copies), in a Library folder, on
macOS's own part of the disk, on a read-only disk such as a mounted installer image, or on a disk
that carries another copy of macOS. A program that never shows a window (a crash reporter, an
updater) counts as part of the app it is filed beside. Outside the Applications folders an app is
listed once it has been opened; before that it is a download or a build. Such apps are labelled
with where they are, for example "Downloads".

**Multiple copies.** In Unused apps, copies with the same bundle identifier share one icon.
The size includes every copy and the timeline uses the most recent activity across the group.
Click the icon or its row to inspect each path and choose individual copies. Select all skips
groups. Apps with different identifiers stay separate even if they have the same name or icon.

## How it decides an app is unused

macOS has no single trustworthy "last used" value, so Cull takes the strongest evidence it finds:

1. **Running now.** Any process executing from inside the bundle, including background helpers.
   Running apps are never removed.
2. **Opened.** Spotlight's last-opened date. It is missing for many apps and is not updated when
   an app starts as a login item, which is why it is not used alone.
3. **Active.** The newest write to the app's own preferences, saved state, caches or support folder.
4. **Never opened.** No record at all. These are ordered by how long the bundle has been on disk.

**Screen Time** is optional and requires Full Disk Access. It adds recent usage from this Mac
to step 2, which can help with apps that open at login. The panel counts apps in Cull that match
the usage log. Each app counts once because macOS records usage by bundle identifier. It cannot
tell which copy you used. Choose **Show all apps, most recent first** to see time spent over
the last few weeks, including apps outside your current cutoff.

**Keep.** Point at an app in the list and click **Keep** to skip it in cleanup and monthly
reminders. Cull saves the bundle identifier in local preferences for all copies, or the path if
there’s no identifier. Kept apps stay in **All apps** and **Security**. Click the kept count above
the list and choose **Suggest again** to undo this choice.

## What it removes

The app bundle, plus Library entries whose name is exactly the app's bundle identifier or name, or
extends the identifier at a dot (`com.acme.app.helper`). Nothing is matched by substring. Data that
another installed app could own is left alone. Everything goes to the Trash; nothing is deleted.

Apps that need an administrator password are handed to Finder, which asks for it once.

`Cull --selftest` proves the whole path on the Mac it runs on without touching anything of yours:
it makes a throwaway app in `~/Applications` with three files in `~/Library`, removes it the way
the window does, checks every piece reached the Trash, puts it all back, checks again, and deletes
what it made.

## Undo

Every removal leaves a receipt: where each piece was and where it sits in the Trash. Undo in the
footer, or Undo in the top bar for older removals, moves everything back. A receipt lasts until the
Trash is emptied.

## Security check

Open **Security** to check each app’s signature on your Mac. Cull asks macOS to verify the
signed files and identify the signer without launching the app or contacting a service.
Click an app to see the details for each copy. **Unconfirmed offline** means macOS couldn’t
confirm notarization from local records. The app may still be notarized.

After a completed check, Cull saves the last verified signer for each path in
`~/Library/Application Support/Cull/signers.json`. **Signer changed** means a different team
signed the app at that location since the last verified check. A new path starts its own history.
**Stop** leaves the previous history in place. The command `Cull --security` also leaves it
unchanged.

## Monthly reminder

Off by default. Turning it on from Reminder in the top bar registers a launchd job
(`~/Library/LaunchAgents/dev.melkey.Cull.nudge.plist`) that runs `Cull --nudge` on the 1st of each
month and posts one notification if apps have been unused for six months. Turning it off removes
the job.

## Activity log

Cull writes down what it does in `~/Library/Logs/Cull/activity.log`, a text file only your account
can read. Nothing sends it anywhere. Log in the top bar shows the latest entries, opens the file in
Finder, clears it, and has the switch that turns it off; turning it off is the last line written.

One line per event: the time, the kind, and the details, separated by tabs.

```
2026-12-12T17:43:02-0800	scan	56 apps in 111 ms, Screen Time history off
2026-12-12T17:43:12-0800	removed	Sample App, 1.24 GB, moved to the Trash
2026-12-12T17:43:12-0800	moved	/Applications/Sample App.app → /Users/you/.Trash/Sample App.app
```

The log records when Cull opens, scans, reviews, removals with every path moved and where it went,
undo operations, failures, setting changes, signature check counts and monthly reminders.
It skips pointer movements, selections, searches and read-only commands. At 1 MB the file is set
aside as `activity.1.log`, replacing the one before it.

## Why it is quick

Cull does its work in its own process: no `mdls` or `du` child processes, no cache to go stale.

- **Scan.** Spotlight is asked in-process for each app's size and dates, the apps are inspected
  side by side across the processor's cores, and an app Spotlight has no size for is measured with
  `fts`, which reads sizes straight from the file system.
- **Review.** Leftovers are sized side by side the same way.
- **Icons.** Each icon is drawn once at the size it is shown and kept, rather than holding the
  system's 1024-pixel original for every app.
- **At rest.** Nothing redraws unless an icon is mid-crumble, and nothing runs when the window is
  closed.

The figures, and how to reproduce them, are in the README's
[benchmark section](../README.md#benchmark).

## Known limits

- Data nested under a vendor folder (`Application Support/Google/Chrome`) is not found.
- Background daemons installed outside the bundle keep running until the next restart.
- Apps kept inside a Library folder, such as games Steam manages, are not listed.
- An app outside the Applications folders that has never been opened is not listed, and with
  Spotlight off only the Applications folders are searched.
- A valid signature and notarization can’t guarantee an app is safe. Cull doesn’t scan for
  malware or look up known flaws in specific versions.

## Odds and ends

- The first design, a heat map of tiles, is kept at the git tag `heatmap-v1`
  (`git checkout heatmap-v1 && ./scripts/bundle.sh` rebuilds it).
- The logo, an ember app tile breaking into dust, is drawn by `swift scripts/make-icon.swift`,
  which writes `Support/AppIcon.icns`, `Support/logo.png` and `Support/logo-mark.png`.
- The interface is set in Geist and Geist Mono, bundled from `Support/Fonts` under the SIL Open
  Font License (`Support/Fonts/OFL.txt`).
- The pictures in the README are drawn by `Cull --snapshot <folder> --demo` from invented apps, so
  they show nobody's Mac.
