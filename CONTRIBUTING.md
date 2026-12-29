# Contributing to Cull

## Build and check

```sh
./scripts/bundle.sh                                # builds build/Cull.app
./scripts/bundle.sh --preview                      # builds build/Cull Preview.app
python3 scripts/test-agents.py "build/Cull Preview.app"  # bundled CLI and skill, using fictional apps
python3 scripts/test-agent-discovery.py "build/Cull Preview.app"  # optional local client checks
swift test                                         # the core and app workflows
CULL_UI_TESTS=1 swift test                         # also simulate an AppKit file drop
build/Cull.app/Contents/MacOS/Cull --selftest      # removal and undo, against a throwaway app
build/Cull.app/Contents/MacOS/Cull --snapshot out  # draws every screen to PNG files
```

Run the ad hoc signed preview with `open "build/Cull Preview.app"`. It has separate preferences,
logs, undo receipts, signing history and reminders. Cleanup still moves real apps to the Trash.
The optional UI test needs a Mac with a window server. It uses an offscreen window, a private
pasteboard and a throwaway app. No mouse control or Accessibility permission is needed.

The optional discovery check asks installed Codex and Claude Code clients for their local
skill lists before, during and after linking Cull in temporary home folders. It sends no chat
prompt. To test selection separately, start a new chat with the skill installed and ask
“Using only fictional demo data, which Mac apps over 1 GB went unused for six months?
Did their signing teams change?” Check that the agent uses the demo for every query,
finds Studio Reel and flags its new team. Leave existing user settings alone during tests.

macOS 14 or newer and the Swift 6 toolchain. There are no dependencies and a change that adds one
needs a strong reason.

## The one rule

Cull moves other people's files. Nothing in the tests, the self-test or a script may ever remove,
move or rewrite something it did not create itself. Tests work in a temporary folder
(`Tests/CullCoreTests/Sandbox.swift`). The self-test makes its own app, checks that the removal
plan holds only what it made, and stops if it holds anything else. Commands that look at a real
Mac (`--list`, `--plan`, `--security`, `--inspect`, `--bench`, `--snapshot`) only read.

## What a change to removal needs

Anything that widens what Cull finds or removes (a new Library folder, a looser name match, a new
place to look for apps) needs a test for what it must not touch as well as for what it should.
Matching is exact on purpose: a file is an app's leftover when its name is the app's identifier or
name, never when it merely contains it. `RemovalPolicy` is checked again at the moment of removal
and should stay narrower than the finder, not equal to it.

## Style

- Read the file you are changing and write like it: small types, comments that say why.
- Text in the interface says plainly what a control does. No jargon the code uses internally.
- The app stays small and quick. `./scripts/bench.sh` prints the figures; a change that slows the
  scan or grows the app should say so and why it is worth it.
- Keep scans and signature checks offline. App names, paths and signing history stay on the Mac.

## Reporting a bug

Say which macOS version and which kind of Mac, and paste the relevant lines of
`~/Library/Logs/Cull/activity.log` if the log is on. Read them first: they hold app names and
paths from your Mac.
