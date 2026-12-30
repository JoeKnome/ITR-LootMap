---
name: in-game-check
description: Verify a change in Into the Radius by deploying, asking the user to do a specific in-game action, then reading UE4SS.log. Use before calling any game-facing change done.
---

# In-game check

Only the user can play (VR), so this is a hand-off loop. Joey is often away from the VR PC: collect every check that needs the headset into one numbered list and ask for them together.

1. Make sure the change is deployed (use the `deploy` skill).
2. Find the log: resolve LuaMods from `local.paths.psd1`, then the log is `<LuaMods>\..\UE4SS.log`. Note its current size or last line so you can read only new output afterwards.
3. Ask for **concrete actions** and what to report. Be specific, for example: "Load a save in a Radius zone, open the local map, press B (the safety/fire select button) until the label says LootMap: Guns, then tell me what pins you see."
4. Read the new part of the log and filter to `[LootMap]` lines (also show any Lua errors near them).
5. Report what the log shows against what was expected, and say plainly whether the check passed. If it didn't, propose the next experiment rather than guessing a fix. Record notable findings in `docs/design.md` or `docs/exploration/`. If the feature passed and runs stably, ask Joey in chat to approve merging the working branch to `main` (local squash merge, no GitHub pull request; see `.claude/rules/git-workflow.md`).
