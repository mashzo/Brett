// Sidebar.swift
// A panel on the right side of the window (Layers, History, later Properties).
// - Expanded: header with the title (click = collapse), the content, and a left edge
//   that can be dragged to resize. The width is remembered across launches (UI state).
// - Collapsed: a narrow tab with the vertical title (click = expand).
// The change between both is animated by the caller (see CanvasView).

import SwiftUI
import AppKit

struct SidebarPanel<Content: View>: View {
    static var minWidth: CGFloat { 200 }
    static var maxWidth: CGFloat { 500 }
    static var defaultWidth: CGFloat { 250 }
    static var tabWidth: CGFloat { 26 }

    let title: String
    let count: Int?
    /// Shown in the tooltips, e.g. "⌘Y".
    let shortcut: String
    @Binding var isExpanded: Bool

    @AppStorage private var width: Double
    @State private var dragStartWidth: Double?
    @State private var cursorPushed = false
    private let content: Content

    /// `widthKey` must be unique per panel, so each one remembers its own width.
    init(title: String, count: Int? = nil, shortcut: String, isExpanded: Binding<Bool>,
         widthKey: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.shortcut = shortcut
        _isExpanded = isExpanded
        _width = AppStorage(wrappedValue: Double(Self.defaultWidth), widthKey)
        self.content = content()
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isExpanded {
                // Fixed inner width: while the panel animates open/closed, the content
                // keeps its layout and is only revealed/cut off, instead of re-flowing.
                expanded
                    .frame(width: clamped(width))
                    .transition(.opacity)
            } else {
                collapsedTab
                    .transition(.opacity)
            }
        }
        .frame(width: isExpanded ? clamped(width) : Self.tabWidth, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .leading) {
            if isExpanded { resizeHandle } else { divider }
        }
    }

    // MARK: Expanded

    private var expanded: some View {
        VStack(spacing: 0) {
            HStack {
                Button { isExpanded = false } label: {
                    Text(title).font(.headline)
                }
                .buttonStyle(.plain)
                .help("Collapse \(title) (\(shortcut))")
                Spacer()
                if let count {
                    Text("\(count)").foregroundStyle(.secondary)
                }
            }
            .padding(10)
            Divider()
            content
        }
    }

    // MARK: Collapsed

    /// Only the name, rotated, at the top where the expanded title sits.
    private var collapsedTab: some View {
        Button { isExpanded = true } label: {
            VerticalText(title)
                .font(.headline)
                .padding(.vertical, 10)
                .frame(width: Self.tabWidth)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show \(title) (\(shortcut))")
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
