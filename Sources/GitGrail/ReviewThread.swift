import GrailCore
import SwiftUI

/// The review comments on one line of a pull request diff, oldest first.
struct ReviewThread: View {
    let comments: [ReviewComment]
    var title: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.caption).foregroundStyle(.secondary) }
            ForEach(comments) { c in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(c.user.login).fontWeight(.semibold)
                        Text(c.createdAt, format: .relative(presentation: .named)).foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    Text(markdown(c.body)).font(.callout)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: 600, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
        .padding(.leading, 24)
        .padding(.vertical, 4)
    }

    /// GitHub comments are Markdown. Show bold, code and links, and keep the line breaks.
    private func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
