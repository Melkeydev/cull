# Cull for Codex and Claude Code

Ask which large apps went unused, who signed a copy or what an uninstall would include.
The skill requires Cull 0.1.6 or later. [Watch the 15-second demo](Cull-Agents.mp4).

## Use Cull from any project

1. Open **Cull → Install Cull Skill…** in the Mac menu bar. In the preview, use **Cull Preview**.
2. Choose **Install** beside Codex, Claude Code or each one separately.
3. Choose **Copy prompt** and paste it into a new chat.

> Which apps over 1 GB haven’t I used in six months? Check for signing team changes.

The copied question checks your Mac. Cull runs locally. Your agent may send results to its
provider, including app names, usage, signing teams and any paths it requests.
For a fictional trial, ask “Using only Cull demo data, what would uninstalling Studio Reel include?”

<img src="preview/agent-skill.png" width="550" alt="Cull shows the skill installed for Codex with Copy prompt available. Claude Code has a separate Install button.">

## How the agent finds Cull

In a new chat, the agent can match your question to the skill description. To request Cull
directly, start with `$cull` in Codex or `/cull` in Claude Code. If the shortcut is missing,
restart the client and check that the skill still shows **Installed** in Cull.

A skill tells your agent when to use Cull and how to run its local commands. Installation adds
a link to the bundled instructions and helper at `~/.agents/skills/cull` for Codex or
`~/.claude/skills/cull` for Claude Code. It creates the parent folders if needed and leaves
existing items alone. Cull starts no service, grants no permissions and sends no app information
when you install the skill. Your agent’s normal permissions still apply.

Choose **Remove link** in the same menu before moving or uninstalling this copy of Cull.
Updating it in place updates the linked skill too. Other skills and projects stay untouched.

## Try the sample from Terminal

For a standard installation, use `app=/Applications/Cull.app`. For a separate preview, build
from the project root on a Mac with Swift 6. Preview keeps its own settings, signing history
and Undo records.

```sh
./scripts/bundle.sh --preview
app="$PWD/build/Cull Preview.app"
```

Run the helper from the chosen app. No agent account is required.

```sh
skill="$app/Contents/Resources/cull"
"$skill/scripts/cull" --list --unused-days 180 --min-bytes 1000000000 --limit 5 --demo
```

The sample has one match, Studio Reel. Try asking the agent these questions.

- “Using only Cull demo data, which apps over 1 GB went unused for six months?”
- “In the Cull demo, has anyone changed signing teams? Why does Draft Table appear in Security?”
- “Show me both Drydock copies in the Cull demo. Which one was opened most recently?”

## Optional setup for one project

Skip this step if you installed the skill in Cull. To limit it to one project, set `skill`
as above, run the pair of lines for your client in that project and start a new session.
The in-app **Remove link** action only manages the links in your home folder.

```sh
# Codex
mkdir -p .agents/skills
ln -s "$skill" .agents/skills/

# Claude Code
mkdir -p .claude/skills
ln -s "$skill" .claude/skills/
```

Use `$cull` in Codex or `/cull` in Claude Code. The skill uses the app it came with. A
[standalone copy](../skills/cull) also checks the command line and both Applications folders.
Set `CULL_BIN` to the absolute path of a compatible executable to choose it explicitly.
The helper checks compatibility first. It supplies `--json` for you.

## Use the executable directly

These queries use fictional apps. Omit `--demo` only to check this Mac. For live data,
select an actual path from search or Finder.

```sh
cull="$app/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")"
"$cull" --list --unused-days 180 --min-bytes 1000000000 --limit 5 --json --demo
"$cull" --list --unused-days 180 --min-bytes 1000000000 --with-security --json --demo
"$cull" --security --needs-review --json --demo
"$cull" --list --search Drydock --paths --json --demo
"$cull" --inspect "/Applications/Studio Reel.app" --json --demo
"$cull" --plan --path "/Applications/Studio Reel.app" --json --demo
```

- **List** groups copies by bundle identifier. The newest evidence counts for the group.
  Unused suggestions exclude kept, running and ineligible copies. Size filters apply to
  bundle bytes, largest first. Unknown age alone never qualifies. File writes and installation
  estimates are weaker evidence than a recorded open. Screen Time can be shared across copies.
- **List with signatures** is available in 0.1.7. Add `--with-security` to `--list --json`
  for one inventory scan. Cull verifies every copy in the groups returned after filtering
  and `--limit`. Each copy gets a `security` field. Check `checkedCount`, `incomplete` and
  `historyAvailable` in the result. For a full security scan, use `--security`.
- **Security** checks each matching copy, including kept apps. Narrow it with an exact name
  or `--path`. Check `incomplete`, `unavailableCount` and `historyAvailable` before drawing conclusions.
  Signer comparisons distinguish `changed`, `unchanged`, `noHistory`, `historyUnavailable`
  and `unverified`. A valid signature cannot prove safety.
- **Inspect** checks a local app without launching it. An unlisted download gets a signature
  check and bundle size only. An offline notarization result can be inconclusive.
- **Plan** requires one absolute path in JSON mode. When several copies match, ask the user
  to choose one. The estimate includes the app and matched caches and other files. Shared
  data stays behind. A blocked copy reports its eligibility and zero bytes. Moving files to
  the Trash may only free space once it’s emptied.

Each JSON command prints one object with `schemaVersion` 1, `demo`, `ok` and either `result`
or an `error` with `code` and `message`. A parsed request includes `command`. Optional fields
are omitted when unknown. Paths require `--paths`, even on a plan. List and security
`matchedCount` values are before `--limit`. Exit 0 means a query completed, including one
that found a broken signature. Exit 1 means the request failed. Exit 2 means invalid usage.
The queries leave apps, preferences, Undo records and signing history alone.

## Open Review

Only after the user requests a native review for one live copy, run
`"$cull" --plan --path "/Applications/Example.app" --open-review` with that copy’s exact path.
This requires a bundled app and a shell allowed to open macOS windows. It cannot be combined
with JSON or the demo. Cull rescans, checks the copy again and rebuilds the file list locally.
It reports success when Review appears. The normal window’s activity log settings apply.

The user can uncheck files, cancel or choose **Move to Trash**. The command cannot confirm,
undo or approve a new signing team. If the client blocks opening windows, stop at the text
preview and use Cull’s window for Review.
