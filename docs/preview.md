# Try Cull with a sample app

Try Finder drops, Keep, per-file review and persistent signer warnings in the
[latest signed beta](https://github.com/Melkeydev/cull/releases/latest).
For Codex and Claude Code, [try the skill with fictional apps](agents.md).

**Try it without touching any apps.** Open [try.html](try.html) from a local checkout or
run `open docs/try.html`. Everything in the interactive example is fictional. The sample
works offline. Its download button links to the signed beta.

## Inspect a single app

Drop an app on the Cull window or press ⌘O. Check the path, size and signer without
launching it. Choose **Keep** to skip cleanup and reminders. Security still checks it.
Search with ⌘F to find a recent app or another copy beyond the current cutoff.

![An inspection of Studio Reel shows 8.09 GB across the app, caches and other files. The signing team changed.](preview/inspect.png)

## Decide what stays

Select Studio Reel once. **Review removal** includes the 5.45 GB app, 724 MB of caches
and 1.92 GB of app data, for 8.09 GB in total. Uncheck a path to keep it, or choose
**App only** to keep all the related files. The magnifying glass reveals each path in Finder.

![Studio Reel and both related paths are included in the 8.09 GB total.](preview/review-app.png)

Undo needs the original items in the Trash and space at their former paths. Moving files
to the Trash doesn’t immediately free disk space.

## Check a change in signer

**Security** looks for a different verified team at the same path. A warning survives
rescans until you choose **Remember new team**. Check with the developer first. A valid
signature can’t guarantee safety.

![A fictional browser has a new team ID. Remember new team sets the baseline for this path.](preview/signer.png)

## Try signing alerts

In Cull 0.1.7 or later, choose **Security → Alerts off**. Enable **Daily signing alerts**
to get a local notification if a verified signing team changes or a signed app becomes
unsigned. Check the current results by clicking the notification. Turn the option off
again under **Security → Daily alerts** before uninstalling Cull.

<img src="preview/signing-alerts.png" width="330" alt="The Daily signing alerts switch starts off. Checks run at 11 a.m.">

[Schedule, privacy and limits](how-it-works.md#daily-signing-alerts)

## Build a separate copy for testing

On macOS 14 or later with Swift 6, run these commands from this checkout.

```sh
./scripts/bundle.sh --preview
open "build/Cull Preview.app"
```

Look for **Cull Preview** in the top left. This build is ad hoc signed and uses separate
settings, activity logs, reminders, signing history and Undo records.
**Move to Trash acts on real files.** For a disposable test, run
`"build/Cull Preview.app/Contents/MacOS/Cull Preview" --selftest`. It creates its own sample
app and checks both removal choices through the real Trash and Undo.

Choose **About Cull Preview** in the app menu to identify this build. **View Latest
Release on GitHub** opens the official release page in your browser only when clicked.
There’s no automatic update check.

[How it works](how-it-works.md) · [Why these changes](research.md) · [Test instructions](../CONTRIBUTING.md)
