// CanvasCommands.swift

import SwiftUI

// MARK: - Menü-Befehle (in der App-Datei eingehängt)

struct CanvasCommands: Commands {
    let model: CanvasModel

    var body: some Commands {
        // Our own Undo/Redo: the board has its own history (CanvasModel.undoManager).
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

        CommandMenu("Anordnen") {
            Button("In den Vordergrund") { model.bringToFront() }
                .keyboardShortcut("]", modifiers: [.command, .option])
            Button("Eine Ebene nach vorne") { model.bringForward() }
                .keyboardShortcut("]", modifiers: .command)
            Button("Eine Ebene nach hinten") { model.sendBackward() }
                .keyboardShortcut("[", modifiers: .command)
            Button("In den Hintergrund") { model.sendToBack() }
                .keyboardShortcut("[", modifiers: [.command, .option])
            Divider()
            Button("Gruppieren") { model.groupSelection() }
                .keyboardShortcut("g", modifiers: .command)
            Button("Gruppierung aufheben") { model.ungroupSelection() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Divider()
            Menu("Ausrichten") {
                Button("Links") { model.align(.left) }
                Button("Horizontal zentrieren") { model.align(.centerX) }
                Button("Rechts") { model.align(.right) }
                Divider()
                Button("Oben") { model.align(.top) }
                Button("Vertikal zentrieren") { model.align(.centerY) }
                Button("Unten") { model.align(.bottom) }
            }
            Button("Horizontal verteilen") { model.distribute(horizontal: true) }
            Button("Vertikal verteilen") { model.distribute(horizontal: false) }
        }

        CommandGroup(after: .sidebar) {
            Button("Ebenen ein-/ausblenden") { model.showLayers.toggle() }
                .keyboardShortcut("l", modifiers: [.command, .option])
            Button("Am Raster einrasten ein/aus") { model.snapToGrid.toggle() }
                .keyboardShortcut("'", modifiers: .command)
        }
    }

    /// True while the cursor is in a text field (e.g. editing a text item).
    private var isTextFieldActive: Bool {
        NSApp.keyWindow?.firstResponder is NSTextView
    }
}
