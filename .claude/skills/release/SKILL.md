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
6. Create the GitHub release with the zip attached (ask first): `gh release create vX.Y.Z dist/LootMap-X.Y.Z.zip --title "LootMap X.Y.Z" --notes "<changelog section>"`. The GitHub Action is switched off (no runner picked it up for 2.0.1 and 2.0.2; Joey's call, 2026-12-30). Never re-run its old runs: they would upload those versions again.
7. Upload to Nexus through Joey's Chrome: a new version of the main file, archive the previous version, set the mod version, add the changelog lines once (without the `- ` bullets), and update the description from `docs/nexus-description.txt` if it changed, keeping any edits made on the page. Nexus merges a second changelog entry for the same version into the first, doubling every line, and a new entry can take minutes to show, so don't add it again. No replies or reactions to users.
8. Check the public page (main file, version, changelog, description) and report the links.

## First release only (done: 1.8.1 was uploaded by hand)

The Nexus Upload API updates an existing mod page; it doesn't create one. For the first release:

1. Build the zip (step 4) and give the user the path.
2. The user creates the mod page on Nexus (game: Into the Radius VR, domain `intotheradiusvr`) and uploads the zip by hand, using `docs/nexus-description.txt`. Requirement to list: UE4SS For ITR1 (mod 359).
3. Ask for the mod ID and file ID, then set them: `gh variable set NEXUS_MOD_ID`, `gh variable set NEXUS_FILE_ID`. The user sets the API key themselves with `gh secret set NEXUSMODS_API_KEY`. Never ask for the key in chat.
4. Before the first automated upload, check the `Nexus-Mods/upload-action` README for its latest tag and input names and update `.github/workflows/release.yml`.
