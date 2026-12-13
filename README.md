# Cull

A small native macOS app that lists the apps you have not used in a long time and moves the ones
you pick, with their leftover files, to the Trash.

![The timeline: every app placed at the moment it was last used, the one under the pointer crumbling into dust](docs/timeline.png)

## Run

```sh
./scripts/bundle.sh          # builds build/Cull.app
open build/Cull.app

swift test                   # core tests, run against throwaway folders only
build/Cull.app/Contents/MacOS/Cull --list              # the scan as text, read-only
build/Cull.app/Contents/MacOS/Cull --plan Rectangle    # what removing an app would trash, read-only
build/Cull.app/Contents/MacOS/Cull --security iTerm    # looks one app up for known vulnerabilities
build/Cull.app/Contents/MacOS/Cull --nudge             # what the monthly reminder would say
build/Cull.app/Contents/MacOS/Cull --snapshot shots    # draws the screens to PNG files
build/Cull.app/Contents/MacOS/Cull --selftest          # removes and restores a throwaway app it makes
./scripts/bench.sh           # times the scan, launch and review step; read-only
./scripts/release.sh         # zips the app for a release; signs and notarises when told how
```

Requires macOS 14 or newer and the Swift 6 toolchain. No dependencies.

The window is a timeline of the Applications folders, from today on the left to years ago on the
right. Each app sits at the moment it was last used, its icon as large as the space it takes.
Point at one and it crumbles into dust as far as its age has earned. A cut line marks how
long counts as unused: drag it, or click a time on the axis, and everything past it is a
candidate. The table beside it holds the exact figures; a click on a column heading sorts by that
column.

The first time Cull opens, a four-stop tour covers the window: your own dustiest apps, then Undo,
Screen Time and the Reminder, each with a picture you can play with and, for the two optional
ones, the real switch. The question mark in the top bar shows it again.

![The tour's Undo stop](docs/tour.png)

An earlier design, a heat map of tiles, is kept at the git tag `heatmap-v1`
(`git checkout heatmap-v1 && ./scripts/bundle.sh` rebuilds it).

The logo, an ember app tile breaking into dust, is drawn by `swift scripts/make-icon.swift`, which
writes `Support/AppIcon.icns`, `Support/logo.png` and `Support/logo-mark.png` (the mark alone on a
clear background).

The interface is set in Geist and Geist Mono, bundled from `Support/Fonts` under the SIL Open Font
License (`Support/Fonts/OFL.txt`).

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

## How it decides an app is unused

macOS has no single trustworthy "last used" value, so Cull takes the strongest evidence it finds:

1. **Running now.** Any process executing from inside the bundle, including background helpers.
   Running apps are never removed.
2. **Opened.** Spotlight's last-opened date. It is missing for many apps and is not updated when
   an app starts as a login item, which is why it is not used alone.
3. **Active.** The newest write to the app's own preferences, saved state, caches or support folder.
4. **Never opened.** No record at all. These are ordered by how long the bundle has been on disk.

**Screen Time history** (Screen Time in the top bar, off by default) adds the Mac's own usage log to step 2. It sees
apps that start at login and shows time spent, but macOS only lets an app read it with Full Disk
Access, and it reaches back a few weeks.

## What it removes

The app bundle, plus Library entries whose name is exactly the app's bundle identifier or name, or
extends the identifier at a dot (`com.acme.app.helper`). Nothing is matched by substring. Data that
another installed app could own is left alone. Everything goes to the Trash; nothing is deleted.

Apps that need an administrator password are handed to Finder, which asks for it once.

<img src="docs/review.png" width="640" alt="The review sheet: each app about to be removed and the files that go with it">

`Cull --selftest` proves the whole path on the Mac it runs on without touching anything of yours:
it makes a throwaway app in `~/Applications` with three files in `~/Library`, removes it the way
the window does, checks every piece reached the Trash, puts it all back, checks again, and deletes
what it made.

## Undo

Every removal leaves a receipt: where each piece was and where it sits in the Trash. Undo in the
footer, or Undo in the top bar for older removals, moves everything back. A receipt lasts until the
Trash is emptied.

## Security check

The Security view compares installed versions with the US National Vulnerability Database and
names the version to update to. It runs only when asked. Only product names are sent to
nvd.nist.gov; versions are compared on the Mac. Results are kept in
`~/Library/Application Support/Cull/security.json`.

The database knows products by its own names, not bundle identifiers, so coverage is the table in
`Sources/CullCore/KnownProducts.swift` (about 50 common apps). Apps outside it are shown as not
checked, never as safe. Without an API key the database allows one lookup every six seconds, so a
full check takes a few minutes.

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

Recorded: Cull opening, each scan, each review of a selection, each removal with every path moved
and where it went, each undo, anything that failed and why, every switch flipped, each security
check with the app names whose product names were sent, and each run of the monthly reminder. Not
recorded: what you point at, select or search for, and the read-only commands under Run. At 1 MB
the file is set aside as `activity.1.log`, replacing the one before it.

<img src="docs/log.png" width="400" alt="The activity log panel, with its switch">

## Speed

Cull does its work in its own process: no `mdls` or `du` child processes, no cache to go stale.

- **Scan.** Spotlight is asked in-process for each app's size and dates, the apps are inspected
  side by side across the processor's cores, and an app Spotlight has no size for is measured with
  `fts`, which reads sizes straight from the file system.
- **Review.** Leftovers are sized side by side the same way.
- **Icons.** Each icon is drawn once at the size it is shown and kept, rather than holding the
  system's 1024-pixel original for every app.
- **At rest.** Nothing redraws unless an icon is mid-crumble, and nothing runs when the window is
  closed.

`./scripts/bench.sh` prints the figures for the Mac it runs on, and times Mole's
`mo uninstall --list` beside them when Mole is installed. On the Mac this was written on (49 apps,
other work running, 10 December 2026, Mole 1.76.0):

| Listing the installed apps | Time |
|---|---|
| `Cull --list` | 110 ms |
| `mo uninstall --list` | 11.8 s |
| `mo uninstall --list` without its Homebrew lookup | 9.0 s |

Both are whole-command times, repeated five times with the same result. A second pass while the
Mac was busier gave 230 ms for Cull and 20 s for Mole. Mole lists 54 apps and Cull 57: the same 54,
plus three in Downloads that Mole's fixed folder list does not reach. Cull is 3.5 MB on disk and Mole 12 MB; Cull
holds 65 MB of memory with its window open.

## Known limits

- Data nested under a vendor folder (`Application Support/Google/Chrome`) is not found.
- Background daemons installed outside the bundle keep running until the next restart.
- Apps kept inside a Library folder, such as games Steam manages, are not listed.
- An app outside the Applications folders that has never been opened is not listed, and with
  Spotlight off only the Applications folders are searched.
- The security check matches by version number alone. A vendor that patches without changing the
  version, or a database entry with a wrong range, gives a wrong answer.

## Licence

MIT, in `LICENSE`. `CONTRIBUTING.md` says how to build and what a change needs; `SECURITY.md` says
how to report a security problem; `CHECKLIST.md` is what is left before a first release.
