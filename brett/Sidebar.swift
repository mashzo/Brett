// Sidebar.swift
// The panels on the right side of the window (Properties, History, Layers).
// - Expanded: header with the title (click = collapse), the content, and a left edge
//   that can be dragged to resize. The width is remembered across launches (UI state).
// - Collapsed: a folder-like tab with the vertical title (click = expand), see PanelTab.
// The change between both is animated by the caller (see CanvasView).

import SwiftUI
import AppKit

/// The panels of the right-hand sidebar. All are equal; their order can be changed.
enum PanelID: String, CaseIterable {
    case properties, history, layers
}

/// Order of the panels, left to right. Stored as text ("properties,history,layers")
/// in UserDefaults; it is UI state, not part of the board.
enum PanelOrder {
    static let standard: [PanelID] = [.properties, .history, .layers]

    /// Unknown names are ignored; panels missing from the text are added in standard order,
    /// so a panel added in a later version always shows up.
    static func decode(_ text: String) -> [PanelID] {
        var result: [PanelID] = []
        for part in text.split(separator: ",") {
            if let id = PanelID(rawValue: String(part)), !result.contains(id) { result.append(id) }
        }
        for id in standard where !result.contains(id) { result.append(id) }
        return result
    }

    static func encode(_ order: [PanelID]) -> String {
        order.map(\.rawValue).joined(separator: ",")
    }

    /// Moves a panel one place to the left (-1) or right (+1). Unchanged at the edges.
    static func moving(_ id: PanelID, by offset: Int, in order: [PanelID]) -> [PanelID] {
        guard let i = order.firstIndex(of: id) else { return order }
        let j = i + offset
        guard order.indices.contains(j) else { return order }
        var result = order
        result.swapAt(i, j)
        return result
    }
}

/// Right-click menu on a panel's title or tab: change the panel order.
struct PanelArrangeActions {
    var moveLeft: (() -> Void)?      // nil = already first
    var moveRight: (() -> Void)?     // nil = already last
    var reset: () -> Void
}

/// Right-click menu for a panel's title or tab.
struct PanelArrangeMenu: View {
    let arrange: PanelArrangeActions?

    var body: some View {
        if let arrange {
            Button("Move Left") { arrange.moveLeft?() }
                .disabled(arrange.moveLeft == nil)
            Button("Move Right") { arrange.moveRight?() }
                .disabled(arrange.moveRight == nil)
            Divider()
            Button("Reset Panel Order") { arrange.reset() }
        }
    }
}

/// A collapsed panel: a tab with the vertical name, rounded on the canvas side, like the
/// tab of a file folder. All collapsed panels share one column at the window's right edge,
/// stacked top to bottom in panel order (see CanvasView).
struct PanelTab: View {
    static var width: CGFloat { 26 }

    let title: String
    let shortcut: String
    let arrange: PanelArrangeActions?
    let open: () -> Void

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7)
        Button(action: open) {
            VerticalText(title)
                .font(.headline)
                .padding(.vertical, 12)
                .frame(width: Self.width)
                .background(shape.fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(shape.stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help("Show \(title) (\(shortcut))")
        .contextMenu { PanelArrangeMenu(arrange: arrange) }
    }
}

/// An open panel: header with the title (click = collapse), the content, and a left edge
/// that can be dragged to resize. The width is remembered across launches (UI state).
struct SidebarPanel<Content: View>: View {
    static var minWidth: CGFloat { 150 }
    static var maxWidth: CGFloat { 500 }
    static var defaultWidth: CGFloat { 250 }

    let title: String
    let count: Int?
    /// Shown in the tooltips, e.g. "⌘Y".
    let shortcut: String
    @Binding var isExpanded: Bool
    let arrange: PanelArrangeActions?

    @AppStorage private var width: Double
    @State private var dragStartWidth: Double?
    @State private var cursorPushed = false
    private let content: Content

    /// `widthKey` must be unique per panel, so each one remembers its own width.
    init(title: String, count: Int? = nil, shortcut: String, isExpanded: Binding<Bool>,
         widthKey: String, arrange: PanelArrangeActions? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.shortcut = shortcut
        _isExpanded = isExpanded
        self.arrange = arrange
        _width = AppStorage(wrappedValue: Double(Self.defaultWidth), widthKey)
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { isExpanded = false } label: {
                    Text(title).font(.headline)
                }
                .buttonStyle(.plain)
                .help("Collapse \(title) (\(shortcut))")
                .contextMenu { PanelArrangeMenu(arrange: arrange) }
                Spacer()
                if let count {
                    Text("\(count)").foregroundStyle(.secondary)
                }
            }
            .padding(10)
            Divider()
            content
        }
        .frame(width: clamped(width))
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .leading) { resizeHandle }
    }

    // MARK: Resizing

    private var divider: some View {
        Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
    }

    /// Thin divider line with a wider invisible grab area (8 pt) along the left edge.
    private var resizeHandle: some View {
        Color.clear
            .frame(width: 8)
            .overlay(alignment: .leading) { divider }
            .contentShape(Rectangle())
            .onHover { inside in
                if inside && !cursorPushed {
                    NSCursor.resizeLeftRight.push()
                    cursorPushed = true
                } else if !inside && cursorPushed && dragStartWidth == nil {
                    NSCursor.pop()
                    cursorPushed = false
                }
            }
            // Global coordinates: the handle itself moves while dragging, so local ones would jitter.
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = dragStartWidth ?? width
                        dragStartWidth = start
                        width = Double(clamped(start - value.translation.width))   // dragging left = wider
                    }
                    .onEnded { _ in
                        dragStartWidth = nil
                        if cursorPushed {
                            NSCursor.pop()
                            cursorPushed = false
                        }
                    }
            )
    }

    private func clamped(_ w: Double) -> CGFloat {
        min(max(CGFloat(w), Self.minWidth), Self.maxWidth)
    }
}

/// Text rotated by 90° (reads top to bottom). Its layout size is swapped accordingly,
/// so it takes exactly the space it needs in a narrow vertical tab.
struct VerticalText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        RotatedLayout {
            Text(text)
                .fixedSize()
                .rotationEffect(.degrees(90))
        }
    }

    private struct RotatedLayout: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let size = subviews.first?.sizeThatFits(.unspecified) ?? .zero
            return CGSize(width: size.height, height: size.width)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY),
                                  anchor: .center, proposal: .unspecified)
        }
    }
}

/// Native macOS tooltip for any view (shows after hovering for a moment).
/// Used for one-line rows whose text may end in "…". The view lets all clicks through.
struct HoverToolTip: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSView {
        let view = PassThroughView()
        view.toolTip = text
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if nsView.toolTip != text { nsView.toolTip = text }
    }

    private final class PassThroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
