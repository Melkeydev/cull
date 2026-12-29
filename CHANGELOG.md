# Cull changelog

## In preview

- **Opt in to signing alerts.** Open **Security → Alerts off**. Cull can check your Applications folders daily and notify you when a verified team changes or a previously signed app becomes unsigned. Click the notification to review the results.

## 0.1.7 · Performance

- **Start using the list sooner.** Search, select and inspect apps while Cull measures missing sizes in the background.
- **Rescan faster.** Cull can reuse recent size estimates. Review remeasures cached sizes and checks file ownership again before anything moves.
- **Check signatures with less overhead.** Security skips unrelated size calculations. Each copy still gets a fresh offline signature check.
- **Ask two questions in one scan.** Agents can add `--with-security` to a JSON list query to check who signed each returned copy.

## [0.1.6](https://github.com/Melkeydev/cull/releases/tag/v0.1.6) · 29 December 2026

- **Ask Codex or Claude Code about your Mac.** Choose **Cull → Install Cull Skill…**, install it for either client and copy a starter question into a new chat.
- **Find unused apps and check who signed them.** Compare copies, spot signing team changes and estimate cleanup size. Cull checks locally. Your agent may share results with its provider.
- **Review before removing.** Ask to see one app in Cull. Review checks the copy again and includes matched caches and related files. Only you can confirm **Move to Trash**.
- **Use Cull in scripts.** Get read-only JSON with paths hidden by default. Try `--demo` with fictional apps.

[Watch the 15-second demo](docs/Cull-Agents.mp4) · [Setup and examples](docs/agents.md)

## [0.1.5](https://github.com/Melkeydev/cull/releases/tag/v0.1.5) · 26 December 2026

- **Inspect one app.** Drop an app from Finder or press ⌘O to check who signed it without opening it. For installed apps, see how much space the app, caches and other files use.
- **Find the right copy.** Search across all listed apps, even those used recently. Open a group to inspect a specific path and version. The unused list starts with the largest apps.
- **Keep an app.** Skip it in cleanup suggestions and monthly reminders. Security still checks it.
- **Review files in one step.** Selecting an app includes its matched caches and related files. Uncheck individual paths or choose **App only** to keep them all.
- **Track signer changes.** Search Security by developer or team ID. A change at the same path stays flagged across scans until you confirm it and choose **Remember new team**.
- **Safer removal and Undo.** Cull rechecks shared files before moving them and verifies each item before restoring it. Undo stays available when you switch tabs.
- **More ways to inspect and update.** Run `cull --inspect /path/to/App.app` from Terminal for a read-only check. Choose **View Latest Release on GitHub** in the app menu to check for updates.

**Upgrading from 0.1.4 or earlier?** For items removed with an older version, choose **Show in Trash**, verify the items and use **Put Back** in Finder. Older records only stored paths.

[Compare with 0.1.4](https://github.com/Melkeydev/cull/compare/v0.1.4...v0.1.5)

## Earlier releases

- [0.1.4](https://github.com/Melkeydev/cull/releases/tag/v0.1.4) added offline signature checks, grouped copies of the same app and clarified Screen Time usage.
- [0.1.3](https://github.com/Melkeydev/cull/releases/tag/v0.1.3) added **Show in Trash** when Undo can’t restore an item.
- [0.1.2](https://github.com/Melkeydev/cull/releases/tag/v0.1.2) introduced Developer ID signing and Apple notarization.
- [0.1.1](https://github.com/Melkeydev/cull/releases/tag/v0.1.1) added GitHub build attestations and stricter installer checks.
- [0.1.0](https://github.com/Melkeydev/cull/releases/tag/v0.1.0) was the first universal download for Apple silicon and Intel Macs.
