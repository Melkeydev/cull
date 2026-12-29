<p align="center">
  <img src="Support/logo-mark.png" width="84" alt="">
</p>
<h1 align="center">Cull for Mac</h1>
<p align="center">
  Find unused apps, check who signed them and choose what goes to the Trash.
</p>
<p align="center">
  <strong><a href="https://github.com/Melkeydev/cull/releases/latest/download/Cull.zip">Download Cull for macOS</a></strong> ·
  <a href="#security-demo">Watch the 12-second demo</a> ·
  <a href="#install">Other ways to install</a>
</p>
<p align="center">
  Free, open-source beta · macOS 14+ · Apple silicon and Intel<br>
  Signed by Melkey, LLC and notarized by Apple
</p>

![Cull lists the largest unused apps first. A timeline shows when each sample app was last active.](docs/timeline.png)

Cull is a native macOS app uninstaller. It works offline without an account, analytics or a
subscription. You can start without granting Full Disk Access.

1. **Find an app.** Drag the line to change the cutoff, search all apps or drop one from Finder to inspect it.
2. **Review the files.** Select an app once. Cull includes its matched caches and related files.
   Uncheck anything you want to keep, then choose **Move to Trash**.
3. **Change your mind.** Click **Undo** to put items back. Keep them in the Trash until you’re
   sure. Once you empty it, Cull can’t restore those items.

[What’s new](CHANGELOG.md) · [How Cull works](docs/how-it-works.md) ·
[What we’ve tested](CHECKLIST.md) · [Report a bug](https://github.com/Melkeydev/cull/issues)

## Security demo

Who signed that app on your Mac? Open **Security** and search by app, developer or team ID.
Cull checks the signature locally. A change in the signing team stays flagged across scans.
Check with the developer before choosing **Remember new team**. A valid signature can’t prove an app is safe.

[![Cull checks 32 sample apps and compares two signing teams for Fathom Browser.](docs/security.gif)](https://raw.githubusercontent.com/Melkeydev/cull/v0.1.4/docs/Cull-Security.mp4)

[Get the video (1080p MP4)](https://github.com/Melkeydev/cull/releases/download/v0.1.4/Cull-Security.mp4)

**[Daily signing alerts](docs/how-it-works.md#daily-signing-alerts)** are off by default.
Choose **Security → Alerts off** to get a local notification if an app changes signing
teams or becomes unsigned.

## Codex and Claude Code

> Which apps over 1 GB haven’t I used in six months? Check for signing team changes.

In Cull 0.1.6 or later, choose **Cull → Install Cull Skill…** and copy a prompt into a new chat.
Your agent can open Review. Only you can confirm **Move to Trash** in Cull.
Checks run locally. Your agent may send results to its provider.

[Watch the 15-second demo](docs/Cull-Agents.mp4) · [Setup and examples](docs/agents.md)

## Install

[Download Cull.zip](https://github.com/Melkeydev/cull/releases/latest/download/Cull.zip), unzip it,
then drag `Cull.app` into Applications. Open it from there. The
[release notes](https://github.com/Melkeydev/cull/releases/latest) include verification instructions.

Already using Cull? **Cull → About Cull** shows your version. **View Latest Release on GitHub**
opens the download page. To update, quit Cull and replace it with the latest download,
rerun the installer or use `brew upgrade cull`.

<details>
<summary>Terminal installer</summary>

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

</details>

<details>
<summary>Homebrew</summary>

Cull uses its own Homebrew tap. Run all three commands the first time you install it.

```sh
brew tap melkeydev/cull https://github.com/Melkeydev/cull
brew trust melkeydev/cull
brew install cull
```

Run `cull` to open it. Homebrew keeps the app in its own folder. If Cull isn't already in
Applications, you can add a shortcut with `ln -s "$(brew --prefix)/opt/cull/Cull.app" /Applications/`.

</details>

<details>
<summary>Build from source</summary>

```sh
git clone https://github.com/Melkeydev/cull.git && cd cull
./scripts/bundle.sh && open build/Cull.app
```

Building from source requires Swift 6, included with Xcode 16 or newer.

</details>

<details>
<summary>Tested Macs and uninstalling</summary>

| | |
|---|---|
| **Checked on** | The [Install workflow](.github/workflows/install.yml) tested the beta on macOS 15 and 26 on Apple silicon and macOS 15 on Intel. It installs Cull, then removes and restores a throwaway app. macOS 14 remains untested. |
| **Uninstall** | Turn off Reminder and any daily alerts in Security. Remove any skill links under **Cull → Install Cull Skill…**. Quit Cull, then drag it to the Trash or run `brew uninstall cull`. Its local data stays in `~/Library/Application Support/Cull` and `~/Library/Logs/Cull`. |

</details>

## Privacy and optional features

- **Screen Time** adds recent usage from this Mac. It starts off and requires Full Disk Access.
- **Monthly reminders** start off. Enable them for one notification when apps have gone unused for six months.
- **Keep** skips an app in cleanup suggestions and reminders. Security still checks it.
- **Security** saves verified signing teams on your Mac. Cull never uploads your app list.
- **Log** records activity locally, including file paths. Turn it off or clear it from the top bar.

## Development

[Try a fictional app or build Cull Preview](docs/preview.md) alongside the signed release.
The preview uses separate settings, signing history and Undo records.

[Research](docs/research.md) ·
[Measuring adoption](docs/adoption.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

<details>
<summary>Read-only commands and local tests</summary>

```sh
swift test                                             # core and app tests with disposable files
./scripts/bundle.sh                                     # local source build
build/Cull.app/Contents/MacOS/Cull --selftest          # removes and restores an app it makes itself
build/Cull.app/Contents/MacOS/Cull --list              # the scan as text
build/Cull.app/Contents/MacOS/Cull --list --unused-days 180 --json --demo  # fictional apps
build/Cull.app/Contents/MacOS/Cull --plan Rectangle    # apps and included paths
build/Cull.app/Contents/MacOS/Cull --inspect /System/Applications/TextEdit.app
build/Cull.app/Contents/MacOS/Cull --security Cull     # check signatures without updating history
build/Cull.app/Contents/MacOS/Cull --snapshot shots --demo  # PNGs with fictional apps
./scripts/bench.sh                                     # Cull's own timings on this Mac
```

Scan commands leave apps and signing history unchanged. The self-test creates and removes its own fixtures.

</details>

## Benchmark

In 0.1.7 you can use the list while Cull measures missing sizes. Run `Cull --bench`
to time discovery, the first screen, complete sizes and a repeat scan separately.

<details>
<summary>Cull 0.1.0, Mole, Pearcleaner, PureMac and AppCleaner on the same Mac</summary>

Measured on GitHub’s macOS 26 runner, a virtual Apple M1 with 25 apps, on
13 December 2026. The table shows the median of three runs per command.

| | Cull | [Mole](https://github.com/tw93/mole) | [Pearcleaner](https://github.com/alienator88/Pearcleaner) | [PureMac](https://github.com/momenbasel/PureMac) | [AppCleaner](https://freemacsoft.net/appcleaner/) |
|---|---|---|---|---|---|
| **List every installed app** | **58 ms** | 6.3 s | no command | no command | no command |
| **Find the files that go with one app** | **142 ms** | 6.5 s | 687 ms | no command | no command |
| **Size on disk** | 8.6 MB | 12 MB | 14 MB | 12 MB | 7.5 MB |
| Version | 0.1.0 | 1.76.0 | 5.4.3 | 3.4.0 | 3.7.0 |
| Kind | window | terminal | window, with commands | window | window |
| Licence | MIT | GPL-3.0 | Apache 2.0 with Commons Clause | MIT | free, closed source |

- **Only commands were timed.** Cull, Mole and Pearcleaner have terminal commands. PureMac and
  AppCleaner offer these actions in their windows, so only size is compared for those apps. Paid apps were not installed.
- **The one app was Google Chrome.** On that machine Cull and Mole listed the app alone.
  Pearcleaner listed six paths, among them a second app (Google Chrome for Testing) and a Safari
  cache folder. Cull’s narrow matching misses data nested under a vendor’s folder, such as `Application Support/Google/Chrome`.
- **Size is the released build**, which runs on both Apple silicon and Intel. The single-architecture
  build of Cull 0.1.0 measured 5.1 MB.
- **A virtual machine is noisy.** A run earlier the same hour gave 50 ms and 5.2 s for the
  listing. On the author's Mac (Apple M2 Ultra, 56 apps) it was 118 ms for Cull and 11.2 s for Mole.

Run `./scripts/compare.sh` to measure the tools you have installed. The [Benchmark workflow](.github/workflows/bench.yml) installs them all on a fresh runner.
[The run behind this table](https://github.com/Melkeydev/cull/actions/runs/49059023325).

</details>

## Licence

[MIT](LICENSE)
