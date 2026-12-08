// CanvasCommands.swift

import SwiftUI

// MARK: - Menü-Befehle (in der App-Datei eingehängt)

struct CanvasCommands: Commands {
    let model: CanvasModel

    var body: some Commands {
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
}
