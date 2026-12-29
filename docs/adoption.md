# Measuring adoption

Run `./scripts/adoption/snapshot.py --discovery` before a change and about a week later in the same
checkout. It uses Python 3 from the Mac developer tools and a signed-in GitHub CLI with
`gh api --slurp`. GitHub [requires push access](https://docs.github.com/en/repositories/viewing-activity-and-data-for-your-repository/viewing-traffic-to-a-repository)
for traffic. Fine-grained tokens need [read access to Administration](https://docs.github.com/en/rest/metrics/traffic).

This manual script only reads from GitHub. It saves counters and public release identifiers in
private JSON files in the ignored `build/adoption/` folder. Keep these files and the terminal
output private. The default comparison uses the latest snapshot. Pass the path to an earlier
JSON file to choose a different baseline. Nothing runs inside Cull or on a schedule.

- `--discovery` checks whether the repository description and homepage are set, counts
  topics and looks for Cull in the first 100 results of three printed GitHub searches.
  Positions are snapshots. Indexing delay, query wording and ordering can all affect them.
  Incomplete responses are flagged. Leave out the flag to skip the extra requests.
- This option also reports views and visitors for `t.co` and `github.com` if present in
  GitHub’s top referrers. Other referrer names are discarded. Compare these rolling
  14-day windows at least two weeks apart to avoid overlap. An absent source could have
  fallen below the reporting threshold.
- For the 0.1.6 beta, `--discovery` also checks the public [agent setup guide](agents.md) on
  `main` in GitHub’s most visited pages. Only its aggregate views and visitors are saved.
  If the guide falls outside that list, the count is unknown. Compare two full 14-day windows
  after release alongside changes in `Cull.zip` downloads. These figures show interest in
  the guide. Cull collects no skill installation or usage events.
- GitHub reports 14 days of traffic and can revise counts. The table shows shared dates in
  UTC and skips today and yesterday to allow for delays. Visitors and cloners are distinct
  within each day and can overlap across days. The comparison adds only newly available dates.
  Launch share covers the first three dates from repository creation while all are visible.
- Stars and published `Cull.zip` downloads are readings at the time of the snapshot.
  Changes use the same asset ID. New, missing and decreasing counters are flagged separately.
- A full [Install workflow](../.github/workflows/install.yml) runs the installer twice on each of
  three Macs and Homebrew on two more. Visible runs include failures and cancellations.
  Caches, reruns and partial jobs make exact subtraction unreliable.

To try a discoverability change, record the date, one change to the public listing and
any release or launch posts that week. Compare seven complete days on either side.
Look first for Cull appearing in the same searches, then for sustained daily traffic.
Stars, download counts and visits cannot tell you how many people installed, opened
or kept using Cull. The script never edits the listing.

Run the offline checks with `/usr/bin/python3 -B scripts/adoption/test_snapshot.py`.
