# Before Cull is open source

Updated 12 December 2026. A box is ticked when the thing has been seen to work, not when the code
for it exists.

## Before the repository is public

- [x] **Licence.** MIT, in `LICENSE`, copyright "Melkeydev". Swap the file if you want another;
      nothing else depends on it.
- [x] **Commit the work.** On the branch `timeline`. `main` still holds only the heat map commit
      until the branch is merged.
- [ ] **Put it on GitHub.** No remote yet. Public or private is your call; the two workflows in
      `.github/workflows` start working the moment it is pushed.
- [ ] **Remove an app and put it back.**
  - [x] Removal, with leftovers, on the real Trash: `Cull --selftest` makes a throwaway app with
        three Library files, removes it, and finds all four pieces in the Trash.
  - [x] Undo: the same run puts all four back and compares the files byte for byte.
  - [x] The activity log shows the removal, each piece with where it went, and the undo.
  - [ ] Undo on a real app. GarageBand was removed today and has a receipt: click Undo in the top
        bar, check it is back in Applications and opens.
  - [ ] An app that needs the administrator password (anything from the App Store), including
        cancelling the password prompt and seeing nothing half-removed. Needs you at the keyboard.
- [ ] **Screen Time, end to end.** The switch is on and waiting for Full Disk Access. Grant it,
      reopen Cull, and check the times shown against Screen Time in System Settings.
- [ ] **Reminder, end to end.** Turn it on, run the job once by hand
      (`launchctl kickstart gui/$(id -u)/dev.melkey.Cull.nudge`), see the notification, turn it
      off, and check the launchd job is gone.
- [ ] **A full security check.** Only one or two apps have been looked up so far. "Check now" in
      the Security view sends the product names of about 50 of your apps to nvd.nist.gov and takes
      a few minutes; then read the results for wrong matches.
- [ ] **The launch that sometimes does nothing.** Still unexplained. What is known: both misses
      came from `open build/Cull.app` straight after the bundle had been deleted, rebuilt and
      re-signed, no process existed six seconds later, a second `open` worked, and macOS wrote no
      crash report. That points at macOS registering the fresh copy rather than at Cull, but it has
      not been reproduced on purpose.
- [ ] **A second Mac.** Everything so far is one Apple silicon Mac on macOS 27. The package says
      macOS 14; nobody has run it there, or on an Intel Mac. The Tests workflow will be the first
      run anywhere else.
- [x] **A bundle identifier you own.** Now `dev.melkey.Cull`. Your settings were copied across.
- [x] **Check the name.** Homebrew has no formula or cask called `cull`. GitHub has no Mac app
      remover by that name; the best-known use is `cull-os`, an unrelated operating system project.
      The Mac App Store has "Cull: Photo Picker" and a dozen other photo-culling apps, so a search
      for "Cull" there is about photographs. Not a clash for an app shipped outside the store, but
      people searching the web for "cull mac" will meet photo apps first.

## Before anyone downloads a build

- [ ] **Sign with a Developer ID and notarise.** This Mac has an Apple Development certificate
      only, which other Macs do not trust. A Developer ID needs the paid Apple Developer
      Program. `scripts/release.sh` takes `CULL_SIGN_IDENTITY` and `CULL_NOTARY_PROFILE`; that
      path has never been run, and the signed build needs one removal through Finder to check the
      password prompt still appears.
- [ ] **A release.** `./scripts/release.sh` builds `build/Cull-0.1.0.zip` (2.2 MB, ad-hoc signed
      today). Still to do: a version tag and the upload.
- [ ] **A Homebrew cask**, once a release has a download address.

## Worth having on day one

- [ ] **Tests on every push.** `.github/workflows/test.yml` runs the tests, builds the app and runs
      the self-test on a macOS runner. Written, never run.
- [ ] **A benchmark on a Mac that is nobody's.** `.github/workflows/bench.yml`, started by hand
      from the Actions tab, installs Mole and runs `scripts/bench.sh`. Written, never run.
- [ ] **A cold-start figure.** Run `sudo purge && ./scripts/bench.sh` in Terminal and put the
      "First scan" line in the README beside the warm one.
- [x] **Screenshots in the README**, in `docs/`. They are drawn from this Mac, so they show the
      apps installed on it. Look at them before the repository goes public.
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
