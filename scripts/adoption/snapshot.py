#!/usr/bin/python3
"""Take a private snapshot of Cull's GitHub counters. See docs/adoption.md."""

import argparse
import json
import os
import subprocess
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from tempfile import NamedTemporaryFile

REPO = "Melkeydev/cull"
OUTPUT = Path(__file__).resolve().parents[2] / "build" / "adoption"


def api(path="", pages=False):
    command = ["gh", "api", "--hostname", "github.com", "--method", "GET"]
    if pages:
        command += ["--paginate", "--slurp"]
    command.append(f"repos/{REPO}{path}")
    try:
        response = subprocess.run(
            command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=True, timeout=60,
            env=dict(os.environ, GH_PROMPT_DISABLED="1", GH_NO_UPDATE_NOTIFIER="1"))
    except FileNotFoundError:
        raise SystemExit("Install the GitHub CLI (gh) first.")
    except subprocess.SubprocessError:
        raise SystemExit(f"GitHub request failed for {path or REPO}. Check gh auth status, "
                         "network access and repository permissions. Traffic needs push access.")
    return json.loads(response.stdout)


def snapshot(now):
    repo = api()
    launch = repo["created_at"][:10]
    cutoff = (now.date() - timedelta(days=2)).isoformat()

    def daily(kind):
        return {row["timestamp"][:10]: [row["count"], row["uniques"]]
                for row in api("/traffic/" + kind)[kind]}

    views, clones = daily("views"), daily("clones")
    traffic = {day: views[day] + clones[day] for day in sorted(views.keys() & clones.keys())
               if launch <= day <= cutoff}
    zips = {str(asset["id"]): [release["tag_name"], asset["download_count"]]
            for page in api("/releases?per_page=100", pages=True)
            for release in page if release["published_at"] and not release["draft"]
            for asset in release["assets"] if asset["name"] == "Cull.zip" and asset["state"] == "uploaded"}
    runs = [run for page in api("/actions/workflows/install.yml/runs?per_page=100", pages=True)
            for run in page["workflow_runs"]]
    return {
        "repo": REPO, "utc": now.strftime("%Y-%m-%dT%H:%M:%S.%fZ"), "launch": launch,
        "stars": repo["stargazers_count"], "zips": zips, "traffic": traffic,
        "ci": {"runs": len(runs), "passed": sum(r["conclusion"] == "success" for r in runs),
               "reruns": sum(r["run_attempt"] - 1 for r in runs),
               "latest_update": max((r["updated_at"] for r in runs), default="none")},
    }


def report(current, prior=None):
    lines = [f"{REPO} on {current['utc']}"]
    stars = current["stars"]
    zips = current["zips"]
    if prior is not None:
        datetime.strptime(prior["utc"], "%Y-%m-%dT%H:%M:%S.%fZ")
        if prior["repo"] != REPO or prior["utc"] >= current["utc"]:
            raise SystemExit("Choose an earlier Cull snapshot.")
        lines.append(f"Compared with {prior['utc']}")
        stars = f"{stars} ({stars - prior['stars']:+d})"
    lines.append(f"Stars {stars}   Listed Cull.zip downloads {sum(n for _, n in zips.values())}")
    for key, (tag, count) in zips.items():
        change = ""
        if prior is not None:
            if key not in prior["zips"]:
                change = " (first reading)"
            else:
                delta = count - prior["zips"][key][1]
                change = f" ({delta:+d})" if delta >= 0 else " (counter decreased)"
        lines.append(f"  {ascii(tag)}   {count}{change}")
    if prior is not None:
        missing = prior["zips"].keys() - zips.keys()
        if missing:
            lines.append(f"Missing previously listed ZIPs ({len(missing)}).")
    ci = current["ci"]
    lines += [
        f"Install CI has {ci['runs']} visible runs, {ci['passed']} successful, {ci['reruns']} reruns. "
        f"Latest update {ci['latest_update']}.",
        "The current CI matrix attempts 6 direct installs and 2 Homebrew installs. ZIPs can include CI.",
        "Downloads, clones and stars cannot measure active use.",
        "",
        "GitHub retains 14 days. Shared dates since launch, excluding today and yesterday UTC.",
        "UTC date      views   visitors   clones   cloners",
    ]
    traffic = current["traffic"]
    days = sorted(traffic)
    for day in days:
        views, visitors, clones, cloners = traffic[day]
        lines.append(f"{day} {views:8d} {visitors:10d} {clones:8d} {cloners:9d}")
    if not days:
        lines.append("No shared dates available.")
        return "\n".join(lines)
    elapsed = (date.fromisoformat(days[-1]) - date.fromisoformat(days[0])).days + 1
    total = sum(traffic[d][0] for d in days)
    if len(days) != elapsed:
        lines.append("Some dates are missing. No traffic comparison.")
    elif total and len(days) > 3 and days[0] == current["launch"]:
        early = sum(traffic[d][0] for d in days[:3])
        lines.append(f"The first three UTC dates including launch had {early}/{total} views ({early / total:.0%}).")
    if prior and prior["traffic"] and len(days) == elapsed:
        last = max(prior["traffic"])
        new = [d for d in days if d > last]
        if len(new) != (date.fromisoformat(days[-1]) - date.fromisoformat(last)).days:
            lines.append("Traffic windows have a gap or moved backwards. No traffic comparison.")
        elif new:
            lines.append(f"New dates {new[0]} to {new[-1]}   Views {sum(traffic[d][0] for d in new)}"
                         f"   Clones {sum(traffic[d][2] for d in new)}")
        else:
            lines.append("No new traffic dates.")
    return "\n".join(lines)


def run(previous=None):
    if OUTPUT.parent.is_symlink() or OUTPUT.is_symlink():
        raise SystemExit("Use a local build/adoption directory without symlinks.")
    OUTPUT.mkdir(mode=0o700, parents=True, exist_ok=True)
    path = previous or max(OUTPUT.glob("cull-*.json"), default=None)
    prior = json.loads(path.read_bytes()) if path is not None else None
    if path is not None and not isinstance(prior, dict):
        raise SystemExit("Choose a valid Cull snapshot.")
    now = datetime.now(timezone.utc)
    current = snapshot(now)
    summary = report(current, prior)
    prefix = now.strftime("cull-%Y%m%dT%H%M%S.%fZ-")
    with NamedTemporaryFile("w", dir=OUTPUT, prefix=prefix, suffix=".json", delete=False) as out:
        json.dump(current, out, indent=2)
    return f"{summary}\nSaved locally in build/adoption/{Path(out.name).name}"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path, nargs="?", help="prior JSON file (default is latest)")
    try:
        print(run(parser.parse_args().previous))
    except OSError:
        raise SystemExit("Cannot read the prior snapshot or save under build/adoption.")
    except (KeyError, ValueError, TypeError, IndexError, AttributeError):
        raise SystemExit("Unexpected GitHub data or invalid prior snapshot.")
