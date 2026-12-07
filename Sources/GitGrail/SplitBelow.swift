import AppKit
import SwiftUI

/// A page with a pane below it. Drag the line between them to change the height of the pane.
/// The pane keeps its height when the page changes, and the app keeps the height under `key` for the next start.
/// A VSplitView instead gave the pane a new height each time you selected a page of another kind.
struct SplitBelow<Page: View, Pane: View>: View {
    @AppStorage private var height: Double
    private let minPage: Double
    private let minPane: Double
    private let page: Page
    private let pane: Pane
    @State private var dragStart: Double?

    init(key: String, height: Double, minPage: Double, minPane: Double = 100,
         @ViewBuilder page: () -> Page, @ViewBuilder pane: () -> Pane) {
        _height = AppStorage(wrappedValue: height, key)
        (self.minPage, self.minPane, self.page, self.pane) = (minPage, minPane, page(), pane())
    }

    var body: some View {
        GeometryReader { geo in
            let maxHeight = max(minPane, geo.size.height - minPage)  // the page keeps at least minPage points
            VStack(spacing: 0) {
                page.frame(maxHeight: .infinity)
                Divider()
                    .padding(.vertical, 3).contentShape(Rectangle()).padding(.vertical, -3)
                    .onHover { $0 ? NSCursor.resizeUpDown.push() : NSCursor.pop() }
                    .gesture(DragGesture(coordinateSpace: .global)
                        .onChanged { drag in
                            let start = dragStart ?? min(height, maxHeight)
                            dragStart = start
                            height = min(max(start - drag.translation.height, minPane), maxHeight)
                        }
                        .onEnded { _ in dragStart = nil })
                pane.frame(height: min(max(height, minPane), maxHeight))
            }
        }
    }
}
