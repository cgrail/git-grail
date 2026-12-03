Todo

- [x] to clone a repo. offer the logged in github instances from gh auth status in a combo box
- [x] offer to clone repos with the latest change from my side or a repo which i've created recently. do not sort repos alphabetically, use last change or created date and list newest on the top. do not only list repos which i own, but also repos i've contributed to.
- [x] show the existing review comments in the pull request diff
- [x] show version in about dialog
- [x] the folder name for a workspace should have the repo name it. not in the tree, but only in the folder name. so for example `main` from the repo `git-grail` becomes `git-grail-main`
- [x] allow to push from feature branch to other existing branch like main
- [x] implement nicer diff view with dual pane view (old/new) and make it switchable (classic, dual pane, integrated). is there a library which even supports syntax highlighting for languages like json, js, ts, java, swift etc.
- [x] syntax highlighting in the diff: use tree-sitter with Neon and implement support for java, javascript, typescript, json, xml, swift
- [x] default checkout path is ~/Documents/git-grail/ - create the folder if it does not exist
- [x] allow option to start with main branch/checkout folder, do changes which are not overwriten. the app should check if main has changes or changed files and then don't do a git reset. allow something like create feature branch and worktree from current changes in main.
- [x] show status of which branch/worktree is already pushed and where a pr is already there, show the pr number as part of the label like `todo (4711)` and build status like ✅ or ❌
- [x] in the tree with worktrees show the 2 of the largest files which are changed so that it's simpler to see which branches contain which file changes. add an option in the menu to show/hide changed files
- [x] always show labels in the menu by default
- [ ] add support for cli. use libghostty. by default it should be shown at the bottom. but it should also be possible to have the terminal as tab in the main view
- [ ] show propper error messages if git cli, gh cli is not installed or login failed. show command line commands. allow to start terminal and fix for example gh auth login
- [ ] add view to show git logs/history/commit history. start with a simple plain list like github desktop. on selection of commit, show changed files
- [ ] add option to switch to graph view. make it simple. allow showing/hiding branches. on 
- [ ] if main worktree is being changed, show warning that it can't be auto updated like ⚠️