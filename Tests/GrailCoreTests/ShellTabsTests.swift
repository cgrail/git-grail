import Testing
@testable import GrailCore

@Test func eachFolderHasItsOwnShellsAndAClosedShellShowsItsNeighbor() {
    var tabs = ShellTabs()
    let zsh = tabs.add(nil, in: "/a")
    let fish = tabs.add("/opt/homebrew/bin/fish", in: "/a")
    let other = tabs.add(nil, in: "/b")
    #expect(tabs.tabs(in: "/a") == [zsh, fish] && tabs.selected(in: "/a") == fish && tabs.selected(in: "/b") == other)
    #expect(fish.name == "fish")
    tabs.select(zsh)
    tabs.close(fish)  // a hidden shell closes, the shown one stays
    #expect(tabs.selected(in: "/a") == zsh)
    tabs.close(tabs.add("/bin/bash", in: "/a"))  // the shown shell closes, so the shell before it shows
    #expect(tabs.selected(in: "/a") == zsh)
    let sh = tabs.add("/bin/sh", in: "/a")
    tabs.select(zsh)
    tabs.close(zsh)  // the first shell closes, so the next one shows
    #expect(tabs.selected(in: "/a") == sh)
    tabs.close(sh)
    #expect(tabs.tabs(in: "/a").isEmpty && tabs.selected(in: "/a") == nil && tabs.all == [other])
}

@Test func listsTheInstalledShellsWithoutCommentsAndFishFirst() {
    let text = "# List of acceptable shells\n\n/bin/zsh\n  /opt/homebrew/bin/fish \n/bin/bash\n"
    #expect(ShellTabs.installed(text) == ["/opt/homebrew/bin/fish", "/usr/local/bin/fish", "/bin/zsh", "/bin/bash"])
    #expect(ShellTabs.installed("/bin/zsh\n") == ["/opt/homebrew/bin/fish", "/usr/local/bin/fish", "/bin/zsh"])  // Homebrew fish is not in /etc/shells
}
