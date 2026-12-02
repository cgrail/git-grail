# Changelog

## Unreleased

- The pull request pane shows each check, for example a failed build, and the draft, review and conflict state.
- Suggest asks Claude for a commit message. You can edit it before you commit.
- A new feature branch can start from a short description. The app makes the branch name from it, and the pull request gets it as its title.
- The pull request pane shows the diff of the pull request. You can comment on one line of it.
- When a pull request is merged, the app removes its worktree and branch. It keeps a worktree with work that is not in the pull request.
- A clone gets a project folder with `sparse-checkout` for the repo, `main` for the main worktree and `worktrees` for the feature worktrees.
- A feature worktree shows its pull request in a pane on the right. You can create it, read its page, comment on it and merge it.
- Git Grail runs on Macs with Apple silicon and on Intel Macs.
- Clone from GitHub lists your repos from `gh`. You can search the list.
- Clone from GitHub can use another GitHub server, for example a company server. The app keeps the last server you used.
- You can add an untracked file to `.gitignore` from its right-click menu.
- Git Grail is a native macOS git client. It runs the `git` and `gh` tools and uses their login.
- The sidebar shows projects and their worktrees with a status: up to date, behind main, or conflict with main.
- One worktree always has the main branch. Every 90 seconds the app fetches and resets it to `origin/main`.
- You can create a feature worktree, rebase it on main, push it, and create a pull request.
- The project page shows how many commits each worktree is ahead of and behind main, and lists the commits ahead.
- The worktree page shows the changed files and their diff. You can leave a file out of the commit or reset it.
- Undo All removes all changes of a worktree. Redo brings them back.
- You can open a worktree in VS Code.
- The action log shows each action you did.
