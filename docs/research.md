# Why start with one app?

Research snapshot, 22 December 2026 UTC. These are hypotheses for a macOS uninstaller. Public
threads describe the problems people report with cleaners. They cannot explain any individual
Cull user’s decision.

## What to test

| Observation | Product experiment | Useful check |
|---|---|---|
| [AppCleaner](https://freemacsoft.net/appcleaner/) starts with a drop. [Pearcleaner](https://github.com/alienator88/Pearcleaner) also accepts Finder and CLI input. An [HN reader](https://news.ycombinator.com/item?id=47631403) questioned switching when their only need was to uninstall one app. | Search across every listed copy or drop one trial app, even if it was opened yesterday. | People can find the right path without changing the cutoff. Dropping a file never selects it for removal. |
| A reader wanted both [an explanation of inactivity](https://news.ycombinator.com/item?id=46352959) and [an estimate before deletion](https://news.ycombinator.com/item?id=46353110). [CleanMyMac](https://macpaw.com/support/cleanmymac/knowledgebase/uninstaller) offers a six-month threshold and an ignore list. | Put the biggest candidates first, label missing use records and remember **Keep**. | Rarely used apps stay out of suggestions and reminders while every copy stays in Security. |
| [HN](https://news.ycombinator.com/item?id=49219575) discussed saving settings. [r/macapps](https://www.reddit.com/r/macapps/comments/1ppqka5/) asked whether Group Containers can be shared. [Pearcleaner issues](https://github.com/alienator88/Pearcleaner/issues/587) include reports of project files in results. | Exclude shared paths, show the included files and offer **App only** to preserve settings. | A user can predict the Trash contents, cancel, and undo an explicit move. |
| [Apple](https://support.apple.com/en-us/102445) describes signing and notarization. [The Bartender discussion](https://news.ycombinator.com/item?id=40579660) shows why a change in ownership can matter. | Show the signing team and changes for that exact copy offline. | A changed team stays visible through a rescan. Users understand that a signature cannot guarantee safety. |
| [Mac users](https://www.reddit.com/r/macapps/comments/1omuyo8/) ask which download to trust. An [HN reader](https://news.ycombinator.com/item?id=47014402) asked to see a product before installing. | Pair one official signed download with a short, reproducible example using fictional files. | Can someone tell which features ship in the beta and what the sample will do? |

## What Mole gets right

The [early CLI](https://github.com/tw93/Mole/blob/V1.2.0/README.md) led with cleanup and
uninstall. [Disk analysis and dry runs](https://github.com/tw93/Mole/blob/V1.8.3/README.md)
and [project cleanup](https://github.com/tw93/Mole/blob/V1.15.8/README.md) followed. By
[January 2026](https://github.com/tw93/Mole/blob/V1.23.2/README.md), installation was one Homebrew
command. The [current CLI](https://github.com/tw93/Mole/blob/V1.77.0/README.md) combines multiple
jobs with previews and history. The separate [Mac app](https://mole.fit/) advertises a $19
one-time price and space changes since the last scan.

Of 1,354 public GitHub issues across platforms, 292 carried the
[mac-app label](https://github.com/tw93/Mole/issues?q=is%3Aissue%20label%3Amac-app).
24 of those selected Uninstall, including 14 bugs and 10 enhancements. The collection used
GitHub’s issue connection, open and closed, excluding pull requests. Categories come from
self-selected issue forms. Historical reports can be duplicates or already fixed.

- [Finder handoff](https://github.com/tw93/Mole/issues/2501),
  [paths for identical names](https://github.com/tw93/Mole/issues/2528) and
  [persistent exclusions](https://github.com/tw93/Mole/issues/1711) informed the one-app path.
- Reports concerning [updates](https://github.com/tw93/Mole/issues/1475),
  [external copies](https://github.com/tw93/Mole/issues/1219) and
  [nested recent data](https://github.com/tw93/Mole/issues/1590) show how a plausible cleanup
  rule can catch active data. Recheck ownership before moving files.
- Mole’s [review logic](https://github.com/tw93/Mole/blob/29411fd4ff90635adc4a11ca477bd956c87e8aa7/lib/uninstall/review.sh#L3-L43)
  makes exceptions for offline music, model files and profiles. Even a cache can matter to its
  owner. The preview lets people reveal any path and uncheck files before confirming.

## What is changing

Homebrew reports ending 22 December 2026. **Share change** compares each cask’s share of all
reported cask operations in the latest 30 days with its share in the preceding 60 days.

| Cask | 30 days | 90 days | 365 days | Share change |
|---|---:|---:|---:|---:|
| [PureMac](https://github.com/momenbasel/PureMac) | 5,205 | 10,623 | 23,415 | +1% |
| AppCleaner | 3,958 | 11,749 | 50,161 | −47% |
| [GrandPerspective](https://grandperspectiv.sourceforge.net/) | 3,660 | 6,323 | 17,520 | +44% |
| [DaisyDisk](https://daisydiskapp.com/releases) | 2,053 | 3,058 | 9,698 | +114% |
| Pearcleaner | 1,910 | 8,065 | 39,922 | −67% |
| CleanMyMac | 937 | 1,656 | 4,848 | +37% |
| All casks | 5,187,899 | 10,627,216 | 30,277,076 | — |

Sources include the [30-day](https://formulae.brew.sh/api/analytics/cask-install/30d.json),
[90-day](https://formulae.brew.sh/api/analytics/cask-install/90d.json) and
[365-day](https://formulae.brew.sh/api/analytics/cask-install/365d.json) reports. Subtract
30-day counts from 90-day counts to get the previous window. Total daily operations grew
about 91%. [Install events](https://docs.brew.sh/Analytics) include upgrades and reinstalls.
Recent releases and changes in reporting can skew comparisons. These counters cannot establish
active users or sales.

The [Mole formula](https://formulae.brew.sh/api/formula/mole.json) separately recorded 53,171
stable CLI installs in 30 days, 187,512 in 90 and 451,972 in 365. Its daily rate was 1,772
versus 2,239 in the preceding 60 days, during a change in [release frequency](https://github.com/tw93/Mole/releases).
Formula and cask downloads cover different audiences.

Visual disk tools gained share in this sample. [Apple already offers an app size list](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac).
[MangoDisk users requested scan comparisons](https://github.com/harry0703/MangoDisk/issues/79).
[HN](https://news.ycombinator.com/item?id=50135631) mentions unexpected AI tool storage.
Start with an on-demand breakdown for one app. Measure interest in a read-only size comparison
before adding ongoing scans or offering to clean model files.

## How crowded is the category?

- A [GitHub repository search](https://github.com/search?q=macos+cleaner+in%3Aname%2Cdescription+stars%3A%3E%3D10&type=repositories)
  for `macos cleaner in:name,description stars:>=10` found 78 results. Filtering by creation
  dates from 1 January through 21 December returned 54 for 2026 and 13 for 2025. The star
  threshold is measured today. The search misses other names and includes adjacent tools.
- Four [HN Algolia title searches](https://hn.algolia.com/api/v1/search?query=Mac%20cleaner&tags=story&restrictSearchableAttributes=title&typoTolerance=false&hitsPerPage=100)
  for Mac cleaner, Mac cleanup, macOS cleaner and macOS cleanup yielded 32 unique story IDs
  from 1 January 2024 through 21 December 2026. Excluding four audio/dictation posts and one
  photo post left 4, 1 and 15 stories for January through November of the three years.
  Through 21 December, 9 of 14 matching Show HN posts in 2026 had zero comments. Reposts and
  maker replies count. This is evidence about posting and engagement for those titles only.
- Direct Reddit search was restricted. The r/macapps examples came from a
  [public archive query](https://api.pullpush.io/reddit/search/submission/?subreddit=macapps&title=appcleaner&size=10)
  for AppCleaner. Eight of ten returned records lacked a removal marker. Live contents could
  have changed. These examples were chosen for specificity and cannot measure sentiment.

For the next test, give a new user one recently opened sample app, two copies of another app
and one saved setting. Ask them to find the right copy, identify who signed it, keep the
setting and undo a move. Record errors and points of hesitation with consent. Keep real app
lists and signing history on the Mac.
