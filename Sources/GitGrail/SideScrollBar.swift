import AppKit
import GrailCore
import SwiftUI

/// The scroll bar below the dual pane. It shows how far the code of both sides scrolls sideways, and moves it.
struct SideScrollBar: NSViewRepresentable {
    @Binding var shift: CGFloat
    let bar: ScrollBar

    // A legacy scroller, because an overlay scroller is not visible on its own.
    static let height = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)

    func makeNSView(context: Context) -> NSScroller {
        // A scroller that is wider than high is horizontal.
        let scroller = NSScroller(frame: NSRect(x: 0, y: 0, width: 100, height: Self.height))
        scroller.scrollerStyle = .legacy
        scroller.target = context.coordinator
        scroller.action = #selector(Coordinator.scroll(_:))
        return scroller
    }

    func updateNSView(_ scroller: NSScroller, context: Context) {
        context.coordinator.parent = self
        scroller.isEnabled = bar.range > 0
        scroller.knobProportion = bar.knob
        scroller.doubleValue = Double(bar.value(of: shift))
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor final class Coordinator: NSObject {
        var parent: SideScrollBar

        init(parent: SideScrollBar) { self.parent = parent }

        @objc func scroll(_ scroller: NSScroller) {
            let (bar, shift) = (parent.bar, parent.$shift)
            switch scroller.hitPart {
            case .decrementPage: shift.wrappedValue = bar.offset(shift.wrappedValue, pages: -1)
            case .incrementPage: shift.wrappedValue = bar.offset(shift.wrappedValue, pages: 1)
            // A drag of the knob, or a click in the bar if the system setting jumps to the spot
            default: shift.wrappedValue = bar.offset(at: CGFloat(scroller.doubleValue))
            }
        }
    }
}
