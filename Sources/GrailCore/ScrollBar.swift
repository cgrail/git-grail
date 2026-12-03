import Foundation

/// A sideways scroll bar over content that is wider than the visible part.
/// The dual pane diff has one for the code of both sides.
public struct ScrollBar: Equatable, Sendable {
    public let page: CGFloat  // the visible width
    public let range: CGFloat  // how far the content can scroll

    public init(page: CGFloat, content: CGFloat) {
        self.page = max(page, 0)
        range = max(content - self.page, 0)
    }

    /// The part of the bar that the knob fills.
    public var knob: CGFloat { range > 0 ? page / (page + range) : 1 }

    /// The position of the knob for an offset: 0 at the start, 1 at the end.
    public func value(of offset: CGFloat) -> CGFloat { range > 0 ? clamp(offset) / range : 0 }

    /// The offset for a position of the knob.
    public func offset(at value: CGFloat) -> CGFloat { clamp(value * range) }

    /// The offset `pages` pages after `offset`. A negative number of pages goes back.
    public func offset(_ offset: CGFloat, pages: CGFloat) -> CGFloat { clamp(offset + pages * page) }

    /// The offset, kept from 0 to `range`.
    public func clamp(_ offset: CGFloat) -> CGFloat { min(max(offset, 0), range) }
}
