<p align="center">
  <img src="Support/logo-mark.png" width="96" alt="">
</p>
<h1 align="center">Cull</h1>
<p align="center">
  Find the Mac apps you stopped using, and remove them with everything they left behind.
</p>
<p align="center">
  <a href="https://github.com/Melkeydev/cull/actions/workflows/test.yml"><img src="https://github.com/Melkeydev/cull/actions/workflows/test.yml/badge.svg" alt="Tests"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 or newer">
  <img src="https://img.shields.io/badge/licence-MIT-black" alt="MIT licence">
  <img src="https://img.shields.io/badge/status-beta-d9822b" alt="Beta">
</p>

> **Beta.** Cull is new and has been used on few Macs so far. Everything it removes goes to the
> Trash and can be put back, but expect rough edges. What has and has not been checked is in the
> [checklist](CHECKLIST.md); please [report](https://github.com/Melkeydev/cull/issues) what you find.

![Cull's window: every app placed at the moment it was last used, one crumbling into dust under the pointer](docs/timeline.png)

## What it is

Cull is a small native Mac app. It shows every app on your Mac on a timeline, placed where you
last used it, so the ones gathering dust are obvious. Pick some, look over what will go, and Cull
moves each app and its leftover files to the Trash.

- **It shows you what you don't use.** Most app removers wait for you to name an app.
- **It takes the leftovers too.** Preferences, caches, containers and saved state, matched exactly.
- **Everything can be undone.** One click puts an app and all its files back where they were.
- **It is small and quick.** Under 9 MB, no dependencies, and it lists your apps in about a tenth of a second.
- **It keeps to itself.** Nothing leaves your Mac unless you ask for the security check.

## Security demo

**Preview** · See how Cull checks signatures offline and flags an app signed by a different
team. This demo uses sample apps. The current 0.1.3 beta still uses the optional online lookup.

[![Cull checks 32 sample apps and shows the current and previous signer of Fathom Browser](docs/security.gif)](https://raw.githubusercontent.com/Melkeydev/cull/main/docs/Cull-Security.mp4)

[Download the 12-second demo (1080p MP4)](https://raw.githubusercontent.com/Melkeydev/cull/main/docs/Cull-Security.mp4)

## Install

Cull runs on macOS 14 or newer, on Apple silicon and Intel. Nothing needs compiling.

**One line**

```sh
curl -fsSL https://raw.githubusercontent.com/Melkeydev/cull/main/install.sh | bash
```

This downloads the latest release, verifies it, puts `Cull.app` in `/Applications` and opens it.
[Read the script](install.sh) before you run it; it is short.

- It never asks for your password, and refuses to run with `sudo`.
- The download is checked against the SHA-256 checksum published with the release.
- If the GitHub CLI is installed and signed in, it is also checked against the release's signed
  build attestation, which proves the file was built from this repository by its release
  workflow. Set `CULL_REQUIRE_ATTESTATION=1` to refuse to install without that check.
- The app must be signed with Cull's Apple Developer ID (Melkey, LLC), or it is not installed.
- It only ever replaces a copy of Cull, and a download cut short does nothing.

**Download**

Get [Cull.zip](https://github.com/Melkeydev/cull/releases/latest/download/Cull.zip), unzip it and
drag `Cull.app` to Applications. It is signed with an Apple Developer ID and notarised by Apple,
so it opens with a double-click.

**Homebrew**

Cull is not in Homebrew's own list yet, so the first two lines tell Homebrew to read the formula
from this repository:

```sh
brew tap melkeydev/cull https://github.com/Melkeydev/cull
brew trust melkeydev/cull
brew install cull
```

Then `cull` opens it. Homebrew keeps the app in its own folder; to see it in Launchpad and
Spotlight too, run `ln -sf "$(brew --prefix)/opt/cull/Cull.app" /Applications/Cull.app`.

**From source**

```sh
git clone https://github.com/Melkeydev/cull.git && cd cull
./scripts/bundle.sh && open build/Cull.app
```

This is the only route that needs a compiler: Swift 6, which comes with Xcode 16 or newer.

| | |
|---|---|
| **Checked on** | Fresh Macs with macOS 15 and 26 on Apple silicon and macOS 15 on Intel, by the [Install workflow](.github/workflows/install.yml): each installs Cull, then removes and restores a throwaway app with it. macOS 14 is supported but has not been tried. |
| **Update** | Run the same command again, or `brew upgrade cull`. |
| **Uninstall** | Drag Cull to the Trash, or `brew uninstall cull`. What it keeps is in `~/Library/Application Support/Cull` and `~/Library/Logs/Cull`. |
| **Not yet** | A download you can double-click, and a plain `brew install cull`. Cull is not yet signed with an Apple Developer ID, so a copy downloaded in a browser is blocked by macOS until you allow it in System Settings; the two commands above do not have that problem. Homebrew's own list needs that signature too, and a project older and better known than this one is today. |

## How it works

**1. It scans.** Cull walks your Applications folders and asks Spotlight for every other app on
the Mac, then works out when each was last used from the strongest evidence macOS has: a running
process, the last time it was opened, or the last time it wrote to its own files.

<img src="docs/welcome.png" width="720" alt="The first screen of the tour: 13 apps have been gathering dust">

**2. You pick.** Each app sits on the timeline where you last used it; the bigger the icon, the
more space it takes. Drag the line to say how long counts as unused. Point at an app and it
crumbles as far as its age has earned. Click to select, on the timeline or in the list.

**3. You review.** Before anything moves, Cull lists each app and every file that would go with
it. Untick anything you want to keep.

<img src="docs/review.png" width="560" alt="The review sheet: three apps and the files that go with each">

**4. It moves them to the Trash, and can put them back.** Nothing is deleted. Cull notes where
every piece came from, so Undo restores the app and all of its files until you empty the Trash.

<img src="docs/tour.png" width="720" alt="The tour's Undo stop: remove now, change your mind later">

### The optional parts

| | What it does | To start with |
|---|---|---|
| **Screen Time history** | Reads the Mac's own usage log, so apps that open at login count as used. Needs Full Disk Access. | Off |
| **Monthly reminder** | One notification on the 1st of the month if apps have gone unused for six months. | Off |
| **Security check** | Compares your installed versions with the US National Vulnerability Database and names the version to update to. | Runs only when you press Check |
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
- The only network request is the security check. It runs when you press Check and sends the
  product names of the apps it can look up, without their versions, to nvd.nist.gov.
- The activity log is a file on your Mac that only your account can read. Turn it off or clear it
  from Log in the top bar.

## Development

```sh
swift test                                             # core tests, in throwaway folders only
build/Cull.app/Contents/MacOS/Cull --selftest          # removes and restores an app it makes itself
build/Cull.app/Contents/MacOS/Cull --list              # the scan as text
build/Cull.app/Contents/MacOS/Cull --plan Rectangle    # what removing an app would move
build/Cull.app/Contents/MacOS/Cull --snapshot shots    # draws every screen to PNG files
./scripts/bench.sh                                     # Cull's own timings on this Mac
```

All of these only read, except the self-test, which touches nothing but the throwaway app it
creates. [CONTRIBUTING.md](CONTRIBUTING.md) has the rest; [SECURITY.md](SECURITY.md) says how to
report a security problem.

## Licence

[MIT](LICENSE).
