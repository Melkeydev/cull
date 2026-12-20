<p align="center">
  <img src="Support/logo-mark.png" width="96" alt="">
</p>
<h1 align="center">Cull</h1>
<p align="center">
  Find the Mac apps you stopped using and remove them along with the files you choose.
</p>
<p align="center">
  <a href="https://github.com/Melkeydev/cull/actions/workflows/test.yml"><img src="https://github.com/Melkeydev/cull/actions/workflows/test.yml/badge.svg" alt="Tests"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 or newer">
  <img src="https://img.shields.io/badge/licence-MIT-black" alt="MIT licence">
  <img src="https://img.shields.io/badge/status-beta-d9822b" alt="Beta">
</p>

**[Download Cull for Mac](https://github.com/Melkeydev/cull/releases/latest/download/Cull.zip)** · [Installation options](#install)

> **Beta.** Review your selection before moving anything to the Trash. Keep the items there
> until you're sure you won't need them. See [what we've tested](CHECKLIST.md) or
> [report a bug](https://github.com/Melkeydev/cull/issues).

![Cull's window: every app placed at the moment it was last used, one crumbling into dust under the pointer](docs/timeline.png)

## What it is

Cull is a native Mac app that shows your apps on a timeline by last use. Pick the ones gathering
dust, review their files, then move your selection to the Trash.

- **It shows you what you don't use.** Most app removers wait for you to name an app.
- **It takes the leftovers too.** Preferences, caches, containers and saved state, matched exactly.
- **You can change your mind.** Use Undo while the app and its files are still in the Trash.
- **It is small and quick.** Under 9 MB, no dependencies, and it lists your apps in about a tenth of a second.
- **It works offline.** Even the security check runs on your Mac.

## Security demo

Open **Security** to see who signed each app. Cull checks signatures offline and flags changes
in the signing team since your last check. This 12-second demo uses sample apps.

[![Cull checks 32 sample apps and shows the current and previous signer of Fathom Browser](docs/security.gif)](https://raw.githubusercontent.com/Melkeydev/cull/main/docs/Cull-Security.mp4)

[Download the demo (1080p MP4)](https://raw.githubusercontent.com/Melkeydev/cull/main/docs/Cull-Security.mp4)

## Install

Cull runs on macOS 14 or newer, on Apple silicon and Intel.

**Download**

[Download Cull.zip](https://github.com/Melkeydev/cull/releases/latest/download/Cull.zip), unzip it,
then drag `Cull.app` to Applications and double-click to open it. Cull is signed by Melkey, LLC
and notarised by Apple.

**Terminal**

```sh
curl -fsSL https://raw.githubusercontent.com/Melkeydev/cull/main/install.sh | bash
```

The [installer](install.sh) downloads the latest release, verifies it and opens Cull. It uses
`/Applications` if you can write there, otherwise `~/Applications`.

- It never asks for your password, and refuses to run with `sudo`.
- The download is checked against the SHA-256 checksum published with the release.
- If you're signed in to the GitHub CLI, the installer also verifies the release's signed
  build attestation. Set `CULL_REQUIRE_ATTESTATION=1` to require this check for downloaded releases.
- The installer checks that the downloaded app is signed with Melkey, LLC's Apple Developer ID.
- If it can't download the release or its checksum, it tries to build from source with Swift 6.
  A local build has a different signature, which can affect Undo.

**Homebrew**

Cull uses its own Homebrew tap. Run all three commands the first time you install it.

```sh
brew tap melkeydev/cull https://github.com/Melkeydev/cull
brew trust melkeydev/cull
brew install cull
```

Run `cull` to open it. Homebrew keeps the app in its own folder. If Cull isn't already in
Applications, you can add a shortcut with `ln -s "$(brew --prefix)/opt/cull/Cull.app" /Applications/`.

**From source**

```sh
git clone https://github.com/Melkeydev/cull.git && cd cull
./scripts/bundle.sh && open build/Cull.app
```

Building from source requires Swift 6, included with Xcode 16 or newer.

| | |
|---|---|
| **Checked on** | Fresh Macs with macOS 15 and 26 on Apple silicon and macOS 15 on Intel, by the [Install workflow](.github/workflows/install.yml): each installs Cull, then removes and restores a throwaway app with it. macOS 14 is supported but has not been tried. |
| **Update** | Quit Cull. Replace the app with a fresh download, rerun the installer or use `brew upgrade cull`, depending on how you installed it. |
| **Uninstall** | Turn off Reminder if enabled, then quit Cull. Drag it to the Trash or run `brew uninstall cull`. Its local data stays in `~/Library/Application Support/Cull` and `~/Library/Logs/Cull`. |

## How it works

**1. It scans.** Cull walks your Applications folders and asks Spotlight for every other app on
the Mac, then works out when each was last used from the strongest evidence macOS has: a running
process, the last time it was opened, or the last time it wrote to its own files.

<img src="docs/welcome.png" width="720" alt="The first screen of the tour: 13 apps have been gathering dust">

**2. You pick.** Each app sits on the timeline where you last used it; the bigger the icon, the
more space it takes. Drag the line to say how long counts as unused. Point at an app and it
crumbles as far as its age has earned. Click to select, on the timeline or in the list.

**3. You review.** Click **Review and remove** to see the files Cull found for each app.
Untick any files you want to keep. Nothing moves until you click **Move to Trash**.

<img src="docs/review.png" width="560" alt="The review sheet: three apps and the files that go with each">

**4. You can undo a removal.** Click **Undo** after a move. For earlier removals, open
**Undo** in the top bar and click **Put back** next to the app. Once you empty the Trash,
Cull can no longer restore those items.

If Undo fails, choose **Show in Trash** when available, then right-click the item in Finder
and choose **Put Back**. This can happen if you removed the app with an unsigned build
and upgraded to a signed release.

<img src="docs/tour.png" width="720" alt="The tour's Undo stop: remove now, change your mind later">

### The optional parts

| | What it does | To start with |
|---|---|---|
| **Screen Time history** | Reads the Mac's own usage log, so apps that open at login count as used. Needs Full Disk Access. | Off |
| **Monthly reminder** | One notification on the 1st of the month if apps have gone unused for six months. | Off |
| **Security check** | Shows who signed each app, checks its signature and flags changes in the signing team. | Starts when you open Security |
| **Activity log** | Writes what Cull did, path by path, to a text file on your Mac. | On, with a switch |

<img src="docs/log.png" width="400" alt="The activity log panel, with its switch">

The details are in **[docs/how-it-works.md](docs/how-it-works.md)**: which apps are listed, how
"unused" is decided, exactly which files count as leftovers, and the known limits.

## Benchmark

Run on a Mac that is nobody's: GitHub's macOS 26 runner, a virtual Apple M1 with 25 apps, on
13 December 2026. Each command ran three times; the table shows the middle one.

| | Cull | [Mole](https://github.com/tw93/mole) | [Pearcleaner](https://github.com/alienator88/Pearcleaner) | [PureMac](https://github.com/momenbasel/PureMac) | [AppCleaner](https://freemacsoft.net/appcleaner/) |
|---|---|---|---|---|---|
| **List every installed app** | **58 ms** | 6.3 s | no command | no command | no command |
| **Find the files that go with one app** | **142 ms** | 6.5 s | 687 ms | no command | no command |
| **Size on disk** | 8.6 MB | 12 MB | 14 MB | 12 MB | 7.5 MB |
| Version | 0.1.0 | 1.76.0 | 5.4.3 | 3.4.0 | 3.7.0 |
| Kind | window | terminal | window, with commands | window | window |
| Licence | MIT | GPL-3.0 | Apache 2.0 with Commons Clause | MIT | free, closed source |

How to read it:

- **Only commands were timed.** Cull, Mole and Pearcleaner can be asked from a terminal; PureMac
  and AppCleaner do this work only in their windows, which a script cannot time fairly, so they
  appear for size alone. Paid apps were not installed.
- **The one app was Google Chrome.** On that machine Cull and Mole listed the app alone.
  Pearcleaner listed six paths, among them a second app (Google Chrome for Testing) and a Safari
  cache folder. Cull matches names exactly on purpose; the cost is that it misses data nested
  under a vendor's folder, such as `Application Support/Google/Chrome`.
- **Size is the released build**, which runs on both Apple silicon and Intel. Built for one kind
  of Mac, Cull is 5.1 MB.
- **A virtual machine is noisy.** A run earlier the same hour gave 50 ms and 5.2 s for the
  listing. On the author's Mac (Apple M2 Ultra, 56 apps) it was 118 ms for Cull and 11.2 s for Mole.

To run it yourself: `./scripts/compare.sh` measures whichever of these tools are installed, and
the [Benchmark workflow](.github/workflows/bench.yml) installs them all on a fresh runner.
[The run behind this table](https://github.com/Melkeydev/cull/actions/runs/49059023325).

## Privacy

- Cull has no account, no analytics and no update check.
- Security keeps the last verified signer for each app path on your Mac. Cull never uploads your app list.
- The activity log is a file on your Mac that only your account can read. Turn it off or clear it
  from Log in the top bar.

## Development

```sh
swift test                                             # core tests, in throwaway folders only
build/Cull.app/Contents/MacOS/Cull --selftest          # removes and restores an app it makes itself
build/Cull.app/Contents/MacOS/Cull --list              # the scan as text
build/Cull.app/Contents/MacOS/Cull --plan Rectangle    # what removing an app would move
build/Cull.app/Contents/MacOS/Cull --security Cull     # check signatures without updating history
build/Cull.app/Contents/MacOS/Cull --snapshot shots    # draws every screen to PNG files
./scripts/bench.sh                                     # Cull's own timings on this Mac
```

All of these only read, except the self-test, which touches nothing but the throwaway app it
creates. [CONTRIBUTING.md](CONTRIBUTING.md) has the rest; [SECURITY.md](SECURITY.md) says how to
report a security problem.

## Licence

[MIT](LICENSE).
