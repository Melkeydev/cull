A beta build of Cull, for Apple silicon and Intel Macs on macOS 14 or newer.

## New in 0.1.3

When Undo cannot put something back, Cull now says what happened in plain words, tells you the
item is still in the Trash, and offers **Show in Trash** so Finder's own Put Back can finish it.

One case where this happens: something removed by an unsigned build (0.1.1 or older) cannot be put
back by a signed one, because macOS only lets an app reach what it put in the Trash itself. Use
Show in Trash for those.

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
with a SHA-256 checksum and a signed build attestation. The installer checks the checksum and the
Developer ID signature always, and the attestation when the GitHub CLI is installed and signed in. To check by hand:

```sh
gh attestation verify Cull.zip --repo Melkeydev/cull
```

## Signed by Apple's rules

From 0.1.2, Cull is signed with an Apple Developer ID (Melkey, LLC, team 67H83UNKK2) and notarised
by Apple, so you can also download `Cull.zip` below, unzip it and double-click. The installer
refuses a download that is not signed by that team.

Permissions you give Cull (Full Disk Access for Screen Time history, control of Finder) now stay
across updates. Coming from 0.1.1 or older, macOS asks for them once more.

## What has and has not been checked

Removal, undo and the activity log are tested on every build against a throwaway app. What is
still unverified is listed in [CHECKLIST.md](https://github.com/Melkeydev/cull/blob/main/CHECKLIST.md).
Everything Cull removes goes to the Trash and can be put back.
