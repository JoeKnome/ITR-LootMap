# Git workflow (branches + squash)

Ported from the Cursor rule `git-branch-workflow.mdc`.

## Branches, not worktrees

- Do new work on a normal **feature branch** in the main checkout (`feature/<short-name>`, `fix/<short-name>`, `docs/<short-name>`).
- Don't create or use git worktrees (`.worktrees/`, `.claude/worktrees/`, `git worktree add`) unless the user explicitly asks. When a Superpowers skill or session-isolation default suggests a worktree, use a branch instead.

## Squash before merging to main

- `main` is the integration branch.
- Before merging a feature branch into `main`, squash its commits into **one** commit that describes the final result (soft reset or squash merge). No "try / fix / tune" stacks on `main`.
- Delete the feature branch after merging unless the user wants it kept.

## Pushing

- Push only when the user asks, or when they already asked for it as part of wrap-up or a release.
