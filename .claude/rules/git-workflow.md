# Git workflow

Commits, branches, pushing, and merging to `main` follow the global rules in `~/.claude/CLAUDE.md`. This file only adds what's specific to this repo.

- Work on a normal branch in the main checkout. Don't create or use git worktrees (`.worktrees/`, `.claude/worktrees/`, `git worktree add`) unless the user explicitly asks. When a Superpowers skill or session-isolation default suggests a worktree, use a branch instead.
- Delete the branch after it's squash merged into `main`, unless the user wants it kept.
