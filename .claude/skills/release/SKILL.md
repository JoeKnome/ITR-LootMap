---
name: release
description: Cut a LootMap release - version bump, changelog, package, tag, GitHub release, Nexus upload. Use when the user asks to release, publish, ship, or upload to Nexus.
disable-model-invocation: true
---

# Release

Confirm the version number with the user before changing anything. Each step that reaches GitHub or Nexus needs the user's go-ahead.

## Preflight

1. On `main`, working tree clean, up to date with `origin/main`. The feature branch has been squash merged locally after Joey's approval in chat (no GitHub pull requests; see `.claude/rules/git-workflow.md`).
2. `scripts\Test-Config.ps1` passes.
3. The change has passed an in-game check (`in-game-check` skill) since the last release.

## Steps

1. Bump `src/scripts/version.lua` (semver: patch for fixes, minor for features or config keys, major for breaking config changes).
2. In `CHANGELOG.md`, move `[Unreleased]` items under `## [X.Y.Z] - YYYY-MM-DD`.
3. If the player-facing text changed, update `packaging/README.md` and `docs/nexus-description.txt` (Nexus BBCode; title "LootMap"). In player text the filter input is the **B button** (the same button as safety/fire select on guns), never ThumbUp. Player-facing text, changelog entries included, follows the "Writing for end users" rule in the global `~/.claude/CLAUDE.md`: features and settings, no implementation detail or stipulations.
4. Run `scripts\Package.ps1`. It fails if the zip would ship a `config.ini` or `config.lua` (the mod creates `config.ini` on first load; shipping one would overwrite player settings on update).
5. Commit `Release vX.Y.Z` and tag `vX.Y.Z`. Ask before pushing; then `git push origin main --tags`.
6. Create the GitHub release (ask first): `gh release create vX.Y.Z --title "LootMap X.Y.Z" --notes "<changelog section>"`. The `release` workflow attaches the zip, uploads it to Nexus as a new version of file 8652534 (archiving the previous version and setting the page version), and posts the notes as the Nexus changelog, one entry per line with the `- ` bullets stripped.
   Never re-run a release run whose Nexus upload step already logged "Mod file version created": it would upload the version twice. Fix the changelog by hand on Nexus instead (Manage > Documentation > Add changelog).
   When the log says "Changelog added successfully", the entry exists even if Manage > Documentation and the public Changelogs list don't show it yet (seen on LootMap 2.0.0: still hidden after 5 minutes). Don't add it again by hand: Nexus merges a second entry for the same version into the first, doubling every line.
7. Watch the run: `gh run watch` (or `gh run list --workflow release`). Report the result and the Nexus file link.

## First release only (done: 1.8.1 was uploaded by hand)

The Nexus Upload API updates an existing mod page; it doesn't create one. For the first release:

1. Build the zip (step 4) and give the user the path.
2. The user creates the mod page on Nexus (game: Into the Radius VR, domain `intotheradiusvr`) and uploads the zip by hand, using `docs/nexus-description.txt`. Requirement to list: UE4SS For ITR1 (mod 359).
3. Ask for the mod ID and file ID, then set them: `gh variable set NEXUS_MOD_ID`, `gh variable set NEXUS_FILE_ID`. The user sets the API key themselves with `gh secret set NEXUSMODS_API_KEY`. Never ask for the key in chat.
4. Before the first automated upload, check the `Nexus-Mods/upload-action` README for its latest tag and input names and update `.github/workflows/release.yml`.
