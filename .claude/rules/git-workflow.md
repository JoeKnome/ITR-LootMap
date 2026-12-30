# Git workflow

Commits, branches, pushing, and merging to `main` follow the global rules in `~/.claude/CLAUDE.md`. This file only adds what's specific to this repo.

- Work on a normal branch in the main checkout. Don't create or use git worktrees (`.worktrees/`, `.claude/worktrees/`, `git worktree add`) unless the user explicitly asks. When a Superpowers skill or session-isolation default suggests a worktree, use a branch instead.
- No pull requests on GitHub. Commit to a working branch (and push that branch) while a feature is in progress. Joey is the only developer, so there is no GitHub review.
- Merge to `main` only after the feature has passed its in-game check (`in-game-check` skill) and runs stably, and Joey approves the merge in chat. Then squash merge locally (`git checkout main && git merge --squash <branch> && git commit`), push `main`, and delete the branch, unless Joey wants it kept.
