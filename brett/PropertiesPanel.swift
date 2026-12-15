// PropertiesPanel.swift
// Properties of the selection, in sections from top to bottom:
//   name of the selection · Transform (position, size) · Appearance (color, stroke) · Align.
// With several items selected, a change applies to all of them as one undo step;
// values that differ show "Mixed". Header and collapsing come from `SidebarPanel`.
// Planned: Character and Paragraph sections for text (see CLAUDE.md, planned work 2).

import SwiftUI

struct PropertiesPanel: View {
    var model: CanvasModel

    var body: some View {
        // Selected items in layer order (back to front).
        let selected = model.items.filter { model.selection.contains($0.id) }

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if selected.isEmpty {
                    Text("No selection")
                        .foregroundStyle(.secondary)
                        .padding(10)
                } else {
                    nameSection(selected)
                    transformSection(selected)
                    appearanceSection(selected)
                    alignSection(count: selected.count)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Name

    /// Name (or number of items) on top, the type below.
    @ViewBuilder
    private func nameSection(_ selected: [CanvasItem]) -> some View {
        let title = selected.count == 1 ? (selected.first?.displayName ?? "")
                                         : String(localized: "\(selected.count) Items")
        let subtitle = Self.typeSummary(selected)

        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)
                .overlay(HoverToolTip(text: title))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .overlay(HoverToolTip(text: subtitle))
        }
        .padding(10)
    }

    // MARK: Transform (position and size)

    @ViewBuilder
    private func transformSection(_ selected: [CanvasItem]) -> some View {
        let ids = Set(selected.map(\.id))
        let frames = selected.map(\.frame)

        sectionTitle("Transform")
        HStack(spacing: 10) {
            labeledField("X", Self.common(frames.map(\.minX))) { model.setFrame(ids, x: $0) }
            labeledField("Y", Self.common(frames.map(\.minY))) { model.setFrame(ids, y: $0) }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        HStack(spacing: 10) {
            labeledField("W", Self.common(frames.map(\.width))) { model.setFrame(ids, width: $0) }
            labeledField("H", Self.common(frames.map(\.height))) { model.setFrame(ids, height: $0) }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    // MARK: Appearance (color, stroke)

    @ViewBuilder
    private func appearanceSection(_ selected: [CanvasItem]) -> some View {
        let styled = selected.filter { $0.appearance != nil }
        let shapes = styled.filter { if case .shape = $0.content { return true } else { return false } }
        let lines = styled.compactMap { item -> (id: UUID, arrow: Bool)? in
            if case .line(let data, _) = item.content { return (item.id, data.arrow) }
            return nil
        }

        if let first = styled.first?.appearance {
            let looks = styled.compactMap(\.appearance)
            let styledIDs = Set(styled.map(\.id))

            sectionTitle("Appearance")

            if let firstShape = shapes.first?.appearance {
                let fills = shapes.compactMap(\.appearance).map(\.fill)
                row("Fill", mixed: Self.common(fills) == nil) {
                    colorWell(firstShape.fill) { c in
                        model.updateAppearance(Set(shapes.map(\.id))) { $0.fill = c }
                    }
                }
            }

            row("Stroke", mixed: Self.common(looks.map(\.stroke)) == nil) {
                colorWell(first.stroke) { c in
                    model.updateAppearance(styledIDs) { $0.stroke = c }
                }
            }

            row("Stroke Width") {
                HStack(spacing: 4) {
                    numberField(Self.common(looks.map(\.lineWidth)), range: 0...40) { w in
                        model.updateAppearance(styledIDs) { $0.lineWidth = w }
                    }
                    .frame(width: 48)
                    Text("pt").foregroundStyle(.secondary)
                    Stepper("Stroke Width",
                            value: Binding(get: { Double(first.lineWidth) },
                                           set: { w in model.updateAppearance(styledIDs) { $0.lineWidth = CGFloat(w) } }),
                            in: 0...40)
                        .labelsHidden()
                }
            }

            if !lines.isEmpty {
                let arrows = lines.map(\.arrow)
                row("Arrowhead", mixed: Self.common(arrows) == nil) {
                    Toggle("Arrowhead", isOn: Binding(
                        get: { arrows.allSatisfy { $0 } },
                        set: { model.setArrow(Set(lines.map(\.id)), $0) }))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                }
            }
        }
    }

    // MARK: Align (same actions as the align bar above the canvas)

    @ViewBuilder
    private func alignSection(count: Int) -> some View {
        let canAlign = count >= 2
        let canDistribute = count >= 3

        sectionTitle("Align")
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                alignButton("Left", help: "Align Left") { model.align(.left) }
                alignButton("Center", help: "Center Horizontally") { model.align(.centerX) }
                alignButton("Right", help: "Align Right") { model.align(.right) }
            }
            .disabled(!canAlign)
            HStack(spacing: 6) {
                alignButton("Top", help: "Align Top") { model.align(.top) }
                alignButton("Middle", help: "Center Vertically") { model.align(.centerY) }
                alignButton("Bottom", help: "Align Bottom") { model.align(.bottom) }
            }
            .disabled(!canAlign)
            HStack(spacing: 6) {
                alignButton("Distribute H", help: "Distribute Horizontally (3 or more)") { model.distribute(horizontal: true) }
                alignButton("Distribute V", help: "Distribute Vertically (3 or more)") { model.distribute(horizontal: false) }
            }
            .disabled(!canDistribute)
            if !canAlign {
                Text("Select 2 or more items")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private func alignButton(_ title: LocalizedStringKey, help: LocalizedStringKey,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
        .controlSize(.small)
        .help(help)
    }

    // MARK: Controls

    /// A plain color swatch; a click opens the macOS color panel.
    private func colorWell(_ color: Color, set: @escaping (Color) -> Void) -> some View {
        ColorPicker("", selection: Binding(get: { color }, set: set), supportsOpacity: true)
            .labelsHidden()
    }

    /// Number field; commits on Enter or when leaving the field.
    /// `value == nil` (the selected items differ) shows an empty field with "Mixed".
    private func numberField(_ value: CGFloat?, range: ClosedRange<Double>? = nil,
                             set: @escaping (CGFloat) -> Void) -> some View {
        TextField("Value",
                  value: Binding<Double?>(
                    get: { value.map { Double($0) } },
                    set: { new in
                        guard var v = new else { return }
                        if let range { v = min(max(v, range.lowerBound), range.upperBound) }
                        set(CGFloat(v))
                    }),
                  format: .number.precision(.fractionLength(0...1)).grouping(.never),
                  prompt: Text("Mixed"))
            .labelsHidden()
            .multilineTextAlignment(.trailing)
    }

    /// Short label in front of a number field, e.g. "X [ 120 ]".
    private func labeledField(_ label: String, _ value: CGFloat?,
                              set: @escaping (CGFloat) -> Void) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(.secondary).frame(width: 14, alignment: .leading)
            numberField(value, set: set)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Layout helpers

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 6)
        }
    }

    /// One setting: label on the left, control on the right.
    /// `mixed` adds a grey "Mixed" note when the selected items differ.
    private func row<Control: View>(_ label: LocalizedStringKey, mixed: Bool = false,
                                    @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .lineLimit(1)
            Spacer(minLength: 4)
            if mixed {
                Text("Mixed").font(.caption).foregroundStyle(.secondary)
            }
            control()
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 28)
    }

    // MARK: Values

    /// The shared value, or nil if the items differ ("Mixed").
    private static func common<T: Equatable>(_ values: [T]) -> T? {
        guard let first = values.first, values.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    /// Each type once, in layer order, e.g. "Rectangle, Image".
    private static func typeSummary(_ items: [CanvasItem]) -> String {
        var types: [String] = []
        for item in items where !types.contains(typeName(item)) { types.append(typeName(item)) }
        return types.joined(separator: ", ")
    }

    static func typeName(_ item: CanvasItem) -> String {
        switch item.content {
        case .image: return String(localized: "Image")
        case .text: return String(localized: "Text")
        case .shape(let kind, _): return kind.title
        case .line(let data, _): return data.arrow ? String(localized: "Arrow") : String(localized: "Line")
        }
    }
}
