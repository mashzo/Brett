// ToolPalette.swift

import SwiftUI

// MARK: - Werkzeugleiste

struct ToolPalette: View {
    var model: CanvasModel
    var onNewImage: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            toolButton(.select, "cursorarrow", "Select (V)")
            toolButton(.pan, "hand.raised", "Hand (H) – or hold Space")

            Divider().frame(width: 22)

            Menu {
                Button { onNewImage() } label: { Label("New Image …", systemImage: "photo") }
                Button { model.addText(atViewport: model.viewportCenter) } label: {
                    Label("New Text", systemImage: "textformat")
                }
            } label: {
                Image(systemName: "plus.square.on.square")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Add New")

            Divider().frame(width: 22)

            // Linie / Pfeil: Klick auf das Symbol = zuletzt gewähltes Werkzeug, Pfeil daneben = Auswahl
            Menu {
                Button { model.setTool(.line) } label: { Label("Line (L)", systemImage: "line.diagonal") }
                Button { model.setTool(.arrow) } label: { Label("Arrow (A)", systemImage: "arrow.up.right") }
            } label: {
                Image(systemName: model.lastLineTool == .arrow ? "arrow.up.right" : "line.diagonal")
            } primaryAction: {
                model.setTool(model.lastLineTool)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .background(highlight(model.tool == .line || model.tool == .arrow))
            .help("Line and Arrow")

            // Formen
            Menu {
                ForEach([ShapeKind.rectangle, .roundedRectangle, .ellipse, .triangle], id: \.title) { kind in
                    Button { model.setTool(kind.tool) } label: { Label(kind.title, systemImage: kind.symbol) }
                }
            } label: {
                Image(systemName: (model.lastShapeTool.shapeKind ?? .rectangle).symbol)
            } primaryAction: {
                model.setTool(model.lastShapeTool)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .background(highlight(model.tool.shapeKind != nil))
            .help("Shapes (R = Rectangle, O = Ellipse)")
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
    }

    private func highlight(_ active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 6).fill(active ? Color.accentColor.opacity(0.25) : Color.clear)
    }

    private func toolButton(_ tool: Tool, _ symbol: String, _ help: String) -> some View {
        Button { model.setTool(tool) } label: {
            Image(systemName: symbol).frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .background(highlight(model.effectiveTool == tool))
        .help(help)
    }
}
