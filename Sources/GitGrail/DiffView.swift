import GrailCore
import SwiftUI

/// How the diff view shows a diff. The settings keep the raw value.
enum DiffStyle: String, CaseIterable {
    case classic, integrated, dualPane

    var title: String {
        switch self {
        case .classic: "Classic"
        case .integrated: "Integrated"
        case .dualPane: "Dual Pane"
        }
    }
}

/// A fast diff view: it draws only the visible lines, in the style that the user selects.
/// `reviewComments` of a pull request show below their lines.
/// With `comment`, each code line of a pull request diff gets a button to add a review comment.
struct DiffView: View {
    let text: String
    var reviewComments: [ReviewComment] = []
    var comment: (@MainActor (DiffAnchor, String) async -> Bool)?
    @AppStorage("diffStyle") private var style = DiffStyle.integrated
    @AppStorage("hideWhitespace") private var hideWhitespace = false
    @AppStorage("wrapLines") private var wrap = false
    @State private var colored = (text: "", lines: [DiffLine]())  // the lines of `text` with their syntax colors
    @State private var shift: CGFloat = 0  // how far both sides of the dual pane scroll sideways
    @State private var bar = ScrollBar(page: 0, content: 0)  // the latest `sideBar`, for `scroll`
    @State private var width: CGFloat = 0
    @State private var hovering = false
    @State private var monitor: Any?
    static let maxLines = 20_000
    static let charWidth = ("M" as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)]).width

    var body: some View {
        let lines = colored.text == text ? colored.lines : Array(Parse.diffLines(text).prefix(Self.maxLines))
        let code = lines.filter { $0.kind != .header }  // the file names are in the file list already
        let placed = Parse.place(reviewComments, in: text)
        // The dual pane keeps the width of the view. Its two sides scroll sideways together, see `scroll` and `SideScrollBar`.
        let axes: Axis.Set = wrap || style == .dualPane ? .vertical : [.vertical, .horizontal]
        // A lazy stack that scrolls sideways takes the width of its first rows, so the later rows wrap.
        // It gets the width of the longest line (a tab counts as 4 characters) or of the view.
        let longest = wrap ? 0 : lines.map { $0.raw.utf8.reduce(0) { $0 + ($1 == 9 ? 4 : 1) } }.max() ?? 0
        // 16 is the padding, 64 the gutter of one side
        let sideBar = ScrollBar(page: (width - 16) / 2 - 64, content: CGFloat(longest) * Self.charWidth)
        let fromGitHub = comment != nil  // the pull request diff comes from GitHub with all whitespace changes
        VStack(spacing: 0) {
            HStack {
                Picker("Diff style", selection: $style) {
                    ForEach(DiffStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .help("Classic shows the diff as git prints it. Integrated adds line numbers. Dual Pane shows the old and the new file side by side.")
                Menu {
                    Toggle("Hide Whitespace Changes", isOn: $hideWhitespace).disabled(fromGitHub)
                    Toggle("Wrap Lines", isOn: $wrap)
                } label: { Image(systemName: "gearshape") }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Diff settings")
            }
            .padding(6)
            Divider()
            ScrollView(axes) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !placed.other.isEmpty { ReviewThread(comments: placed.other, title: "Not on a line of this diff") }
                    switch style {
                    case .classic:
                        ForEach(lines) { line in
                            ClassicRow(line: line, comment: comment)
                            thread(placed.lines, [line.id])
                        }
                    case .integrated:
                        ForEach(code) { line in
                            IntegratedRow(line: line, comment: comment)
                            thread(placed.lines, [line.id])
                        }
                    case .dualPane:
                        ForEach(Parse.sideBySide(code)) { row in
                            DualPaneRow(row: row, comment: comment, shift: wrap ? nil : sideBar.clamp(shift)).lineLimit(wrap ? nil : 1)
                            thread(placed.lines, Set([row.left?.id, row.right?.id].compactMap { $0 }).sorted())
                        }
                    }
                }
                .textSelection(.enabled)
                .modifier(LinesWidth(sideways: axes.contains(.horizontal), longest: CGFloat(longest) * Self.charWidth + 120))  // 120 is the gutter
                .padding(8)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onHover { hovering = $0 }
            .onChange(of: sideBar, initial: true) { bar = $1 }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay {
                if text.isEmpty {
                    Text(hideWhitespace && !fromGitHub ? "No diff to show. Whitespace changes are hidden." : "Select a file to see its diff")
                        .foregroundStyle(.secondary)
                }
            }
            if style == .dualPane, !wrap, sideBar.range > 0 {
                SideScrollBar(shift: $shift, bar: sideBar).frame(height: SideScrollBar.height)
            }
        }
        .onAppear { monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: scroll) }
        .onDisappear { monitor.map(NSEvent.removeMonitor); monitor = nil }
        .task(id: text) {
            shift = 0
            // The diff shows at once without colors. The colors come when tree-sitter is done.
            let (text, max) = (text, Self.maxLines)
            colored = (text, await Task.detached { Syntax.highlight(Array(Parse.diffLines(text).prefix(max))) }.value)
        }
    }

    /// A sideways scroll over the dual pane moves the code of both sides. A vertical scroll goes on to the scroll view.
    private func scroll(_ event: NSEvent) -> NSEvent? {
        guard hovering, style == .dualPane, !wrap, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return event }
        let step: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10  // a mouse wheel counts in lines
        shift = bar.clamp(shift - event.scrollingDeltaX * step)
        return nil
    }

    /// The review comments on the diff lines `ids`.
    @ViewBuilder private func thread(_ lines: [Int: [ReviewComment]], _ ids: [Int]) -> some View {
        let comments = ids.flatMap { lines[$0] ?? [] }
        if !comments.isEmpty { ReviewThread(comments: comments) }
    }
}

/// The width of the diff lines.
/// A scroll view that scrolls sideways gives its lines no width, so they get the width of the view or of the longest line.
/// A scroll view that does not scroll sideways gives its own width. The lines start at its left edge.
private struct LinesWidth: ViewModifier {
    let sideways: Bool
    let longest: CGFloat  // the width of the longest line with its gutter

    @ViewBuilder func body(content: Content) -> some View {
        if sideways {
            content.containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in max(width - 16, longest) }  // 16 is the padding
        } else {
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A button that adds a review comment on one line of a pull request diff. It is not visible on a line that is not code.
struct CommentButton: View {
    let anchor: DiffAnchor?
    let comment: @MainActor (DiffAnchor, String) async -> Bool
    @State private var open = false
    @State private var draft = ""

    var body: some View {
        Button { open = true } label: { Image(systemName: "plus.bubble").font(.system(size: 10)) }
            .buttonStyle(.borderless)
            .frame(width: 16)
            .help("Comment on this line")
            .opacity(anchor == nil ? 0 : 1)
            .disabled(anchor == nil)
            .popover(isPresented: $open) {
                VStack(alignment: .trailing, spacing: 6) {
                    TextField("Comment", text: $draft, axis: .vertical).lineLimit(3...8)
                    Button("Comment") {
                        guard let anchor else { return }
                        Task { if await comment(anchor, draft) { draft = ""; open = false } }
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding()
                .frame(width: 320)
            }
    }
}
