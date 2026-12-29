# Before Cull is open source

Updated 29 December 2026. A checked box records a completed test.

## Cull 0.1.7

- [x] **Background sizing.** Search and Review work while sizes are pending. Tests cover
      cache expiration, changed bundles, cancellation and pausing during Security.
- [x] **Two removal choices.** The preview removed and restored a disposable app on macOS
      27.2.1, both by itself and with its preferences, cache and app data.
- [x] **Agent queries.** Codex and Claude Code discovered the skill in temporary profiles.
      The bundled helper checked unused apps and their signing teams together on fictional data.
- [x] **Signing alert logic.** Automated tests simulated scheduling, delivery, retries,
      duplicate suppression and opening Security after a removal review.
- [ ] **Live alert delivery.** Check the notification and its click action with a signed
      install and notifications enabled on a test Mac.

## Before the repository is public

- [x] **Licence.** MIT, in `LICENSE`, copyright "Melkeydev". Swap the file if you want another;
      nothing else depends on it.
- [x] **Commit the work.** On `main`.
- [x] **Put it on GitHub.** Public at github.com/Melkeydev/cull since 12 December 2026.
- [x] **Remove an app and put it back.** Two edge cases below are still open.
  - [x] Removal, with leftovers, on the real Trash: `Cull --selftest` makes a throwaway app with
        three Library files, removes it, and finds all four pieces in the Trash.
  - [x] Undo: the same run puts all four back and compares the files byte for byte.
  - [x] The activity log shows the removal, each piece with where it went, and the undo.
  - [x] Undo on a real app, and an app that needs the administrator password. On 13 December
        2026 the owner removed GarageBand (owned by the system) with the signed 0.1.2 three times
        and undid it each time; Finder asked for the password both ways. The third time Cull was
        quit and reopened between the removal and the undo.
  - [ ] Cancelling the password prompt and seeing nothing half-removed.
  - [ ] Undo after a restart of the Mac, and after an update to a newer Cull.
  - [x] Known and handled: Cull cannot undo what a differently signed copy removed. The same day,
        0.1.2 could not put back a GarageBand that the unsigned build had removed two days
        before: Finder took the password, then macOS refused the read inside the Trash because
        Cull has no Full Disk Access and had not put the item there itself. Finder's own Put Back
        restored it. From 0.1.3 a failed undo says so and offers Show in Trash.
- [ ] **Screen Time, end to end.** The switch is on and waiting for Full Disk Access. Grant it,
      reopen Cull, and check the times shown against Screen Time in System Settings.
- [ ] **Reminder, end to end.** Turn it on, run the job once by hand
      (`launchctl kickstart gui/$(id -u)/dev.melkey.Cull.nudge`), see the notification, turn it
      off, and check the launchd job is gone.
- [ ] **A full security check.** Open Security offline and check the results for an App Store app,
      a downloaded app and a local build. Run it again and confirm each copy keeps its own
      signing history.
- [ ] **The launch that sometimes does nothing.** Still unexplained. What is known: both misses
      came from `open build/Cull.app` straight after the bundle had been deleted, rebuilt and
      re-signed, no process existed six seconds later, a second `open` worked, and macOS wrote no
      crash report. That points at macOS registering the fresh copy rather than at Cull, but it has
      not been reproduced on purpose.
- [ ] **Other Macs.** Mostly done. The released build installs and passes the self-test on fresh
      GitHub runners: macOS 15 and 26 on Apple silicon, and macOS 15 on a real Intel machine.
      Still open: macOS 14, which the package claims but GitHub no longer offers a machine for,
      and nobody has looked at the window anywhere but the author's Mac.
- [x] **A bundle identifier you own.** Now `dev.melkey.Cull`. Your settings were copied across.
- [x] **Check the name.** Nothing established uses it for this, but it is not untouched.
      Homebrew has no formula or cask called `cull`. GitHub has two small projects: `polidisio/CullApp`,
      a drag-and-drop Mac uninstaller (no releases, no stars, last pushed October 2026), and
      `LXK2138607721/Cull`, a Windows uninstaller (no releases, no stars). Neither finds unused
      apps. The Mac App Store has "Cull: Photo Picker" and a dozen other photo-culling apps, so
      people searching for "cull mac" meet photo software first. Trademarks were not checked.

## Installing it

- [x] **A release.** v0.1.0, built for Apple silicon and Intel by `.github/workflows/release.yml`
      when a tag is pushed, with a checksum. To ship the next one: change the version in
      `Support/Info.plist`, push a tag `vX.Y.Z`, then put the new checksum in `Formula/cull.rb`.
- [x] **A one-line installer**, `install.sh`: downloads the release, checks the checksum, installs
      without sudo. Checked on three kinds of fresh Mac.
- [x] **Homebrew**, from this repository as a tap (`Formula/cull.rb`). Checked on two fresh Macs.
- [x] **Signed with a Developer ID and notarised**, from 0.1.2 (13 December 2026). The release
      workflow signs as Melkey, LLC (team 67H83UNKK2) with the certificate held in repository
      secrets, has Apple notarise the zip and will not publish a tag unsigned. The published zip
      was downloaded, marked as a browser download and accepted by macOS as "Notarized Developer
      ID". The installer refuses a download not signed by that team. The certificate expires on
      12 January 2028.
  - [x] The signed app may still ask Finder to move things: `Cull --selftest-finder`, run from a
        signed copy opened the way Finder opens it. It failed once on its first run, with an
        error that was not captured, and passed three times after.
  - [x] One removal of an app that makes Finder ask for a password, with the signed build
        (GarageBand, above).
- [ ] **Homebrew's own list** (`brew install --cask cull`, no tap). Not possible yet. Homebrew's
      rules, read on 12 December 2026 (docs.brew.sh, "Package Acceptance Policy" and "Acceptable
      Casks"), ask for three things Cull does not have:
  - [ ] The repository is at least 30 days old. It was created on 12 December 2026.
  - [ ] Notability: 75 stars, 30 forks or 30 watchers when someone else submits it; 225 stars,
        90 forks or 90 watchers when the author does.
  - [x] The app passes Gatekeeper, since 0.1.2.
- [x] **The install path is as careful as Mole's.** Compared with Mole's `install.sh` and release
      workflow on 12 December 2026, and matched: refuses root, runs nothing from a download cut
      short, checksum on every download, a signed build attestation checked when the GitHub CLI is
      signed in, workflows with read-only permissions except the publish job, actions pinned to
      commits. Cull's installer also never uses `sudo`, which Mole's may.
- [ ] **Repository settings only the owner can change**, each of which protects what the
      installer serves:
  - [ ] Protect `main` (Settings › Rules): `install.sh` is served from it, so a push to `main`
        changes what everyone runs.
  - [ ] Protect tags matching `v*`, so only you can trigger a release.
  - [ ] Turn on immutable releases, so a published zip cannot be swapped afterwards.
  - [ ] Turn on private vulnerability reporting, which `SECURITY.md` points people to.
  - [ ] Two-factor authentication on the GitHub account, if it is not already on.
- [ ] **Updates.** Cull does not tell you when a new version exists. Rerunning the installer or
      `brew upgrade cull` updates it.

## Worth having on day one

- [x] **Tests on every push.** `.github/workflows/test.yml` runs the tests, builds the app and runs
      the self-test on a macOS runner. The first run passed.
- [x] **A benchmark on a Mac that is nobody's.** `.github/workflows/bench.yml`, started by hand
      from the Actions tab, installs Mole and runs `scripts/bench.sh`. First run: Cull's first scan
      141 ms, repeated 15 ms; Mole 12.0 s, 5.4 s, 4.5 s. The figures are in the README.
- [ ] **A cold-start figure on a real Mac.** Run `sudo purge && ./scripts/bench.sh` in Terminal and
      put the "First scan" line in the README. The runner's 141 ms is a first scan on a fresh
      machine, but a virtual one with 22 apps.
- [x] **Screenshots in the README**, in `docs/`, drawn by `Cull --snapshot <folder> --demo` from
      invented apps, so they show nobody's Mac.
- [x] **A README people can read**: what it is, how to install it, how it works in four steps,
      and a benchmark beside Mole, Pearcleaner, PureMac and AppCleaner. The reference text moved
      to `docs/how-it-works.md`.
- [x] **A contributing note**, `CONTRIBUTING.md`.
- [x] **A way to report a security problem**, `SECURITY.md`. It points at GitHub's private
      "Report a vulnerability", which has to be switched on in the repository's settings.
- [ ] **The Known limits in the README, decided.** Left as they are for now. Both likely reports
      (data nested under a vendor folder such as `Application Support/Google/Chrome`, and
      background daemons that run until a restart) mean widening what Cull removes, which should
      not happen without you reading the rule.

## Done earlier

- [x] Activity log: on this Mac only, with a switch to turn it off.
- [x] Dynamic app discovery, with no folder list or depth limit.
- [x] Speed measured against Mole, with a script anyone can rerun.
- [x] App icon and logo.
