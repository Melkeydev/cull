# Security

## Reporting a problem

Cull moves files to the Trash, can ask Finder to do so with an administrator password, and installs
separate launchd jobs for the optional monthly reminder and daily signing alerts. A flaw in any of those matters.

Please report it privately through "Report a vulnerability" on the repository's Security tab on
GitHub, not in a public issue. Say what you did, what happened, and which version of Cull and
macOS you were on.

## How a release is protected

- **Built in the open.** Releases are built by `.github/workflows/release.yml` on GitHub's
  machines when a version tag is pushed, never on someone's laptop. The same run tests the build
  and has it remove and restore a throwaway app before anything is published.
- **Attested.** The published zip and its checksum carry a build-provenance attestation signed
  through Sigstore. `gh attestation verify Cull.zip --repo Melkeydev/cull` checks it, and so does
  the installer when the GitHub CLI is signed in.
- **Signed and notarised.** The same run signs the app with an Apple Developer ID (Melkey, LLC,
  team 67H83UNKK2) and has Apple notarise it, and will not publish a tag unsigned. The
  certificate is a repository secret, loaded into a keychain made for that run and deleted before
  the build is tested. The installer refuses a download not signed by that team.
- **Least privilege.** Workflows read the repository and nothing more; only the publish job can
  write, and only for a tag. Every action is pinned to a commit rather than a movable tag.
- **The installer** uses HTTPS only, refuses to run as root, never uses `sudo`, verifies before it
  unpacks, replaces only a real copy of Cull, and runs nothing until it has arrived whole.
- **Homebrew** checks the download against the SHA-256 written in `Formula/cull.rb`.

## Things worth reporting

- A scheduled signing check that runs without opting in, accepts a changed signing team,
  posts app names on the lock screen or alters an unrelated schedule.
- An agent command that moves a file, accepts a new signing team or exposes unrelated
  file paths. The [optional skill](docs/agents.md) can open Review. Only the user can
  approve a move in Cull. The agent provider may receive results from the agent.
- A skill installation or removal that overwrites someone else’s files or follows a
  redirected agent configuration folder.
- Any way to make Cull move, restore or overwrite a path outside the Applications folders and the
  Library folders it cleans, for example through a crafted app bundle, file name or receipt.
- Any way for another program to have Cull act with more privilege than that program has.
- Any app information Cull sends off the Mac.
