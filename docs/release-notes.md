**[Download Cull for Mac](https://github.com/Melkeydev/cull/releases/download/v0.1.6/Cull.zip)** · Beta for macOS 14 or newer on Apple silicon and Intel

## New in 0.1.6

Ask **Codex or Claude Code** about your Mac. In the menu bar, choose **Cull → Install Cull Skill…**.
Click **Install** beside your agent, then **Copy prompt** and paste it into a new chat.

> Which apps over 1 GB haven’t I used in six months? Check for signing team changes.

- **Find unused apps**, compare installed copies and check who signed them.
- **Preview cleanup size** including matched caches and related files. Ask to open Review for one copy. Only you can confirm **Move to Trash** in Cull.
- **Use read-only JSON** in scripts. Paths are hidden by default. Try `--demo` to work with fictional apps.

The skill is optional. Cull checks locally. Your agent may send results to its provider.
Use **Remove link** in the same menu to disconnect either client.

[Watch the 15-second demo](https://github.com/Melkeydev/cull/releases/download/v0.1.6/Cull-Agents.mp4) ·
[Setup and examples](https://github.com/Melkeydev/cull/blob/v0.1.6/docs/agents.md)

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

[Changelog](https://github.com/Melkeydev/cull/blob/v0.1.6/CHANGELOG.md) ·
[How Cull works](https://github.com/Melkeydev/cull/blob/v0.1.6/docs/how-it-works.md) ·
[What we’ve tested](https://github.com/Melkeydev/cull/blob/v0.1.6/CHECKLIST.md)
