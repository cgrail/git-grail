<p align="center"><img src="Sources/GitGrail/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="The Git Grail icon: a gold grail with a git branch"></p>

# Git Grail

**A native macOS git client for people who work on many branches at the same time.**

Each branch gets its own worktree, and Git Grail keeps all of them in one window.
You see at a glance which branch is behind, which has conflicts and which pull request failed its checks.
Git Grail keeps main up to date and removes the worktrees of merged pull requests for you.

## Why Git Grail

- **Every branch in its own folder.** A new feature branch gets its own worktree. You never stash to switch branches again.
- **Know about conflicts before you rebase.** Each worktree shows if it is behind main and if a rebase has conflicts. The check does not touch your files.
- **Main that stays up to date.** Every 90 seconds the app fetches and resets main to origin. If main has work of yours, the app keeps it and offers to move it to a new branch.
- **No old worktrees.** When a pull request merges, the app removes its worktree and branch. If a worktree has work that is not in the pull request, the app keeps it.
- **Pull requests next to the code.** Create, read, comment on and merge a pull request in a pane next to its worktree. The pane shows the checks and the review state.
- **Diffs that are easy to read.** Classic, Integrated or Dual Pane, with colors for Swift, Java, JavaScript, TypeScript, JSON, XML and Markdown.
- **A real terminal in each worktree.** Start as many shells as you like, for example zsh and fish. Show the terminal below the page or as a full tab.
- **Commit messages from Claude.** **Suggest Message** asks the `claude` CLI for a message about the files in the commit.
- **No new passwords.** Git Grail runs `git` and `gh` for each action and keeps no credentials of its own. It uses the login that `git` and `gh` already have.

## Requirements

- macOS 14 or later
- `git` 2.38 or later (the app uses `git merge-tree --write-tree`)
- `gh` with `gh auth login` done, for clone and pull requests
- The `claude` CLI, logged in, for **Suggest Message**
- Visual Studio Code, for "Open in VS Code"

If `git` or `gh` is not installed, or has no login, the error shows the command that fixes it:

| Problem | Command |
|---------|---------|
| `gh` is not installed | `brew install gh` |
| `git` is not installed | `xcode-select --install` |
| `gh` is not logged in | `gh auth login` |
| `git` has no login for GitHub | `gh auth setup-git` |

Select **Run in Terminal** to run the command in the terminal of the app.

## Build and run

```sh
./scripts/bundle.sh          # builds dist/GitGrail.app
open dist/GitGrail.app
```

To install the app, copy `dist/GitGrail.app` to `/Applications`.
The About panel shows the version, the build number and the commit of the build. The build number is the number of commits.
The build needs Xcode. If `xcode-select -p` shows the Command Line Tools, run `sudo xcode-select -s /Applications/Xcode.app`.
For development, open `GitGrail.xcodeproj` in Xcode and run the `GitGrail` scheme.
To change the app icon, edit `scripts/make-icon.swift`, then run `swift scripts/make-icon.swift`. It writes each size to the asset catalog.
The app code is in `Sources/GitGrail`. The core logic and its tests are a Swift package in `Sources/GrailCore` and `Tests`.

Run the tests and see the coverage of each core file:

```sh
./scripts/test.sh
```

## How it works

### Projects and worktrees

- Add an existing repo with **+ → Add Existing Repo…**. The **+** button is above the sidebar.
- To clone, select **+ → Clone from GitHub…**. The sheet lists your repos and the repos you contributed to in the last year. The repo with your newest change is at the top: your last push, a new repo, or your last commit, issue, pull request or review. Search the list, or type any `owner/name`. **Server** lists the GitHub servers that `gh auth status` shows a login for. Select a server, or type its host, for example `github.example.com`. To add a server, log in with `gh auth login --hostname <server>`.
- The sidebar shows a tree: project → worktrees. Each row has a status icon, the number of changed files, and ↑ahead ↓behind.
  If the branch has an open pull request, its number follows the branch, for example `todo (4711)`. The check icon shows the result of its checks.
  Under the branch, the row shows the two files with the most changed lines since the branch left `origin/main`. Commits and changes in the worktree both count.
  To show or hide these files, select **View → Show Changed Files**.
  The cloud icon shows if the branch is pushed. An orange cloud with an arrow means that origin does not have all commits. A crossed-out cloud means that origin does not have the branch.
- The clone goes to `~/Documents/git-grail` if you do not select another folder. The app creates the folder if it does not exist.
- **Layout** in the clone sheet selects the type of clone. **Normal** makes a normal clone in `<folder>/<name>` with the files of the main branch. It has no **New Worktree**. To work on another branch, switch the branch in the clone, for example with `git switch -c <branch>`. **Normal** is the default.
- A clone with the **Worktrees (Advanced)** layout gets its own project folder, for example `~/Documents/git-grail/git-grail`:

  | Folder | Content |
  |--------|---------|
  | `git-grail/sparse-checkout` | The repo. Its sparse checkout has no files, so you do not work here. |
  | `git-grail/git-grail-main` | The main worktree |
  | `git-grail/worktrees/git-grail-<branch>` | The feature worktrees |

- A worktree folder starts with the repo name, so an editor window shows the repo. The sidebar shows only the branch.
- An added repo keeps its folder. As a normal clone, it has no **New Worktree**. The sidebar still shows the worktrees that it has.
- One worktree always has the main branch. If no worktree has it, the app creates it: `git-grail-main` in the project folder of a clone, or `<repo>.worktrees/<repo>-main` for an added repo.
- **New Worktree** creates a feature branch from `origin/main` in the worktrees folder. Only a clone with the **Worktrees (Advanced)** layout has it.
  To start one, move the pointer on the project in the sidebar and select the button next to its name. You can also right-click the project and select **New Worktree…**.
  Type a short description, for example `Fix the login timeout`. The app makes the branch name `feature/fix-the-login-timeout` from it. You can change the name.
- To remove a feature worktree, right-click it in the sidebar and select **Remove Worktree…**.
  The branch stays. If the worktree has changes or conflicts, the button is **Remove Worktree and Changes**. Then the changes get lost.

### Toolbar

Above the sidebar, **Sync** (the round arrow) starts a sync, and **+** adds a project.
While a sync or an action runs, the arrow turns and you cannot click it.
The toolbar of the page has the buttons of the page, for example **Open in VS Code**.
**Open in VS Code** shows the blue Visual Studio Code icon, as the brand guidelines of Visual Studio Code ask.
These buttons show their names next to the icons. To show only the icons, clear **View → Show Toolbar Labels**.
A feature worktree has **Push** and **Pull Request** next to **Rebase on main**, at the top of its page.
**Terminal** is at the bottom right of the window.

The menus have the other actions:

| Menu item | Shortcut | Action |
|-----------|----------|--------|
| **Edit → Undo All Changes** | ⌥⌘Z | Removes all changes of the selected worktree |
| **Edit → Redo Changes** | ⇧⌥⌘Z | Brings back the last removed changes |
| **View → Show Pull Request** | | Shows or hides the pull request pane |
| **View → Show Action Log** | ⌥⌘L | Shows or hides the action log |
| **Git → Push** | ⇧⌘P | Pushes the selected feature branch |

### Terminal

The terminal shows below the page. It uses libghostty, the core of the Ghostty terminal.
- The shell starts in the selected worktree. If you select a project, it starts in the main worktree.
- Each worktree has its own shells. If you select another worktree, its shells keep running.
- A worktree can have more than one shell. The bar above the terminal has a button for each shell. Select a button to show its shell.
  To close a shell, select its × or type `exit`.
- To start a shell, select **+**. It starts the default shell. If fish is installed, fish is the default.
  To start another shell, for example `fish`, open the menu next to **+**. The menu lists the shells in `/etc/shells`, and fish if Homebrew installed it.
- To change the default shell, select **Default Shell** in the menu next to **+**. **Login Shell** is the shell of your user account.
- To change the height of the terminal, drag the line above it. The terminal keeps this height for each page.
- To show the terminal as a tab next to the page, select **View → Terminal Placement → Tab**.
- To show or hide the terminal, select **Terminal** at the bottom right of the window, or **View → Show Terminal** (⌃`).

### Sync

Every 90 seconds the app runs `git fetch --prune origin` for each project.
Then it runs `git reset --hard origin/main` in the main worktree.
If the main worktree has changes or commits that are not on origin, the app does not reset it. A warning shows in the sidebar, on the project page and on the page of the main worktree.
So you can work in the main worktree.
In a clone with the **Worktrees (Advanced)** layout, you can move this work to a feature branch. Select **Move to New Worktree…** next to the warning.
The new branch starts at the main worktree and gets its changes and commits. Then the main worktree goes back to `origin/main`.
**New Worktree** shows the same option as **Take the changes of the main worktree**.
Then the app removes the worktree and the branch of each merged pull request, local and on origin.
If a worktree has changes or commits that are not in the pull request, the app keeps it, so no work gets lost.
**Sync** above the sidebar, or **Git → Sync All Now** (⇧⌘R), starts a sync at once. ⌘R refreshes the selected project.

### Status

| Icon | Meaning |
|------|---------|
| Green check | The branch is up to date with `origin/main` |
| Yellow triangle | The branch is behind `origin/main`, and a rebase has no conflicts |
| Red octagon | A rebase on `origin/main` has conflicts |

The app checks for conflicts with `git merge-tree`. It does not change your worktree or your branches.
**Rebase on main** runs `git rebase --autostash origin/main`. If the rebase stops on a conflict, the app aborts it, so your branch stays as it was.

### Files, diff and commit

- The worktree page lists the changed files. The diff shows all files one after the other, as on GitHub. Select a file to go to its diff.
  Each file has a header with its path and the number of added and removed lines. The arrow in the header hides or shows the lines of the file.
  If the worktree has no changes, the page shows next steps: **Open in VS Code**, **Show in Finder** and **View on GitHub** (`gh browse`).
- **History** below the changed files lists the commits of the worktree, newest first, as in VS Code. Click a commit to open it. Its changed files show below it in a tree of folders. Select a file to see the diff of the commit at that file.
  A merge commit shows the changes that it brought in. The list shows the last 1000 commits. Drag the line above **History** to change its height.
- Select **Graph** above the commits to see the local branches of the project and how they merge. Each commit shows its branches and tags.
  To hide a branch, clear it in the **Branches** menu. The app keeps the hidden branches until it quits.
- Select the style of the diff above it. **Classic** shows the diff as git prints it. **Integrated** adds the line numbers.
  **Dual Pane** shows the old file on the left and the new file on the right. The app keeps the style you select.
- The gear menu next to the style has two settings. The app keeps both.
  **Hide Whitespace Changes** hides lines with only whitespace changes (`git diff -w`). It does not work for the pull request diff, because that diff comes from GitHub.
  **Wrap Lines** breaks long lines to fit the width. Without it, the diff scrolls sideways. In Dual Pane, each side keeps half the width, and the code of both sides scrolls sideways together. The scroll bar below the diff also moves the code.
- **Integrated** and **Dual Pane** color the code of Swift, Java, JavaScript, TypeScript, JSON, XML and Markdown files.
  The app knows the language from the file extension. It uses tree-sitter on the lines of the diff, so it does not see the full file.
- Clear the checkbox of a file to leave it out of the commit.
- The reset button of a file removes its changes.
- To ignore an untracked file, right-click it and select **Add to .gitignore**. The app adds the exact path to the `.gitignore` at the worktree root.
- **Suggest Message** sends the diff of the files in the commit to `claude -p`, with no tools. The answer goes into the commit message box. Change it if you want, then commit.
  If the message box has text, **Suggest Message** is off.
- **Edit → Undo All Changes** (⌥⌘Z) removes all changes of the worktree. **Edit → Redo Changes** (⇧⌥⌘Z) brings back the last removed changes.
  Undo and reset save the changes with `git stash`, so Redo can always restore them.
- **Push** runs `git push -u origin HEAD`. It is next to **Rebase on main**, and in the menu as **Git → Push** (⇧⌘P).
  To push the branch to another branch of origin, for example `main`, select it in the menu of **Push**. The app asks first.
  Git refuses if the other branch has commits that your branch does not have.

### Pull requests

- The pull request pane is on the right of a feature worktree. **Pull Request** next to **Push**, or **View → Show Pull Request**, shows or hides it.
- If the branch has no pull request, **Create Pull Request** pushes and runs `gh pr create --fill`.
  If the branch has a description, the description is the title of the pull request.
- Under the title, the pane shows the state of the pull request: draft, review, conflicts with main, and the checks.
  Open the check summary to see each check, for example a build. If a check failed, the list is open. Select a check to open its page in your browser.
- The pane shows the pull request page from GitHub. Log in to GitHub in the pane one time. The login stays.
- The safari button opens the page in your browser.
- Type in the comment box and select **Comment** to add a comment with `gh pr comment`.
- To see the files of the pull request, select **Pull Request** above the file list. The app loads the diff with `gh pr diff`.
  The diff shows all files one after the other. Select a file to go to its diff.
  The review comments show below their lines, and the file list shows how many comments each file has.
  A comment that is not on a line of the diff, for example an outdated comment, shows at the top of the diff of its file.
  To comment on a line, select the comment button next to it. The app adds the comment to the pull request with `gh api`.
- **Merge** merges with a merge commit, a squash or a rebase, with `gh pr merge`. Then the app syncs, and removes the worktree and the branch, as a sync does.
- If you merge on GitHub, select **Remove Worktree** in the pane to remove them.
- The app keeps the worktree and the branch if the worktree has changes, or if the branch has commits that are not in the pull request.

### Action log

**View → Show Action Log** (⌥⌘L) shows each action you did, with its result.
The app keeps the last 500 entries in `~/Library/Application Support/GitGrail/actions.jsonl`.
