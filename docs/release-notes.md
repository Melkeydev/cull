**[Download Cull for Mac](https://github.com/Melkeydev/cull/releases/download/v0.1.5/Cull.zip)** · Beta for macOS 14 or newer on Apple silicon and Intel

## New in 0.1.5

Drop an app from Finder onto Cull or press **⌘O**. Check who signed it without opening it.
For installed apps, see how much space the app, caches and other files take up.

![Cull shows the size and signing team of Studio Reel, a fictional app.](https://raw.githubusercontent.com/Melkeydev/cull/v0.1.5/docs/preview/inspect.png)

- **Search every listed app**, even if you used it yesterday. Inspect a specific copy by path and version.
- **Keep** an app out of cleanup suggestions and reminders. Security still checks it.
- **Select an app once.** Review includes its matched caches and related files. Uncheck anything you want to keep, or choose **App only** to keep all related files.
- **Search Security by developer or team ID.** Signer changes stay flagged across scans. Verify a change with the developer before choosing **Remember new team**.
- **Undo from either tab.** Cull checks for shared files before removal and verifies each item before restoring it.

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

[Changelog](https://github.com/Melkeydev/cull/blob/v0.1.5/CHANGELOG.md) ·
[How Cull works](https://github.com/Melkeydev/cull/blob/v0.1.5/docs/how-it-works.md) ·
[What we’ve tested](https://github.com/Melkeydev/cull/blob/v0.1.5/CHECKLIST.md)
