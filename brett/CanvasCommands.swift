// CanvasCommands.swift

import SwiftUI

// MARK: - Menü-Befehle (in der App-Datei eingehängt)

struct CanvasCommands: Commands {
    let model: CanvasModel

    var body: some Commands {
        // Our own Undo/Redo: the board has its own history (CanvasModel.history).
        // While a text field is being edited, ⌘Z goes to the text field as usual.
        CommandGroup(replacing: .undoRedo) {
            Button(model.editingID != nil ? String(localized: "Undo") : model.undoMenuTitle) {
                if isTextFieldActive { NSApp.sendAction(Selector(("undo:")), to: nil, from: nil) }
                else { model.undo() }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(model.editingID == nil && !model.canUndo)

            Button(model.editingID != nil ? String(localized: "Redo") : model.redoMenuTitle) {
                if isTextFieldActive { NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) }
                else { model.redo() }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(model.editingID == nil && !model.canRedo)
        }

        CommandMenu("Arrange") {
            Button("Bring to Front") { model.bringToFront() }
                .keyboardShortcut("]", modifiers: [.command, .option])
            Button("Bring Forward") { model.bringForward() }
                .keyboardShortcut("]", modifiers: .command)
            Button("Send Backward") { model.sendBackward() }
                .keyboardShortcut("[", modifiers: .command)
            Button("Send to Back") { model.sendToBack() }
                .keyboardShortcut("[", modifiers: [.command, .option])
            Divider()
            Button("Group") { model.groupSelection() }
                .keyboardShortcut("g", modifiers: .command)
            Button("Ungroup") { model.ungroupSelection() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Divider()
            Menu("Align") {
                Button("Left") { model.align(.left) }
                Button("Center Horizontally") { model.align(.centerX) }
                Button("Right") { model.align(.right) }
                Divider()
                Button("Top") { model.align(.top) }
                Button("Center Vertically") { model.align(.centerY) }
                Button("Bottom") { model.align(.bottom) }
            }
            Button("Distribute Horizontally") { model.distribute(horizontal: true) }
            Button("Distribute Vertically") { model.distribute(horizontal: false) }
        }

        CommandGroup(after: .sidebar) {
            Button("Show/Hide Properties") { model.propertiesExpanded.toggle() }
                .keyboardShortcut("i", modifiers: .command)
            Button("Show/Hide Layers") { model.layersExpanded.toggle() }
                .keyboardShortcut("l", modifiers: .command)
            Button("Show/Hide History") { model.historyExpanded.toggle() }
                .keyboardShortcut("y", modifiers: .command)
            Button("Snap to Grid On/Off") { model.snapToGrid.toggle() }
                .keyboardShortcut("'", modifiers: .command)
        }
    }

    /// True while the cursor is in a text field (e.g. editing a text item).
    private var isTextFieldActive: Bool {
        NSApp.keyWindow?.firstResponder is NSTextView
    }
}
