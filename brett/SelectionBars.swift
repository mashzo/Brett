// SelectionBars.swift
// Align bar and style bar shown above the selection.

import SwiftUI

// MARK: - Ausrichten-Leiste (ab 2 gewählten Elementen)

struct AlignBar: View {
    var model: CanvasModel

    var body: some View {
        HStack(spacing: 4) {
            button("align.horizontal.left", "Links ausrichten") { model.align(.left) }
            button("align.horizontal.center", "Horizontal zentrieren") { model.align(.centerX) }
            button("align.horizontal.right", "Rechts ausrichten") { model.align(.right) }
            Divider().frame(height: 16)
            button("align.vertical.top", "Oben ausrichten") { model.align(.top) }
            button("align.vertical.center", "Vertikal zentrieren") { model.align(.centerY) }
            button("align.vertical.bottom", "Unten ausrichten") { model.align(.bottom) }
            Divider().frame(height: 16)
            button("distribute.horizontal.center", "Horizontal verteilen (ab 3)") { model.distribute(horizontal: true) }
            button("distribute.vertical.center", "Vertikal verteilen (ab 3)") { model.distribute(horizontal: false) }
            Divider().frame(height: 16)
            button("square.on.square", "Gruppieren (⌘G)") { model.groupSelection() }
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

// MARK: - Stil-Leiste (Linie, Pfeil, Form)

struct StyleBar: View {
    var model: CanvasModel
    let id: UUID

    var body: some View {
        if let item = model.item(id), let look = item.appearance {
            let isShape: Bool = { if case .shape = item.content { return true } else { return false } }()

            HStack(spacing: 10) {
                if isShape {
                    Text("Füllung").font(.caption)
                    ColorPicker("Füllung",
                                selection: Binding(get: { look.fill },
                                                   set: { c in model.updateAppearance(id) { $0.fill = c } }),
                                supportsOpacity: true)
                        .labelsHidden()
                }

                Text("Kontur").font(.caption)
                ColorPicker("Kontur",
                            selection: Binding(get: { look.stroke },
                                               set: { c in model.updateAppearance(id) { $0.stroke = c } }),
                            supportsOpacity: true)
                    .labelsHidden()

                Stepper(value: Binding(get: { look.lineWidth },
                                       set: { w in model.updateAppearance(id) { $0.lineWidth = w } }),
                        in: 0...40) {
                    Text("\(Int(look.lineWidth)) pt").font(.caption.monospacedDigit())
                }

                if case .line(let data, _) = item.content {
                    Toggle("Pfeilspitze", isOn: Binding(get: { data.arrow },
                                                        set: { model.setArrow(id, $0) }))
                        .toggleStyle(.checkbox)
                        .font(.caption)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        }
    }
}
