**[Download Cull for Mac](https://github.com/Melkeydev/cull/releases/download/v0.1.7/Cull.zip)** · Beta for macOS 14 or newer on Apple silicon and Intel

## New in 0.1.7

- **Start using the list sooner.** Search your apps, inspect a copy or start Review while Cull measures missing sizes in the background.
- **Faster rescans.** Cull reuses recent size estimates in memory for up to two minutes. Review checks cached sizes and related files again.
- **Optional signing alerts.** Choose **Security → Alerts off** to turn on [daily checks](https://github.com/Melkeydev/cull/blob/v0.1.7/docs/how-it-works.md#daily-signing-alerts). Get a local notification if a verified signing team changes or a previously signed app becomes unsigned. Click it to review the changes.
- **Less disk activity in Security.** Cull pauses background sizing and verifies each copy offline.
- **One query for unused apps and their signatures.** Add `--with-security` to `--list --json` or ask Codex or Claude Code which large unused apps changed signing teams.

[Watch the 15-second agent demo](https://github.com/Melkeydev/cull/releases/download/v0.1.6/Cull-Agents.mp4) ·
[Setup and examples](https://github.com/Melkeydev/cull/blob/v0.1.7/docs/agents.md)

**Upgrading?** For removals made before 0.1.5, use **Show in Trash** to check the items,
then choose **Put Back** in Finder. Older versions recorded paths alone.

## Install

Unzip the download and drag `Cull.app` into Applications. Quit an older copy before replacing it.
See the [installation options](https://github.com/Melkeydev/cull#install) for Terminal and Homebrew.

## Verify the download

Cull is signed by Melkey, LLC (team `67H83UNKK2`) and notarized by Apple. GitHub publishes a
SHA-256 checksum and a build attestation for the zip. To verify it with the GitHub CLI, run

```sh
gh attestation verify Cull.zip --repo Melkeydev/cull
```

Signature checks run on your Mac. A valid signature can’t guarantee an app is safe.

[Changelog](https://github.com/Melkeydev/cull/blob/v0.1.7/CHANGELOG.md) ·
[How Cull works](https://github.com/Melkeydev/cull/blob/v0.1.7/docs/how-it-works.md) ·
[What we’ve tested](https://github.com/Melkeydev/cull/blob/v0.1.7/CHECKLIST.md)
