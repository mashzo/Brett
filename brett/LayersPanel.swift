// LayersPanel.swift

import SwiftUI
import Combine

// MARK: - Ebenen-Panel

private struct ScrollYKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Hält den NSScrollView hinter dem SwiftUI-ScrollView, damit wir beim Ziehen selbst scrollen können.
final class ScrollHolder {
    weak var scrollView: NSScrollView?
}

struct ScrollViewAccessor: NSViewRepresentable {
    let holder: ScrollHolder

    func makeNSView(context: Context) -> NSView {
        let view = AccessorView()
        view.holder = holder
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class AccessorView: NSView {
        var holder: ScrollHolder?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            holder?.scrollView = enclosingScrollView
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.holder?.scrollView = self.enclosingScrollView
            }
        }
    }
}

struct LayersPanel: View {
    var model: CanvasModel

    private let rowH: CGFloat = 36

    @State private var scrollY: CGFloat = 0
    @State private var draggingID: UUID?
    @State private var pointerY: CGFloat = 0      // Mausposition im sichtbaren Bereich der Liste
    @State private var grabOffset: CGFloat = 0    // where inside the row it was grabbed (0...rowH)
    @State private var scrollHolder = ScrollHolder()
    @State private var ticker = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        let rows = model.visibleRows()

        VStack(spacing: 0) {
            header
            Divider()

            ScrollView {
                ZStack(alignment: .topLeading) {
                    // Bewusst kein LazyVStack: die angefasste Zeile muss beim Scrollen am Leben bleiben.
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            rowView(row, index: index)
                        }
                    }

                    if let id = draggingID, rows.contains(where: { $0.id == id }) {
                        let slot = currentSlot(rowCount: rows.count)
                        if let target = model.dropTarget(dragging: id, slot: slot, rows: rows) {
                            Rectangle()
                                .fill(Color.accentColor)
                                .frame(height: 2)
                                .padding(.leading, indicatorIndent(target))
                                .offset(y: CGFloat(slot) * rowH - 1)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: ScrollYKey.self,
                                               value: -geo.frame(in: .named("layersViewport")).minY)
                    }
                )
                .background(ScrollViewAccessor(holder: scrollHolder))
            }
            .coordinateSpace(name: "layersViewport")
            .onPreferenceChange(ScrollYKey.self) { scrollY = $0 }
            // The floating row lives outside the scrolled content, in viewport coordinates.
            // Inside the content, .offset only moved its drawing, so SwiftUI could skip or clip it.
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    if let id = draggingID, let row = rows.first(where: { $0.id == id }) {
                        rowContent(row, selected: true)
                            .background(.regularMaterial)
                            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                            .offset(y: pointerY - grabOffset)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()   // like before: not drawn over the header when dragging past the edge
                .allowsHitTesting(false)
            }
        }
        .frame(width: 250)
        .background(Color(nsColor: .controlBackgroundColor))
        .onReceive(ticker) { _ in autoscrollTick() }
    }

    private var header: some View {
        HStack {
            Text("Ebenen").font(.headline)
            Spacer()
            Text("\(model.items.count)").foregroundStyle(.secondary)
            Button { model.showLayers = false } label: {
                Image(systemName: "chevron.right.2")
            }
            .buttonStyle(.plain)
            .help("Ebenen einklappen (⌥⌘L)")
        }
        .padding(10)
    }

    // MARK: Zeilen

    @ViewBuilder
    private func rowView(_ row: LayerRow, index: Int) -> some View {
        let dimmed = draggingID == row.id || (draggingID != nil && draggingID == row.groupID)

        rowContent(row, selected: isRowSelected(row))
            .opacity(dimmed ? 0.3 : 1)
            .onTapGesture { tapRow(row) }
            .gesture(dragGesture(row, index: index))
    }

    private func rowContent(_ row: LayerRow, selected: Bool) -> some View {
        HStack(spacing: 6) {
            if row.isGroup {
                Button {
                    model.groups[row.id]?.expanded.toggle()
                } label: {
                    Image(systemName: (model.groups[row.id]?.expanded ?? true) ? "chevron.down" : "chevron.right")
                        .frame(width: 14)
                }
                .buttonStyle(.plain)

                Image(systemName: "folder")
                    .frame(width: 28, height: 28)
                    .foregroundStyle(.secondary)
                Text(model.groups[row.id]?.name ?? "Gruppe").lineLimit(1)
                Spacer()
                Text("\(model.members(ofGroup: row.id).count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let item = model.item(row.id) {
                LayerThumbnail(item: item)
                Text(item.displayName).lineLimit(1)
                Spacer()
            } else {
                Spacer()
            }
        }
        .padding(.leading, row.groupID != nil ? 28 : 8)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity)
        .frame(height: rowH)
        .background(selected ? Color.accentColor.opacity(0.2) : Color.clear)
        .contentShape(Rectangle())
    }

    private func isRowSelected(_ row: LayerRow) -> Bool {
        if row.isGroup {
            let members = model.members(ofGroup: row.id)
            return !members.isEmpty && members.isSubset(of: model.selection)
        }
        return model.selection.contains(row.id)
    }

    private func tapRow(_ row: LayerRow) {
        model.endEditing()
        let ids: Set<UUID> = row.isGroup ? model.members(ofGroup: row.id) : [row.id]
        let flags = NSEvent.modifierFlags
        if flags.contains(.shift) || flags.contains(.command) {
            if ids.isSubset(of: model.selection) { model.selection.subtract(ids) }
            else { model.selection.formUnion(ids) }
        } else {
            model.selection = ids
        }
    }

    // MARK: Ziehen mit Autoscroll

    private func dragGesture(_ row: LayerRow, index: Int) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("layersViewport"))
            .onChanged { value in
                if draggingID == nil {
                    draggingID = row.id
                    grabOffset = value.startLocation.y + scrollOffset() - CGFloat(index) * rowH
                }
                pointerY = value.location.y
            }
            .onEnded { value in
                pointerY = value.location.y
                if let id = draggingID {
                    let count = model.visibleRows().count
                    model.moveLayer(id, toSlot: currentSlot(rowCount: count))
                }
                draggingID = nil
            }
    }

    /// Einfügeposition (vor Zeile k), abgeleitet aus der Mausposition inklusive Scrollstand.
    private func currentSlot(rowCount: Int) -> Int {
        let contentY = pointerY + scrollOffset()
        return min(max(Int((contentY / rowH).rounded()), 0), rowCount)
    }

    /// How far the list is scrolled down, read directly from the underlying NSScrollView.
    /// The scrollY preference can be stale after scrolling, so it is only a fallback.
    private func scrollOffset() -> CGFloat {
        guard let sv = scrollHolder.scrollView, let doc = sv.documentView else { return scrollY }
        let clip = sv.contentView.bounds
        return doc.isFlipped ? clip.origin.y : doc.frame.height - clip.maxY
    }

    private func indicatorIndent(_ target: DropTarget) -> CGFloat {
        if case .group = target { return 28 }
        return 8
    }

    /// Läuft 60-mal pro Sekunde. Nähert sich die Maus beim Ziehen dem oberen oder unteren Rand
    /// (oder verlässt die Liste dort), scrollt die Liste. Je weiter am Rand bzw. darüber hinaus, desto schneller.
    private func autoscrollTick() {
        guard draggingID != nil, let sv = scrollHolder.scrollView else { return }
        let viewportH = sv.contentView.bounds.height
        let zone: CGFloat = 48

        var speed: CGFloat = 0
        if pointerY < zone {
            speed = -(zone - pointerY)                 // negativ = nach oben, wächst über den Rand hinaus
        } else if pointerY > viewportH - zone {
            speed = pointerY - (viewportH - zone)
        }
        guard speed != 0 else { return }

        let delta = max(-60, min(60, speed * 0.25))    // Punkte pro Tick
        guard let doc = sv.documentView else { return }
        let clip = sv.contentView
        var y = clip.bounds.origin.y + (doc.isFlipped ? delta : -delta)
        y = min(max(0, y), max(0, doc.frame.height - clip.bounds.height))
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
        sv.reflectScrolledClipView(clip)
        scrollY = scrollOffset()   // state change redraws the drop line even if the mouse stands still
    }
}

struct LayerThumbnail: View {
    let item: CanvasItem

    var body: some View {
        switch item.content {
        case .image(let image):
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 3))
        case .text:
            icon("textformat")
        case .shape(let kind, _):
            icon(kind.symbol)
        case .line(let data, _):
            icon(data.arrow ? "arrow.up.right" : "line.diagonal")
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .frame(width: 28, height: 28)
            .foregroundStyle(.secondary)
    }
}
