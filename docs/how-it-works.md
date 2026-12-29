# How Cull works

This guide covers Cull 0.1.7 and the signing alerts preview.
[Try a sample app](preview.md) or [read the changelog](../CHANGELOG.md).

## Which apps it finds

Cull walks `/Applications` and `~/Applications`, including subfolders, and asks Spotlight for
apps on other indexed disks and in folders such as Downloads. With Spotlight off, the walk
still works. Outside Applications, Cull looks for an open record for that copy or a running
process before including it.

The scan skips nested apps, hidden directories, system apps on the sealed volume, Library
folders and read-only installer images. Spotlight results on a disk containing another macOS
installation are also excluded. Background-only helpers filed below the top level usually
belong to another app and are omitted.

**Search** with ⌘F in Unused apps. A name, filename or bundle identifier can match any
listed copy, including a recent or kept app. Escape clears the search and restores the cutoff.
If a selection is hidden, the footer says how many apps will still be reviewed.

**Copies** with the same bundle identifier share a row and a timeline icon. A common icon
or name alone is insufficient. Click the group to see the paths and versions. Choose copies
individually or inspect one. Select all skips groups. The newest activity in the group
determines its position. A running copy keeps the group out of unused suggestions.

## How it decides an app is unused

The first view starts at six months, largest apps first. Use the menu next to search or
drag the line to change the cutoff. A date is an estimate. Point at a row for the evidence.

- **In use** means a process is running from inside the bundle, including a background helper.
- **Open record** uses Spotlight’s last-opened date, which can miss login items.
- **File activity** means a write to preferences, saved state, caches, HTTP storage or
  application support is newer than the last recorded opening. An updater can write files too.
- **Unknown** means Cull found neither record. If it can estimate when the bundle arrived
  from file dates, Cull shows that month and uses it for the cutoff. With no usable date, an
  app stays out of time-based suggestions.

**Screen Time** starts off and requires Full Disk Access. It adds recent usage on this Mac
and can supply a later opening date. macOS records time by bundle identifier, so the same
record can cover several copies. The panel counts each matching app once. Choose
**Show all apps, most recent first** to see usage beyond the cutoff.

**Keep** excludes an app from cleanup and monthly reminders. Choose it on a row or during
inspection. The choice covers all copies with the same identifier or the exact path if
there’s no identifier. Kept apps remain in All apps, search and Security. Open the kept
count above the list and choose **Suggest again** to reverse the choice.

## Inspect one app

Drop a local `.app` on the window, press ⌘O or right-click a row. Cull checks that copy
without launching it or selecting it for removal. You can inspect an unopened download
even when it’s absent from the list. An unlisted app gets a signature check and bundle
size only. It can’t borrow a listed copy’s files or removal action.

Use the actual app bundle. The inspector rejects remote volumes, links that redirect
the path, malformed metadata and property lists larger than 16 MiB.

For a listed app, the storage bar separates the app, matches in `~/Library/Caches` and
other related files. The estimate omits files that a remaining copy could own.
**Review removal** starts a fresh review of that path alone, keeping any other selections
separate. The read-only command `Cull --inspect /path/to/Example.app` checks a single copy
without updating signing history.

## What it removes

Only apps directly inside `/Applications` or `~/Applications`, or one folder below them,
are eligible. Cull excludes running apps, kept apps, nested bundles and both Cull builds.
**Unused** estimates the size of eligible copies. **All apps** and search show all listed
copies, including ones outside the removal folders. The list shows app sizes. Review adds the
sizes of the included files.

Select an app once. Review automatically includes the caches, preferences and other files
Cull matched to it. Even caches can hold personal downloads. Use the magnifying glass to
reveal a path in Finder. Uncheck a path to keep it, or choose **App only** or **Apps only**
to keep all the related files. **Include all files** restores the default selection.
The total updates with each change. Nothing moves until you click **Move to Trash**.

[LeftoverFinder](../Sources/CullCore/LeftoverFinder.swift) checks direct children of specific
user and system Library folders. Matches use an app’s identifier, an extension of that
identifier at a dot, or an exact name in selected folders. Group Containers have separate
identifier rules. Cull skips ambiguous matches it recognizes, symlinks and protected paths.
File names can’t prove ownership. Check the paths before confirming.

Cull rechecks the inventory, running state, selected paths and file identities before
removal. A detected change stops the review. Newly discovered files are never added to your
choices. If any selected app fails to move or its move can’t be verified, all related files
stay in place. Other apps in the batch may already have moved. Cull rechecks any included
files after the apps move in case something changed while Finder was waiting. Individual
files can still fail to move. Cull reports problems and records confirmed moves.

macOS may ask for permission to control Finder. Finder may request an administrator password.
There’s no privileged helper. The operating system can still change a path between a check
and a move.

## Undo

The footer’s **Undo** restores the last batch. The top bar lists earlier removals. Receipts
record the paths of items that reached the Trash in `~/Library/Application Support/Cull/receipts.json`.
New receipts also record file identities so a different item under the same Trash name
can’t silently take the old one’s place.

Restoration needs the original item in the Trash, access to it and a free destination.
For older receipts without file identities, use **Show in Trash** to verify the items
and choose **Put Back** in Finder. A differently signed build can lose access to things
another copy moved. Emptying the Trash ends recovery through Cull.

Trash still occupies disk space. The estimates use Spotlight and allocated file sizes.
APFS clones, shared blocks, inaccessible files and snapshots can change how much space
is actually recovered.

## Security check

Open **Security** to verify signatures on this Mac. Cull asks macOS to check the signed
files, nested code and signer with network access disabled for verification. Select a row
to see the result for each copy. Search by app, signing name or team ID. Filtering the
list leaves all checks and timeline warnings active.

**Unconfirmed offline** means local records didn’t confirm notarization. A valid signature
identifies the signing team when verifiable and helps check file integrity. Neither signing
nor notarization can guarantee an app is safe. Cull doesn’t scan for malware or look up
known vulnerabilities.

After a completed check, Cull remembers the first verified team per path in
`~/Library/Application Support/Cull/signers.json`. **Signer changed** stays visible across
rescans. If you confirm the change with the developer, choose **Remember new team** in
signing details. Cull rechecks that copy before saving. A new path starts its own history.
Teams already overwritten in older versions can’t be recovered. **Stop**, individual
inspections and `Cull --security` leave the history unchanged.

## Daily signing alerts in the preview

Choose **Security → Alerts off** and turn on **Daily signing alerts** to allow notifications.
At 11 a.m. local time, macOS starts a single check of local apps in `/Applications` and
`~/Applications`, including kept copies. If the Mac is asleep, the check can run on wake.
Cull checks one bundle at a time and exits. It does not watch apps in real time.

Each check uses the same verified team history as Security. A first verified team at a
path becomes its starting point. A different verified team or a previously signed app
becoming unsigned can trigger one notification for that day's changes. An unreadable
signature or a new app with no history won't trigger an alert. The notification shows
counts only. Click it to check again in Security. Review the highlighted copy and verify
unexpected changes with the developer.

Cull stores local fingerprints of delivered changes in preferences to avoid repeating
the same alert. Turning alerts off clears those fingerprints and removes the schedule.
The signing history and monthly reminder are independent.

This option installs `~/Library/LaunchAgents/dev.melkey.Cull.signing-alerts.plist`.
Cull Preview uses `dev.melkey.CullPreview.signing-alerts.plist`. The job runs the
installed app with `--check-signers` and checks the saved opt-in before scanning.
It never opens the apps it checks, approves a changed team or moves files.

## Optional agent skill

[Install the Cull skill](agents.md) to let Codex or Claude Code discover Cull in a new chat.
It links the instructions and helper bundled with Cull into the selected client’s skills
folder. No account, background process or network service is added to Cull.

The helper requests read-only JSON. Paths require an explicit option. Your agent may send
the results to its provider. To open Review for a particular copy, the agent can request
that Cull check the app again and rebuild the list of files. You choose what to move in
the window. The helper cannot confirm removal, undo it or remember a signing team.

## Monthly reminder

This is optional. Reminder installs `~/Library/LaunchAgents/dev.melkey.Cull.nudge.plist`.
On the first of each month at 10 a.m., launchd runs `Cull --nudge`. It posts at most one
notification for eligible apps unused for six months. **Keep** applies even if the window
is closed. Turning the reminder off removes the job.

## Activity log

**Log** shows recent events, opens the file in Finder, clears it or turns logging off.
The log starts on and records scans, reviews, moves with paths, Undo, failures, settings,
signature check counts and reminders. Searches and read-only commands are omitted. At
1 MB, `~/Library/Logs/Cull/activity.log` rotates to `activity.1.log`. Cull keeps one older
file. Review app names and paths before sharing any log.

Cull Preview uses separate preferences, `Cull Preview` support and log folders, and a
`dev.melkey.CullPreview.nudge` job. It works with real apps and the same macOS Trash.

Choose **View Latest Release on GitHub** from the app menu to open the public release
page in your browser. Cull sends no app inventory or version information with the link.

## Why it is quick

The list opens with the names and activity records Cull found. Search and Review work
while missing sizes show **Measuring…**. Cull reads Spotlight first and walks up to four
bundles at once in the background. These walks pause in Security and resume when you
return to Unused apps. The headline shows an app count until the sizes for
that view are available. Unreadable bundles can leave an estimate incomplete.

On a rescan, Cull can reuse a measurement for up to two minutes in the same window.
It checks the bundle, its metadata and key directories for changes. A deeply nested edit
can escape those checks. Inspection and Review remeasure pending or cached sizes. Related
files are always measured on demand. Signature checks never use cached verdicts.

Run `Cull --bench` to compare app discovery, first draw, sizing and a repeat scan.
The [original benchmark](../README.md#benchmark) explains the older comparison and its limits.

## Known limits

- Data nested inside a vendor folder such as `Application Support/Google/Chrome` is missed.
- Background services outside an app bundle can continue running. For an app with its own
  uninstaller, follow the [developer’s removal instructions](https://support.apple.com/en-us/102610).
- Apps managed inside a Library folder, including many Steam games, are absent from the list.
- A missing or stale Spotlight record, a disconnected drive or restricted file access can
  hide copies and data. Uncheck any paths you’re unsure about.

## Odds and ends

The original heat map is tagged `heatmap-v1`. The app icon comes from
[make-icon.swift](../scripts/make-icon.swift). Geist and Geist Mono are bundled under
the [SIL Open Font License](../Support/Fonts/OFL.txt). The screenshots use fictional apps
from `Cull --snapshot <folder> --demo`.
