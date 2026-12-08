// ItemView.swift

import SwiftUI

// MARK: - Einzelnes Item

struct ItemView: View {
    var model: CanvasModel
    let id: UUID

    @State private var resizeStart: (size: CGSize, center: CGPoint)?
    @FocusState private var textFocused: Bool

    var body: some View {
        if let i = model.index(of: id) {
            let item = model.items[i]
            let selected = model.selection.contains(id)
            let editing = model.editingID == id

            content(for: item, editing: editing)
                .frame(width: item.size.width, height: item.size.height)
                .overlay {
                    if selected {
                        Rectangle()
                            .stroke(Color.accentColor, lineWidth: 2 / model.zoom)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if selected && model.selection.count == 1 && !editing {
                        resizeHandle(for: item)
                    }
                }
                .gesture(moveGesture)
                .simultaneousGesture(
                    TapGesture(count: 2).onEnded {
                        if model.effectiveTool == .select, case .text = item.content {
                            model.editingID = id
                        }
                    }
                )
                .contextMenu {
                    Button("In den Vordergrund") { model.select(id); model.bringToFront() }
                    Button("Eine Ebene nach vorne") { model.select(id); model.bringForward() }
                    Button("Eine Ebene nach hinten") { model.select(id); model.sendBackward() }
                    Button("In den Hintergrund") { model.select(id); model.sendToBack() }
                    Divider()
                    Button("Gruppieren") { model.groupSelection() }
                    Button("Gruppierung aufheben") { model.select(id); model.ungroupSelection() }
                    Divider()
                    Button("Löschen", role: .destructive) { model.select(id); model.deleteSelection() }
                }
                .position(item.center)   // NACH den Gesten, sonst fängt das Item alle Klicks ab
        }
    }

    // MARK: Inhalt

    @ViewBuilder
    private func content(for item: CanvasItem, editing: Bool) -> some View {
        switch item.content {
        case .image(let image):
            Image(nsImage: image).resizable()

        case .text(let text):
            Group {
                if editing {
                    // TextEditor: Enter = Zeilenumbruch. Esc oder Klick daneben beendet das Bearbeiten.
                    TextEditor(text: textBinding)
                        .scrollContentBackground(.hidden)
                        .focused($textFocused)
                        .onAppear { DispatchQueue.main.async { textFocused = true } }
                        .onChange(of: textFocused) { _, focused in
                            if !focused { model.endEditing() }
                        }
                        .onExitCommand { model.endEditing() }
                } else {
                    Text(text.isEmpty ? " " : text)
                }
            }
            .font(.system(size: 24))
            .foregroundStyle(Color.black)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)

        case .shape(let kind, let look):
            ShapeView(kind: kind, look: look)

        case .line(let data, let look):
            // Dünne Linien bekommen eine größere Klickfläche
            LineView(data: data, look: look)
                .contentShape(Rectangle().inset(by: -10))
        }
    }

    private var textBinding: Binding<String> {
        Binding(
            get: {
                if let i = model.index(of: id), case .text(let s) = model.items[i].content { return s }
                return ""
            },
            set: { new in
                if let i = model.index(of: id) { model.items[i].content = .text(new) }
            }
        )
    }

    // MARK: Gesten

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("viewport"))
            .onChanged { value in
                guard model.editingID != id, model.effectiveTool == .select else { return }
                if !model.isMoving {
                    model.beginMove(clicked: id, extend: NSEvent.modifierFlags.contains(.shift))
                }
                model.updateMove(screenTranslation: value.translation)
            }
            .onEnded { _ in model.endMove(clicked: id) }
    }

    /// Bilder behalten ihr Seitenverhältnis, alles andere lässt sich frei aufziehen.
    private func resizeHandle(for item: CanvasItem) -> some View {
        let isImage: Bool = { if case .image = item.content { return true } else { return false } }()

        return Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
            .frame(width: 14, height: 14)
            .scaleEffect(1 / model.zoom)   // bleibt auf dem Bildschirm immer gleich groß
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("viewport"))
                    .onChanged { value in
                        guard let i = model.index(of: id) else { return }
                        if resizeStart == nil {
                            resizeStart = (model.items[i].size, model.items[i].center)
                        }
                        guard let start = resizeStart else { return }

                        // Obere linke Ecke bleibt fix
                        let topLeft = CGPoint(x: start.center.x - start.size.width / 2,
                                              y: start.center.y - start.size.height / 2)
                        let grid = CanvasModel.gridStep(zoom: model.zoom)
                        let snap = model.snapToGrid && !NSEvent.modifierFlags.contains(.command)

                        var w = max(40, start.size.width + value.translation.width / model.zoom)
                        if snap { w = max(grid, ((topLeft.x + w) / grid).rounded() * grid - topLeft.x) }

                        var h: CGFloat
                        if isImage {
                            h = w * start.size.height / start.size.width
                        } else {
                            h = max(30, start.size.height + value.translation.height / model.zoom)
                            if snap { h = max(grid, ((topLeft.y + h) / grid).rounded() * grid - topLeft.y) }
                        }

                        model.items[i].size = CGSize(width: w, height: h)
                        model.items[i].center = CGPoint(x: topLeft.x + w / 2, y: topLeft.y + h / 2)
                    }
                    .onEnded { _ in resizeStart = nil }
            )
    }
}
