# Reporting a security problem

Cull moves files to the Trash, can ask Finder to do so with an administrator password, and installs
a launchd job when the monthly reminder is on. A flaw in any of those matters.

Please report it privately through "Report a vulnerability" on the repository's Security tab on
GitHub, not in a public issue. Say what you did, what happened, and which version of Cull and
macOS you were on.

Things worth reporting:

- Any way to make Cull move, restore or overwrite a path outside the Applications folders and the
  Library folders it cleans, for example through a crafted app bundle, file name or receipt.
- Any way for another program to have Cull act with more privilege than that program has.
- Anything Cull sends off the Mac beyond the product names in a security check.
