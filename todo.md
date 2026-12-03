Todo

- [x] to clone a repo. offer the logged in github instances from gh auth status in a combo box
- [x] offer to clone repos with the latest change from my side or a repo which i've created recently. do not sort repos alphabetically, use last change or created date and list newest on the top. do not only list repos which i own, but also repos i've contributed to.
- [x] show the existing review comments in the pull request diff
- [x] show version in about dialog
- [x] the folder name for a workspace should have the repo name it. not in the tree, but only in the folder name. so for example `main` from the repo `git-grail` becomes `git-grail-main`
- [x] allow to push from feature branch to other existing branch like main
- [x] implement nicer diff view with dual pane view (old/new) and make it switchable (classic, dual pane, integrated). is there a library which even supports syntax highlighting for languages like json, js, ts, java, swift etc.
- [ ] syntax highlighting in the diff: add a library to the app target? Proposal: HighlightSwift (highlight.js through JavaScriptCore, MIT, has json, js, ts, java, swift). Other choice: tree-sitter with Neon, more exact, but one grammar package per language.
