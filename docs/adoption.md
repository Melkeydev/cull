# Measuring adoption

Run `./scripts/adoption/snapshot.py` before a change and again about a week later in the same
checkout. It uses Python 3 from the Mac developer tools and a signed-in GitHub CLI with
`gh api --slurp`. GitHub [requires push access](https://docs.github.com/en/repositories/viewing-activity-and-data-for-your-repository/viewing-traffic-to-a-repository)
for traffic. Fine-grained tokens need [read access to Administration](https://docs.github.com/en/rest/metrics/traffic).

This manual script only reads from GitHub. It saves counters and public release identifiers in
private JSON files in the ignored `build/adoption/` folder. Keep these files and the terminal
output private. The default comparison uses the latest snapshot. Pass the path to an earlier
JSON file to choose a different baseline. Nothing runs inside Cull or on a schedule.

- GitHub reports 14 days of traffic and can revise counts. The table shows shared dates in
  UTC and skips today and yesterday to allow for delays. Visitors and cloners are distinct
  within each day and can overlap across days. The comparison adds only newly available dates.
  Launch share covers the first three dates from repository creation while all are visible.
- Stars and published `Cull.zip` downloads are readings at the time of the snapshot.
  Changes use the same asset ID. New, missing and decreasing counters are flagged separately.
- A full [Install workflow](../.github/workflows/install.yml) runs the installer twice on each of
  three Macs and Homebrew on two more. Visible runs include failures and cancellations.
  Caches, reruns and partial jobs make exact subtraction unreliable.

Use these numbers to check whether attention continued after launch. They cannot tell you how
many people installed, opened or kept using Cull.

Run the offline checks with `/usr/bin/python3 -B scripts/adoption/test_snapshot.py`.
