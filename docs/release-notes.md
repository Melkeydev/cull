An early build of Cull, for Apple silicon and Intel Macs on macOS 14 or newer.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/Melkeydev/cull/main/install.sh | bash
```

or with Homebrew:

```sh
brew tap melkeydev/cull https://github.com/Melkeydev/cull
brew trust melkeydev/cull
brew install cull
```

## How to check what you downloaded

Each release is built by this repository's release workflow on GitHub's machines and published
with a SHA-256 checksum and a signed build attestation. The installer checks the checksum always,
and the attestation when the GitHub CLI is installed and signed in. To check by hand:

```sh
gh attestation verify Cull.zip --repo Melkeydev/cull
```

## Before you download the zip by hand

This build is not yet signed with an Apple Developer ID or notarised. Installed by either command
above it opens normally. Downloaded in a browser, macOS will refuse to open it until you allow it
under System Settings › Privacy & Security, so prefer the commands.

Because of the same missing signature, macOS forgets permissions you gave Cull (Full Disk Access
for Screen Time history, control of Finder) each time Cull is updated.

## What has and has not been checked

Removal, undo and the activity log are tested on every build against a throwaway app. What is
still unverified is listed in [CHECKLIST.md](https://github.com/Melkeydev/cull/blob/main/CHECKLIST.md).
Everything Cull removes goes to the Trash and can be put back.
