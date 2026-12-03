# Changelog

## Unreleased

- Sync does not reset the main worktree if it has commits that are not on origin.
- If the main worktree has changes, **New Worktree** can take them. The new branch gets the changes and the commits of main, and main goes back to origin.
- A clone goes to `~/Documents/git-grail` by default. The app creates the folder if it does not exist.
- Each sync removes the worktree and the branch of a merged pull request, local and on origin. It keeps a worktree with work that is not in the pull request.
- The check list of a pull request is open if a check failed.
- Suggest Message is off if the message box has text. Claude gets no tools for the suggestion.
- The diff has three styles: Classic, Integrated with line numbers, and Dual Pane with the old and the new file side by side.
- The Integrated and the Dual Pane diff color the code of Swift, Java, JavaScript, TypeScript, JSON and XML files.
- Push can send a feature branch to another branch of origin, for example main. Git refuses if that would remove commits.
- A new worktree folder starts with the repo name, for example `git-grail-main`. The sidebar still shows only the branch.
- The About panel shows the version, the build number and the commit of the app.
- The diff of a pull request shows the review comments below their lines.
- Clone from GitHub also lists the repos you contributed to. The repo with your newest change is at the top.
- Clone from GitHub lists the servers that gh has a login for. You can select one or type another server.
- The conflict check works with git 2.38 and later. Before, it needed git 2.44.
- The worktree page can show the files of the pull request. You can comment on a line of a file, and the comment goes to GitHub.
- The pull request pane shows the checks, for example failed builds, and the review state. It also shows a draft and conflicts with main.
- Suggest Message asks the claude CLI for a commit message. You can change it before you commit.
- A new feature branch can have a short description. The app makes the branch name from it, and the description becomes the title of the pull request.
- When you merge a pull request, the app removes its worktree and local branch. It keeps them if they have work that is not in the pull request.
- A clone gets a project folder with `sparse-checkout` for the repo, `<repo>-main` for the main worktree and `worktrees` for the feature worktrees.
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
