**[Download Cull for Mac](https://github.com/Melkeydev/cull/releases/download/v0.1.4/Cull.zip)** · Beta for macOS 14 or newer on Apple silicon and Intel

## New in 0.1.4

Open **Security** to see who signed each app, whether its signature is valid and whether macOS
can confirm notarization offline. Cull flags a change in the signing team at the same location
since your last verified check.

[![Cull flags a signer change and shows both signing teams in a 12-second demo with sample apps](https://raw.githubusercontent.com/Melkeydev/cull/v0.1.4/docs/security.gif)](https://raw.githubusercontent.com/Melkeydev/cull/v0.1.4/docs/Cull-Security.mp4)

These local checks replace the online vulnerability lookup. Your app list stays on your Mac.
A valid signature can’t guarantee an app is safe.

- Multiple copies now share one row. You can still inspect or remove each copy separately.
- Screen Time shows recent usage for matched apps.
- The review screen makes the total going to the Trash clearer.

## Install

Unzip the download and drag `Cull.app` into Applications. Quit an older copy before replacing it.
See the [installation options](https://github.com/Melkeydev/cull#install) for Terminal and Homebrew.

## Verify the download

Cull is signed by Melkey, LLC (team `67H83UNKK2`) and notarized by Apple. GitHub publishes a
SHA-256 checksum and a build attestation for the zip. To verify it with the GitHub CLI, run

```sh
gh attestation verify Cull.zip --repo Melkeydev/cull
```

Review your selections before removing anything. Keep items in the Trash until you’re sure you
won’t need them. [See what we’ve tested](https://github.com/Melkeydev/cull/blob/v0.1.4/CHECKLIST.md).
