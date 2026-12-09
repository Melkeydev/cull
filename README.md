# Cull

A small native macOS app that lists the apps you have not used in a long time and moves the ones
you pick, with their leftover files, to the Trash.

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
```

Requires macOS 14 or newer and the Swift 6 toolchain. No dependencies.

The window is a heat map of the Applications folders: each tile's area is the app's size and its
colour is how long the app has been idle. The list beside it holds the exact figures.

The interface is set in Geist and Geist Mono, bundled from `Support/Fonts` under the SIL Open Font
License (`Support/Fonts/OFL.txt`).

## How it decides an app is unused

macOS has no single trustworthy "last used" value, so Cull takes the strongest evidence it finds:

1. **Running now.** Any process executing from inside the bundle, including background helpers.
   Running apps are never removed.
2. **Opened.** Spotlight's last-opened date. It is missing for many apps and is not updated when
   an app starts as a login item, which is why it is not used alone.
3. **Active.** The newest write to the app's own preferences, saved state, caches or support folder.
4. **Never opened.** No record at all. These are ordered by how long the bundle has been on disk.

**Screen Time history** (Options, off by default) adds the Mac's own usage log to step 2. It sees
apps that start at login and shows time spent, but macOS only lets an app read it with Full Disk
Access, and it reaches back a few weeks.

## What it removes

The app bundle, plus Library entries whose name is exactly the app's bundle identifier or name, or
extends the identifier at a dot (`com.acme.app.helper`). Nothing is matched by substring. Data that
another installed app could own is left alone. Everything goes to the Trash; nothing is deleted.

Apps that need an administrator password are handed to Finder, which asks for it once.

## Undo

Every removal leaves a receipt: where each piece was and where it sits in the Trash. Undo in the
footer, or the clock button for older removals, moves everything back. A receipt lasts until the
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

Off by default. Turning it on in Options registers a launchd job
(`~/Library/LaunchAgents/dev.cull.Cull.nudge.plist`) that runs `Cull --nudge` on the 1st of each
month and posts one notification if apps have been unused for six months. Turning it off removes
the job.

## Known limits

- Data nested under a vendor folder (`Application Support/Google/Chrome`) is not found.
- Background daemons installed outside the bundle keep running until the next restart.
- Apps outside `/Applications` and `~/Applications` are not scanned.
- The security check matches by version number alone. A vendor that patches without changing the
  version, or a database entry with a wrong range, gives a wrong answer.
