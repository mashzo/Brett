// SelectionBars.swift
// Align bar shown above the selection (2 or more items).
// The style settings live in the Properties panel (PropertiesPanel.swift).

import SwiftUI

// MARK: - Ausrichten-Leiste (ab 2 gewählten Elementen)

struct AlignBar: View {
    var model: CanvasModel

    var body: some View {
        HStack(spacing: 4) {
            button("align.horizontal.left", "Align Left") { model.align(.left) }
            button("align.horizontal.center", "Center Horizontally") { model.align(.centerX) }
            button("align.horizontal.right", "Align Right") { model.align(.right) }
            Divider().frame(height: 16)
            button("align.vertical.top", "Align Top") { model.align(.top) }
            button("align.vertical.center", "Center Vertically") { model.align(.centerY) }
            button("align.vertical.bottom", "Align Bottom") { model.align(.bottom) }
            Divider().frame(height: 16)
            button("distribute.horizontal.center", "Distribute Horizontally (3 or more)") { model.distribute(horizontal: true) }
            button("distribute.vertical.center", "Distribute Vertically (3 or more)") { model.distribute(horizontal: false) }
            Divider().frame(height: 16)
            button("square.on.square", "Group (⌘G)") { model.groupSelection() }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
    }

    private func button(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 22, height: 22)
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}
