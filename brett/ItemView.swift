// ItemView.swift

import SwiftUI

// MARK: - Einzelnes Item

struct ItemView: View {
    var model: CanvasModel
    let id: UUID

    @FocusState private var textFocused: Bool

    // A drag can be cancelled by the system (e.g. when a double-click wins), and then
    // `onEnded` never runs. @GestureState always falls back to false when the gesture ends
    // for any reason, so watching it lets us finish the move/resize in every case.
    @GestureState private var moveActive = false
    @GestureState private var resizeActive = false
    @State private var moveBegun = false
    @State private var resizeBegun = false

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
                            model.beginEditing(id)
                        }
                    }
                )
                .contextMenu {
                    Button("Bring to Front") { model.select(id); model.bringToFront() }
                    Button("Bring Forward") { model.select(id); model.bringForward() }
                    Button("Send Backward") { model.select(id); model.sendBackward() }
                    Button("Send to Back") { model.select(id); model.sendToBack() }
                    Divider()
                    Button("Group") { model.groupSelection() }
                    Button("Ungroup") { model.select(id); model.ungroupSelection() }
                    Divider()
                    Button("Delete", role: .destructive) { model.select(id); model.deleteSelection() }
                }
                .onChange(of: moveActive) { _, active in if !active { finishMove() } }
                .onChange(of: resizeActive) { _, active in if !active { finishResize() } }
                .position(item.center)   // AFTER the gestures, otherwise the item swallows all clicks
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
            set: { new in model.setText(new, for: id) }
        )
    }

    // MARK: Gesten

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("viewport"))
            .updating($moveActive) { _, active, _ in active = true }
            .onChanged { value in
                guard model.editingID != id, model.effectiveTool == .select else { return }
                if !moveBegun {
                    moveBegun = true
                    model.beginMove(clicked: id, extend: NSEvent.modifierFlags.contains(.shift))
                }
                model.updateMove(screenTranslation: value.translation)
            }
            .onEnded { _ in finishMove() }
    }

    /// Called on a normal end and on a cancelled drag; only the first call does something.
    private func finishMove() {
        guard moveBegun else { return }
        moveBegun = false
        model.endMove(clicked: id)
    }

    private func finishResize() {
        guard resizeBegun else { return }
        resizeBegun = false
        model.endResize()
    }

    private func resizeHandle(for item: CanvasItem) -> some View {
        Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
            .frame(width: 14, height: 14)
            .scaleEffect(1 / model.zoom)   // bleibt auf dem Bildschirm immer gleich groß
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("viewport"))
                    .updating($resizeActive) { _, active, _ in active = true }
                    .onChanged { value in
                        if !resizeBegun {
                            resizeBegun = true
                            model.beginResize(id)
                        }
                        model.updateResize(screenTranslation: value.translation)
                    }
                    .onEnded { _ in finishResize() }
            )
    }
}
