import AppKit
import SwiftUI

/// A text field with a list of values to select from. SwiftUI has no combo box on macOS, so this wraps NSComboBox.
struct ComboBox: NSViewRepresentable {
    let items: [String]
    @Binding var text: String
    var prompt = ""
    /// Runs when the user selects a value from the list or presses Return.
    var onCommit: () -> Void = {}

    func makeNSView(context: Context) -> NSComboBox {
        let box = NSComboBox()
        box.completes = true
        box.placeholderString = prompt
        box.delegate = context.coordinator
        box.target = context.coordinator
        box.action = #selector(Coordinator.returnPressed(_:))
        box.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return box
    }

    func updateNSView(_ box: NSComboBox, context: Context) {
        context.coordinator.parent = self
        if box.objectValues as? [String] != items {
            box.removeAllItems()
            box.addItems(withObjectValues: items)
        }
        if box.stringValue != text { box.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, NSComboBoxDelegate {
        var parent: ComboBox
        private var committed: String  // the last value sent to onCommit

        init(_ parent: ComboBox) {
            self.parent = parent
            committed = parent.text
        }

        func controlTextDidChange(_ note: Notification) {
            if let box = note.object as? NSComboBox { parent.text = box.stringValue }
        }

        // The text of the box changes only after this call, so take the value from the list.
        func comboBoxSelectionDidChange(_ note: Notification) {
            if let value = selected(note) { parent.text = value }
        }

        // A click on a value closes the list. Opening and closing the list again sends nothing.
        func comboBoxWillDismiss(_ note: Notification) {
            if let value = selected(note), value != committed { commit(value) }
        }

        @objc func returnPressed(_ sender: NSComboBox) { commit(sender.stringValue) }

        private func selected(_ note: Notification) -> String? {
            guard let box = note.object as? NSComboBox, box.indexOfSelectedItem >= 0 else { return nil }
            return box.itemObjectValue(at: box.indexOfSelectedItem) as? String
        }

        private func commit(_ value: String) {
            parent.text = value
            committed = value
            parent.onCommit()
        }
    }
}
