#!/usr/bin/python3
"""Take a private snapshot of Cull's GitHub counters. See docs/adoption.md."""

import argparse
import json
import os
import subprocess
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from tempfile import NamedTemporaryFile
from urllib.parse import urlencode

REPO = "Melkeydev/cull"
OUTPUT = Path(__file__).resolve().parents[2] / "build" / "adoption"
SEARCHES = (
    "cull macos in:name,description",
    "macos app uninstaller in:name,description stars:>=10",
    "macos cleaner in:name,description stars:>=10",
)


def api(path="", pages=False):
    return github_get(f"repos/{REPO}{path}", pages)


def github_get(endpoint, pages=False):
    command = ["gh", "api", "--hostname", "github.com", "--method", "GET"]
    if pages:
        command += ["--paginate", "--slurp"]
    command.append(endpoint)
    try:
        response = subprocess.run(
            command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=True, timeout=60,
            env=dict(os.environ, GH_PROMPT_DISABLED="1", GH_NO_UPDATE_NOTIFIER="1"))
    except FileNotFoundError:
        raise SystemExit("Install the GitHub CLI (gh) first.")
    except subprocess.SubprocessError:
        raise SystemExit(f"GitHub request failed for {endpoint}. Check gh auth status, "
                         "network access and repository permissions. Traffic needs push access.")
    return json.loads(response.stdout)


def visibility(repo):
    # Compare the same queries over time. Keep only our position, never other search results.
    results = {}
    for query in SEARCHES:
        response = github_get("search/repositories?" + urlencode({"q": query, "per_page": 100}))
        names = [row["full_name"].lower() for row in response["items"]]
        rank = names.index(REPO.lower()) + 1 if REPO.lower() in names else None
        results[query] = {"total": response["total_count"], "checked": len(names),
                          "rank": rank, "partial": response["incomplete_results"]}
    # A referrer can be a private host. Only keep aggregate readings for two public sites.
    referrers = {r["referrer"]: [r["count"], r["uniques"]] for r in api("/traffic/popular/referrers")
                 if r["referrer"] in ("t.co", "github.com")}
    # Only the public setup guide linked from the README and release notes. Never store
    # other paths or titles. GitHub omits pages outside its most popular list.
    guide = f"/{REPO}/blob/main/docs/agents.md".lower()
    visits = next(([row["count"], row["uniques"]] for row in api("/traffic/popular/paths")
                   if row["path"].lower() == guide), None)
    return {"description": bool(repo.get("description")), "homepage": bool(repo.get("homepage")),
            "topics": len(repo.get("topics", [])), "searches": results, "referrers": referrers,
            "agentGuide": visits}


def visibility_lines(discovery):
    lines = ["", "Repository description {}   Homepage {}   Topics {}".format(
        "set" if discovery["description"] else "empty",
        "set" if discovery["homepage"] else "empty", discovery["topics"])]
    for query in SEARCHES:
        result = discovery["searches"][query]
        if result["partial"]:
            position = "incomplete response"
        elif result["rank"]:
            position = f"position {result['rank']}"
        elif not result["total"]:
            position = "no results"
        else:
            position = f"absent from first {result['checked']}"
        lines.append(f"  {query}   {position} ({result['total']} results)")
    lines.append("GitHub top referrers, rolling 14 days. Visitor counts can overlap.")
    for source in ("t.co", "github.com"):
        counts = discovery["referrers"].get(source)
        summary = f"{counts[0]} views, {counts[1]} visitors" if counts else "outside reported list"
        lines.append(f"  {source}   {summary}")
    if "agentGuide" in discovery:
        visits = discovery["agentGuide"]
        summary = f"{visits[0]} views, {visits[1]} visitors" if visits else "outside reported list"
        lines.append(f"Agent setup guide, rolling 14 days   {summary}. Skill installs are unknown.")
    return lines


def snapshot(now, discovery=False):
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
    reading = {
        "repo": REPO, "utc": now.strftime("%Y-%m-%dT%H:%M:%S.%fZ"), "launch": launch,
        "stars": repo["stargazers_count"], "zips": zips, "traffic": traffic,
        "ci": {"runs": len(runs), "passed": sum(r["conclusion"] == "success" for r in runs),
               "reruns": sum(r["run_attempt"] - 1 for r in runs),
               "latest_update": max((r["updated_at"] for r in runs), default="none")},
    }
    if discovery:
        reading["discovery"] = visibility(repo)
    return reading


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
    if "discovery" in current:
        lines.extend(visibility_lines(current["discovery"]))
        lines.append("")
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


def run(previous=None, discovery=False):
    if OUTPUT.parent.is_symlink() or OUTPUT.is_symlink():
        raise SystemExit("Use a local build/adoption directory without symlinks.")
    OUTPUT.mkdir(mode=0o700, parents=True, exist_ok=True)
    path = previous or max(OUTPUT.glob("cull-*.json"), default=None)
    prior = json.loads(path.read_bytes()) if path is not None else None
    if path is not None and not isinstance(prior, dict):
        raise SystemExit("Choose a valid Cull snapshot.")
    now = datetime.now(timezone.utc)
    current = snapshot(now, discovery=discovery)
    summary = report(current, prior)
    prefix = now.strftime("cull-%Y%m%dT%H%M%S.%fZ-")
    with NamedTemporaryFile("w", dir=OUTPUT, prefix=prefix, suffix=".json", delete=False) as out:
        json.dump(current, out, indent=2)
    return f"{summary}\nSaved locally in build/adoption/{Path(out.name).name}"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path, nargs="?", help="prior JSON file (default is latest)")
    parser.add_argument("--discovery", action="store_true", help="check GitHub search, referrers and agent guide traffic")
    try:
        args = parser.parse_args()
        print(run(args.previous, args.discovery))
    except OSError:
        raise SystemExit("Cannot read the prior snapshot or save under build/adoption.")
    except (KeyError, ValueError, TypeError, IndexError, AttributeError):
        raise SystemExit("Unexpected GitHub data or invalid prior snapshot.")
