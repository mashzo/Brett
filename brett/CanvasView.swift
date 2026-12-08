// CanvasView.swift  (Prototyp v3)
// Ziel: macOS 14+ (wegen @Observable)

import SwiftUI
import Combine
import UniformTypeIdentifiers

// MARK: - Datenmodell

enum Tool: Hashable {
    case select, pan
    case line, arrow
    case rectangle, roundedRectangle, ellipse, triangle

    var isDrawing: Bool {
        switch self {
        case .select, .pan: return false
        default: return true
        }
    }

    var shapeKind: ShapeKind? {
        switch self {
        case .rectangle: return .rectangle
        case .roundedRectangle: return .roundedRectangle
        case .ellipse: return .ellipse
        case .triangle: return .triangle
        default: return nil
        }
    }
}

enum ShapeKind {
    case rectangle, roundedRectangle, ellipse, triangle

    var title: String {
        switch self {
        case .rectangle: return "Rechteck"
        case .roundedRectangle: return "Abgerundetes Rechteck"
        case .ellipse: return "Ellipse"
        case .triangle: return "Dreieck"
        }
    }

    var symbol: String {
        switch self {
        case .rectangle: return "rectangle"
        case .roundedRectangle: return "app"
        case .ellipse: return "circle"
        case .triangle: return "triangle"
        }
    }

    var tool: Tool {
        switch self {
        case .rectangle: return .rectangle
        case .roundedRectangle: return .roundedRectangle
        case .ellipse: return .ellipse
        case .triangle: return .triangle
        }
    }
}

struct Appearance {
    var fill: Color = Color(white: 0.85)
    var stroke: Color = Color(white: 0.12)
    var lineWidth: CGFloat = 2
}

/// Eine Linie liegt in einem Rahmen. Start und Ende sind relativ zu diesem Rahmen (0...1),
/// dadurch lassen sich Linien wie alle anderen Items verschieben, skalieren und ausrichten.
struct LineData {
    var startUnit: CGPoint
    var endUnit: CGPoint
    var arrow: Bool
}

enum ItemContent {
    case image(NSImage)
    case text(String)
    case shape(ShapeKind, Appearance)
    case line(LineData, Appearance)
}

/// Ein Element auf der Canvas. Die Reihenfolge im Array = Ebenen-Reihenfolge
/// (letztes Element liegt ganz vorne).
struct CanvasItem: Identifiable {
    let id = UUID()
    var name: String
    var content: ItemContent
    var center: CGPoint      // Canvas-Koordinaten
    var size: CGSize
    var groupID: UUID? = nil

    var frame: CGRect {
        CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
               width: size.width, height: size.height)
    }

    var appearance: Appearance? {
        switch content {
        case .shape(_, let a): return a
        case .line(_, let a): return a
        default: return nil
        }
    }

    var displayName: String {
        switch content {
        case .image:
            return name
        case .text(let s):
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Text" : String(trimmed.prefix(28))
        case .shape(let kind, _):
            return kind.title
        case .line(let data, _):
            return data.arrow ? "Pfeil" : "Linie"
        }
    }
}

struct ItemGroup {
    var name: String
    var expanded: Bool = true
}

/// Hilfslinie beim Einrasten (in Canvas-Koordinaten)
struct Guide {
    var vertical: Bool       // true = senkrechte Linie bei x = position
    var position: CGFloat
    var from: CGFloat
    var to: CGFloat
}

enum AlignKind { case left, centerX, right, top, centerY, bottom }
enum LayerOp { case front, forward, backward, back }

/// Eintrag der Ebenen-Struktur (oberste Ebene): ein Item oder eine Gruppe mit Kindern.
/// Reihenfolge = Anzeigereihenfolge, also Index 0 = ganz vorne.
struct LayerEntry {
    var id: UUID
    var isGroup: Bool
    var children: [UUID]
}

/// Eine sichtbare Zeile im Ebenen-Panel.
struct LayerRow: Identifiable {
    let id: UUID
    let isGroup: Bool
    let groupID: UUID?       // gesetzt bei Kindern einer Gruppe
}

enum DropTarget {
    case top(before: UUID?)
    case group(UUID, before: UUID?)
}

// MARK: - Model

@Observable
final class CanvasModel {
    var items: [CanvasItem] = []
    var groups: [UUID: ItemGroup] = [:]
    var selection: Set<UUID> = []
    var editingID: UUID?
    var guides: [Guide] = []

    // Werkzeuge und Optionen
    var tool: Tool = .select
    var spaceDown = false
    var lastLineTool: Tool = .line
    var lastShapeTool: Tool = .rectangle
    var snapToGrid = false
    var showLayers = true

    // Kamera: bildschirmPunkt = canvasPunkt * zoom + offset
    var offset: CGPoint = .zero
    var zoom: CGFloat = 1

    var cursor: CGPoint = CGPoint(x: 300, y: 200)   // Maus im Viewport
    var cursorInCanvas = false
    var viewportSize = CGSize(width: 800, height: 600)
    var viewportCenter: CGPoint { CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2) }

    @ObservationIgnored private var moveOrigins: [UUID: CGPoint]?
    @ObservationIgnored private var moveMoved = false
    @ObservationIgnored private var groupCounter = 0
    var isMoving: Bool { moveOrigins != nil }

    var effectiveTool: Tool { spaceDown ? .pan : tool }

    func setTool(_ new: Tool) {
        endEditing()
        tool = new
        if new == .line || new == .arrow { lastLineTool = new }
        if new.shapeKind != nil { lastShapeTool = new }
    }

    // MARK: Koordinaten und Raster

    func canvasPoint(fromViewport p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - offset.x) / zoom, y: (p.y - offset.y) / zoom)
    }

    func applyZoom(by factor: CGFloat, around anchor: CGPoint) {
        let newZoom = min(max(zoom * factor, 0.05), 20)
        let c = canvasPoint(fromViewport: anchor)
        zoom = newZoom
        offset = CGPoint(x: anchor.x - c.x * newZoom, y: anchor.y - c.y * newZoom)
    }

    /// Rasterabstand in Canvas-Einheiten. Wird vom sichtbaren Raster UND vom Einrasten benutzt.
    static func gridStep(zoom: CGFloat) -> CGFloat {
        var step: CGFloat = 20
        while step * zoom < 18 { step *= 2 }
        while step * zoom > 36 { step /= 2 }
        return step
    }

    func index(of id: UUID) -> Int? {
        items.firstIndex { $0.id == id }
    }

    func item(_ id: UUID) -> CanvasItem? {
        items.first { $0.id == id }
    }

    // MARK: Hinzufügen

    func addImage(_ image: NSImage, name: String, atViewport p: CGPoint, extend: Bool = false) {
        let aspect = image.size.height / max(image.size.width, 1)
        let item = CanvasItem(name: name, content: .image(image),
                              center: canvasPoint(fromViewport: p),
                              size: CGSize(width: 300, height: 300 * aspect))
        items.append(item)
        if extend { selection.insert(item.id) } else { selection = [item.id] }
    }

    func addImage(from url: URL, atViewport p: CGPoint, extend: Bool = false) {
        guard let image = NSImage(contentsOf: url) else { return }
        addImage(image, name: url.lastPathComponent, atViewport: p, extend: extend)
    }

    /// Ohne Text: leeres Textfeld, direkt im Bearbeiten-Modus.
    func addText(_ text: String = "", atViewport p: CGPoint) {
        endEditing()
        let item = CanvasItem(name: "Text", content: .text(text),
                              center: canvasPoint(fromViewport: p),
                              size: CGSize(width: 280, height: 120))
        items.append(item)
        selection = [item.id]
        if text.isEmpty { editingID = item.id }
    }

    func endEditing() {
        guard let id = editingID else { return }
        editingID = nil
        // Leere Textfelder wieder entfernen
        if let i = index(of: id), case .text(let s) = items[i].content,
           s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.remove(at: i)
            selection.remove(id)
        }
    }

    // MARK: Zeichnen (Linie, Pfeil, Formen)

    func beginDraw(_ tool: Tool, atViewport p: CGPoint) -> UUID {
        let content: ItemContent
        let name: String
        switch tool {
        case .line:
            var look = Appearance()
            look.lineWidth = 3
            content = .line(LineData(startUnit: .zero, endUnit: CGPoint(x: 1, y: 1), arrow: false), look)
            name = "Linie"
        case .arrow:
            var look = Appearance()
            look.lineWidth = 3
            content = .line(LineData(startUnit: .zero, endUnit: CGPoint(x: 1, y: 1), arrow: true), look)
            name = "Pfeil"
        default:
            let kind = tool.shapeKind ?? .rectangle
            content = .shape(kind, Appearance())
            name = kind.title
        }
        let item = CanvasItem(name: name, content: content,
                              center: canvasPoint(fromViewport: p), size: CGSize(width: 1, height: 1))
        items.append(item)
        selection = [item.id]
        return item.id
    }

    func updateDraw(_ id: UUID, tool: Tool, from a: CGPoint, to b: CGPoint) {
        guard let i = index(of: id) else { return }
        var p1 = canvasPoint(fromViewport: a)
        var p2 = canvasPoint(fromViewport: b)
        if snapToGrid {
            let g = Self.gridStep(zoom: zoom)
            p1 = CGPoint(x: (p1.x / g).rounded() * g, y: (p1.y / g).rounded() * g)
            p2 = CGPoint(x: (p2.x / g).rounded() * g, y: (p2.y / g).rounded() * g)
        }
        let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y),
                          width: abs(p1.x - p2.x), height: abs(p1.y - p2.y))
        let w = max(rect.width, 1)
        let h = max(rect.height, 1)
        items[i].size = CGSize(width: w, height: h)
        items[i].center = CGPoint(x: rect.minX + w / 2, y: rect.minY + h / 2)

        if case .line(var data, let look) = items[i].content {
            data.startUnit = CGPoint(x: (p1.x - rect.minX) / w, y: (p1.y - rect.minY) / h)
            data.endUnit = CGPoint(x: (p2.x - rect.minX) / w, y: (p2.y - rect.minY) / h)
            items[i].content = .line(data, look)
        }
    }

    func finishDraw(_ id: UUID, tool: Tool, dragged: Bool) {
        if let i = index(of: id), !dragged {
            if tool == .line || tool == .arrow {
                items.remove(at: i)          // ein Klick ergibt keine Linie
                selection = []
            } else {
                items[i].size = CGSize(width: 140, height: 140)   // Klick = Standardgröße
            }
        }
        setTool(.select)
    }

    func updateAppearance(_ id: UUID, _ change: (inout Appearance) -> Void) {
        guard let i = index(of: id) else { return }
        switch items[i].content {
        case .shape(let kind, var look):
            change(&look)
            items[i].content = .shape(kind, look)
        case .line(let data, var look):
            change(&look)
            items[i].content = .line(data, look)
        default:
            break
        }
    }

    func setArrow(_ id: UUID, _ on: Bool) {
        guard let i = index(of: id), case .line(var data, let look) = items[i].content else { return }
        data.arrow = on
        items[i].content = .line(data, look)
    }

    // MARK: Auswahl

    func select(_ id: UUID) {
        if !selection.contains(id) { selection = [id] }
    }

    /// Alle Items der Gruppe, zu der das Item gehört (sonst nur das Item selbst).
    func groupMembers(of itemID: UUID) -> Set<UUID> {
        guard let gid = item(itemID)?.groupID else { return [itemID] }
        return Set(items.filter { $0.groupID == gid }.map(\.id))
    }

    func members(ofGroup gid: UUID) -> Set<UUID> {
        Set(items.filter { $0.groupID == gid }.map(\.id))
    }

    func deleteSelection() {
        items.removeAll { selection.contains($0.id) }
        selection = []
        let used = Set(items.compactMap(\.groupID))
        groups = groups.filter { used.contains($0.key) }
    }

    /// Alle Items, die das Auswahlrechteck (Viewport-Koordinaten) berühren.
    /// Wird ein Gruppenmitglied getroffen, ist die ganze Gruppe gewählt.
    func itemIDs(intersectingViewportRect r: CGRect) -> Set<UUID> {
        let canvasRect = CGRect(x: (r.minX - offset.x) / zoom,
                                y: (r.minY - offset.y) / zoom,
                                width: r.width / zoom,
                                height: r.height / zoom)
        let hits = items.filter { $0.frame.intersects(canvasRect) }
        let hitGroups = Set(hits.compactMap(\.groupID))
        var result = Set(hits.map(\.id))
        if !hitGroups.isEmpty {
            for item in items {
                if let g = item.groupID, hitGroups.contains(g) { result.insert(item.id) }
            }
        }
        return result
    }

    // MARK: Verschieben (mit Snapping)

    func beginMove(clicked id: UUID, extend: Bool) {
        if editingID != nil && editingID != id { endEditing() }
        let unit = groupMembers(of: id)
        if extend {
            if selection.contains(id) { selection.subtract(unit) } else { selection.formUnion(unit) }
        } else if !selection.contains(id) {
            selection = unit
        }
        var origins: [UUID: CGPoint] = [:]
        for item in items where selection.contains(item.id) { origins[item.id] = item.center }
        moveOrigins = origins
        moveMoved = false
    }

    func updateMove(screenTranslation t: CGSize) {
        guard let origins = moveOrigins, !origins.isEmpty else { return }
        if hypot(t.width, t.height) > 3 { moveMoved = true }
        guard moveMoved else { return }

        var dx = t.width / zoom
        var dy = t.height / zoom
        var newGuides: [Guide] = []

        // Rahmen der gesamten Auswahl zu Beginn der Bewegung
        var startRect = CGRect.null
        for item in items {
            guard let o = origins[item.id] else { continue }
            startRect = startRect.union(CGRect(x: o.x - item.size.width / 2,
                                               y: o.y - item.size.height / 2,
                                               width: item.size.width, height: item.size.height))
        }

        // ⌘ gedrückt = jedes Einrasten aus
        if !NSEvent.modifierFlags.contains(.command) {
            if snapToGrid {
                // Linke obere Ecke der Auswahl rastet am sichtbaren Raster ein
                let g = Self.gridStep(zoom: zoom)
                let moved = startRect.offsetBy(dx: dx, dy: dy)
                dx += (moved.minX / g).rounded() * g - moved.minX
                dy += (moved.minY / g).rounded() * g - moved.minY
            } else {
                // Einrasten an Kanten und Mitten anderer Items
                let threshold = 6 / zoom   // 6 Bildschirm-Punkte
                let others = items.filter { origins[$0.id] == nil }.map(\.frame)
                let moved = startRect.offsetBy(dx: dx, dy: dy)
                let myX = [moved.minX, moved.midX, moved.maxX]
                let myY = [moved.minY, moved.midY, moved.maxY]

                var bestX: CGFloat?
                var bestY: CGFloat?
                for o in others {
                    for target in [o.minX, o.midX, o.maxX] {
                        for m in myX {
                            let d = target - m
                            if abs(d) <= threshold && abs(d) < abs(bestX ?? .infinity) { bestX = d }
                        }
                    }
                    for target in [o.minY, o.midY, o.maxY] {
                        for m in myY {
                            let d = target - m
                            if abs(d) <= threshold && abs(d) < abs(bestY ?? .infinity) { bestY = d }
                        }
                    }
                }
                if let b = bestX { dx += b }
                if let b = bestY { dy += b }

                // Hilfslinien dort zeigen, wo wirklich eingerastet wurde
                let snapped = startRect.offsetBy(dx: dx, dy: dy)
                if bestX != nil {
                    for o in others {
                        for target in [o.minX, o.midX, o.maxX] {
                            for m in [snapped.minX, snapped.midX, snapped.maxX] where abs(target - m) < 0.01 {
                                newGuides.append(Guide(vertical: true, position: target,
                                                       from: min(snapped.minY, o.minY),
                                                       to: max(snapped.maxY, o.maxY)))
                            }
                        }
                    }
                }
                if bestY != nil {
                    for o in others {
                        for target in [o.minY, o.midY, o.maxY] {
                            for m in [snapped.minY, snapped.midY, snapped.maxY] where abs(target - m) < 0.01 {
                                newGuides.append(Guide(vertical: false, position: target,
                                                       from: min(snapped.minX, o.minX),
                                                       to: max(snapped.maxX, o.maxX)))
                            }
                        }
                    }
                }
            }
        }

        guides = newGuides
        for i in items.indices {
            if let o = origins[items[i].id] {
                items[i].center = CGPoint(x: o.x + dx, y: o.y + dy)
            }
        }
    }

    func endMove(clicked id: UUID) {
        defer {
            moveOrigins = nil
            moveMoved = false
            if !guides.isEmpty { guides = [] }
        }
        guard moveOrigins != nil else { return }
        // Einfacher Klick auf ein Item einer Mehrfachauswahl = nur dieses (bzw. seine Gruppe) auswählen
        if !moveMoved, !NSEvent.modifierFlags.contains(.shift),
           selection.count > 1, selection.contains(id) {
            selection = groupMembers(of: id)
        }
    }

    // MARK: Ebenen-Struktur

    /// Baut aus dem flachen Array die Ebenen-Struktur (vorne zuerst).
    /// Gruppen erscheinen an der Stelle ihres vordersten Mitglieds.
    func displayTree() -> [LayerEntry] {
        var tree: [LayerEntry] = []
        var groupIndex: [UUID: Int] = [:]
        for item in items.reversed() {
            if let gid = item.groupID, groups[gid] != nil {
                if let gi = groupIndex[gid] {
                    tree[gi].children.append(item.id)
                } else {
                    groupIndex[gid] = tree.count
                    tree.append(LayerEntry(id: gid, isGroup: true, children: [item.id]))
                }
            } else {
                tree.append(LayerEntry(id: item.id, isGroup: false, children: []))
            }
        }
        return tree
    }

    /// Schreibt eine (geänderte) Ebenen-Struktur zurück ins flache Array.
    func rebuild(from tree: [LayerEntry]) {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var newItems: [CanvasItem] = []
        for entry in tree.reversed() {
            if entry.isGroup {
                for cid in entry.children.reversed() {
                    if var it = byID[cid] {
                        it.groupID = entry.id
                        newItems.append(it)
                    }
                }
            } else if var it = byID[entry.id] {
                it.groupID = nil
                newItems.append(it)
            }
        }
        items = newItems
        let used = Set(newItems.compactMap(\.groupID))
        groups = groups.filter { used.contains($0.key) }
    }

    func visibleRows() -> [LayerRow] {
        var rows: [LayerRow] = []
        for entry in displayTree() {
            if entry.isGroup {
                rows.append(LayerRow(id: entry.id, isGroup: true, groupID: nil))
                if groups[entry.id]?.expanded ?? true {
                    for c in entry.children { rows.append(LayerRow(id: c, isGroup: false, groupID: entry.id)) }
                }
            } else {
                rows.append(LayerRow(id: entry.id, isGroup: false, groupID: nil))
            }
        }
        return rows
    }

    /// Wohin käme die gezogene Zeile, wenn sie an Position `slot` (vor Zeile `slot`) losgelassen wird?
    /// nil = nichts ändert sich.
    func dropTarget(dragging id: UUID, slot: Int, rows: [LayerRow]) -> DropTarget? {
        let draggedIsGroup = groups[id] != nil
        func isDragged(_ r: LayerRow) -> Bool {
            r.id == id || (draggedIsGroup && r.groupID == id)
        }

        // Direkt neben sich selbst loslassen = keine Änderung
        let own = rows.indices.filter { isDragged(rows[$0]) }
        if let lo = own.min(), let hi = own.max(), slot >= lo, slot <= hi + 1 { return nil }

        let removedBefore = rows.prefix(slot).filter(isDragged).count
        let rest = rows.filter { !isDragged($0) }
        let k = min(max(slot - removedBefore, 0), rest.count)
        let above: LayerRow? = k > 0 ? rest[k - 1] : nil
        let below: LayerRow? = k < rest.count ? rest[k] : nil

        // Zwischen zwei Zeilen derselben Gruppe (oder direkt unter dem Gruppenkopf) = Mitglied der Gruppe
        if let b = below, let gid = b.groupID, let a = above, a.id == gid || a.groupID == gid {
            return draggedIsGroup ? .top(before: gid) : .group(gid, before: b.id)
        }
        if let b = below { return .top(before: b.groupID ?? b.id) }
        return .top(before: nil)
    }

    func moveLayer(_ id: UUID, toSlot slot: Int) {
        let rows = visibleRows()
        guard let target = dropTarget(dragging: id, slot: slot, rows: rows) else { return }
        var tree = displayTree()

        let moved: LayerEntry
        if let ti = tree.firstIndex(where: { $0.id == id }) {
            moved = tree.remove(at: ti)
        } else if let gi = tree.firstIndex(where: { $0.isGroup && $0.children.contains(id) }) {
            tree[gi].children.removeAll { $0 == id }
            moved = LayerEntry(id: id, isGroup: false, children: [])
            if tree[gi].children.isEmpty { tree.remove(at: gi) }
        } else {
            return
        }

        switch target {
        case .top(let before):
            if let b = before, let bi = tree.firstIndex(where: { $0.id == b }) {
                tree.insert(moved, at: bi)
            } else {
                tree.append(moved)
            }
        case .group(let gid, let before):
            if let gi = tree.firstIndex(where: { $0.id == gid }) {
                if let b = before, let ci = tree[gi].children.firstIndex(of: b) {
                    tree[gi].children.insert(id, at: ci)
                } else {
                    tree[gi].children.append(id)
                }
            } else {
                tree.append(moved)
            }
        }
        rebuild(from: tree)
    }

    // MARK: Gruppen

    func groupSelection() {
        guard selection.count >= 2 else { return }
        let tree = displayTree()

        var selectedDisplay: [UUID] = []
        for e in tree {
            if e.isGroup { selectedDisplay += e.children.filter { selection.contains($0) } }
            else if selection.contains(e.id) { selectedDisplay.append(e.id) }
        }

        let gid = UUID()
        let newEntry = LayerEntry(id: gid, isGroup: true, children: selectedDisplay)
        var result: [LayerEntry] = []
        var inserted = false
        for e in tree {
            if e.isGroup {
                if !inserted && e.children.contains(where: { selection.contains($0) }) {
                    result.append(newEntry)
                    inserted = true
                }
                let rest = e.children.filter { !selection.contains($0) }
                if !rest.isEmpty {
                    var g = e
                    g.children = rest
                    result.append(g)
                }
            } else if selection.contains(e.id) {
                if !inserted {
                    result.append(newEntry)
                    inserted = true
                }
            } else {
                result.append(e)
            }
        }
        groupCounter += 1
        groups[gid] = ItemGroup(name: "Gruppe \(groupCounter)")
        rebuild(from: result)
    }

    func ungroupSelection() {
        let gids = Set(items.filter { selection.contains($0.id) }.compactMap(\.groupID))
        guard !gids.isEmpty else { return }
        var result: [LayerEntry] = []
        for e in displayTree() {
            if e.isGroup && gids.contains(e.id) {
                for c in e.children { result.append(LayerEntry(id: c, isGroup: false, children: [])) }
            } else {
                result.append(e)
            }
        }
        rebuild(from: result)
    }

    // MARK: Ebenen-Reihenfolge (arbeitet auf der Struktur, damit Gruppen intakt bleiben)

    func bringToFront() { applyLayerOp(.front) }
    func bringForward() { applyLayerOp(.forward) }
    func sendBackward() { applyLayerOp(.backward) }
    func sendToBack() { applyLayerOp(.back) }

    private func applyLayerOp(_ op: LayerOp) {
        guard !selection.isEmpty else { return }
        var tree = displayTree()
        let sel = selection

        func wholeSelected(_ e: LayerEntry) -> Bool {
            e.isGroup ? e.children.allSatisfy { sel.contains($0) } : sel.contains(e.id)
        }

        // Nur Teile einer Gruppe gewählt: innerhalb der Gruppe verschieben
        for i in tree.indices
        where tree[i].isGroup && !wholeSelected(tree[i]) && tree[i].children.contains(where: { sel.contains($0) }) {
            reorder(&tree[i].children, op) { sel.contains($0) }
        }
        reorder(&tree, op) { wholeSelected($0) }
        rebuild(from: tree)
    }

    /// Index 0 = vorne.
    private func reorder<T>(_ array: inout [T], _ op: LayerOp, _ isSelected: (T) -> Bool) {
        switch op {
        case .front:
            let sel = array.filter(isSelected)
            let rest = array.filter { !isSelected($0) }
            array = sel + rest
        case .back:
            let sel = array.filter(isSelected)
            let rest = array.filter { !isSelected($0) }
            array = rest + sel
        case .forward:
            guard array.count > 1 else { return }
            for i in 1..<array.count where isSelected(array[i]) && !isSelected(array[i - 1]) {
                array.swapAt(i, i - 1)
            }
        case .backward:
            guard array.count > 1 else { return }
            for i in (0..<array.count - 1).reversed() where isSelected(array[i]) && !isSelected(array[i + 1]) {
                array.swapAt(i, i + 1)
            }
        }
    }

    // MARK: Ausrichten

    func align(_ kind: AlignKind) {
        let sel = items.indices.filter { selection.contains(items[$0].id) }
        guard sel.count >= 2 else { return }
        let box = sel.reduce(CGRect.null) { $0.union(items[$1].frame) }
        for i in sel {
            let f = items[i].frame
            switch kind {
            case .left:    items[i].center.x = box.minX + f.width / 2
            case .centerX: items[i].center.x = box.midX
            case .right:   items[i].center.x = box.maxX - f.width / 2
            case .top:     items[i].center.y = box.minY + f.height / 2
            case .centerY: items[i].center.y = box.midY
            case .bottom:  items[i].center.y = box.maxY - f.height / 2
            }
        }
    }

    /// Gleichmäßige Abstände zwischen drei oder mehr Items.
    func distribute(horizontal: Bool) {
        var sel = items.indices.filter { selection.contains(items[$0].id) }
        guard sel.count >= 3 else { return }
        sel.sort {
            horizontal ? items[$0].frame.minX < items[$1].frame.minX
                       : items[$0].frame.minY < items[$1].frame.minY
        }
        let box = sel.reduce(CGRect.null) { $0.union(items[$1].frame) }
        let total = sel.reduce(CGFloat(0)) {
            $0 + (horizontal ? items[$1].size.width : items[$1].size.height)
        }
        let gap = ((horizontal ? box.width : box.height) - total) / CGFloat(sel.count - 1)
        var pos = horizontal ? box.minX : box.minY
        for i in sel {
            if horizontal {
                items[i].center.x = pos + items[i].size.width / 2
                pos += items[i].size.width + gap
            } else {
                items[i].center.y = pos + items[i].size.height / 2
                pos += items[i].size.height + gap
            }
        }
    }
}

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

// MARK: - Canvas

struct CanvasView: View {
    var model: CanvasModel

    @State private var marquee: CGRect?
    @State private var marqueeActive = false
    @State private var marqueeBase: Set<UUID> = []
    @State private var panStart: CGPoint?
    @State private var drawingID: UUID?
    @State private var monitorInstalled = false
    @State private var isTargeted = false
    @FocusState private var canvasFocused: Bool

    init(model: CanvasModel) {
        self.model = model
    }

    var body: some View {
        HStack(spacing: 0) {
            canvas
            if model.showLayers {
                Divider()
                LayersPanel(model: model)
            }
        }
        .preferredColorScheme(.light)   // Zeile löschen, falls die App dem System-Modus folgen soll
        .toolbar {
            ToolbarItemGroup {
                Toggle(isOn: Binding(get: { model.snapToGrid }, set: { model.snapToGrid = $0 })) {
                    Label("Am Raster einrasten", systemImage: "grid")
                }
                .toggleStyle(.button)
                .help("Am Raster einrasten (⌘')")

                Button { model.showLayers.toggle() } label: {
                    Label("Ebenen", systemImage: "sidebar.right")
                }
                .help("Ebenen ein-/ausblenden (⌥⌘L)")
            }
        }
    }

    private var canvas: some View {
        ZStack(alignment: .topLeading) {
            // Hintergrund (Auswahl-Werkzeug): Ziehen = Auswahlrahmen, Doppelklick = neues Textfeld
            Color(red: 0.965, green: 0.965, blue: 0.955)
                .gesture(marqueeGesture)
                .simultaneousGesture(
                    SpatialTapGesture(count: 2, coordinateSpace: .named("viewport"))
                        .onEnded { model.addText(atViewport: $0.location) }
                )

            GridView(offset: model.offset, zoom: model.zoom)

            // Die "Welt" liegt als Overlay, damit ihre große Fläche das Layout nicht aufbläht.
            Color.clear.overlay(alignment: .topLeading) { world }

            // Alle anderen Werkzeuge legen eine unsichtbare Schicht über die Items
            if model.effectiveTool != .select {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(toolGesture)
            }

            GuidesView(guides: model.guides, offset: model.offset, zoom: model.zoom)

            if let r = marquee {
                Rectangle()
                    .fill(Color.accentColor.opacity(0.08))
                    .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
                    .allowsHitTesting(false)
            }
        }
        .coordinateSpace(name: "viewport")
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { model.viewportSize = geo.size }
                    .onChange(of: geo.size) { _, new in model.viewportSize = new }
            }
        )
        .clipped()
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor, lineWidth: 3)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                if model.selection.count >= 2 {
                    AlignBar(model: model)
                }
                if model.selection.count == 1, let id = model.selection.first,
                   model.item(id)?.appearance != nil {
                    StyleBar(model: model, id: id)
                }
            }
            .padding(.top, 12)
        }
        .overlay(alignment: .leading) {
            ToolPalette(model: model, onNewImage: openImagePanel).padding(12)
        }
        .overlay(alignment: .bottomTrailing) { hud }
        .onContinuousHover(coordinateSpace: .named("viewport")) { phase in
            switch phase {
            case .active(let p):
                model.cursor = p
                model.cursorInCanvas = true
            case .ended:
                model.cursorInCanvas = false
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers, location in
            for (index, provider) in providers.enumerated() {
                importFileURL(from: provider, near: location, index: index)
            }
            return true
        }
        .onPasteCommand(of: [.fileURL, .image, .plainText]) { providers in
            paste(providers)
        }
        .focusable()
        .focused($canvasFocused)
        .focusEffectDisabled()
        .onDeleteCommand { model.deleteSelection() }
        .onChange(of: model.editingID) { _, new in
            if new == nil { canvasFocused = true }
        }
        .onAppear { installEventMonitor() }
    }

    private var world: some View {
        ZStack(alignment: .topLeading) {
            ForEach(model.items) { item in
                ItemView(model: model, id: item.id)
            }
        }
        .frame(width: 20_000, height: 20_000, alignment: .topLeading)
        .scaleEffect(model.zoom, anchor: .topLeading)
        .offset(x: model.offset.x, y: model.offset.y)
    }

    // MARK: Auswahlrahmen

    private var marqueeGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("viewport"))
            .onChanged { value in
                if !marqueeActive {
                    marqueeActive = true
                    canvasFocused = true
                    model.endEditing()
                    marqueeBase = NSEvent.modifierFlags.contains(.shift) ? model.selection : []
                    model.selection = marqueeBase
                }
                let a = value.startLocation
                let b = value.location
                let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
                                  width: abs(a.x - b.x), height: abs(a.y - b.y))
                if rect.width > 2 || rect.height > 2 {
                    marquee = rect
                    model.selection = marqueeBase.union(model.itemIDs(intersectingViewportRect: rect))
                }
            }
            .onEnded { _ in
                marquee = nil
                marqueeActive = false
            }
    }

    // MARK: Hand-, Linien- und Form-Werkzeug

    private var toolGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("viewport"))
            .onChanged { value in
                let tool = model.effectiveTool
                if tool == .pan {
                    if panStart == nil { panStart = model.offset }
                    if let s = panStart {
                        model.offset = CGPoint(x: s.x + value.translation.width,
                                               y: s.y + value.translation.height)
                    }
                } else if tool.isDrawing {
                    if drawingID == nil {
                        model.endEditing()
                        drawingID = model.beginDraw(tool, atViewport: value.startLocation)
                    }
                    if let id = drawingID {
                        model.updateDraw(id, tool: tool, from: value.startLocation, to: value.location)
                    }
                }
            }
            .onEnded { value in
                if let id = drawingID {
                    let dragged = hypot(value.translation.width, value.translation.height) > 3
                    model.finishDraw(id, tool: model.effectiveTool, dragged: dragged)
                }
                drawingID = nil
                panStart = nil
            }
    }

    // MARK: Import (Drop, Paste, Dialog)

    private func importFileURL(from provider: NSItemProvider, near point: CGPoint, index: Int) {
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
            guard let data = data as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            let shifted = CGPoint(x: point.x + CGFloat(index) * 30, y: point.y + CGFloat(index) * 30)
            DispatchQueue.main.async {
                model.addImage(from: url, atViewport: shifted, extend: index > 0)
            }
        }
    }

    private func paste(_ providers: [NSItemProvider]) {
        let base = model.cursor
        for (index, provider) in providers.enumerated() {
            let point = CGPoint(x: base.x + CGFloat(index) * 30, y: base.y + CGFloat(index) * 30)

            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                importFileURL(from: provider, near: point, index: 0)
            } else if provider.canLoadObject(ofClass: NSImage.self) {
                _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                    guard let image = object as? NSImage else { return }
                    DispatchQueue.main.async {
                        model.addImage(image, name: "Eingefügtes Bild", atViewport: point, extend: index > 0)
                    }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { string, _ in
                    guard let string, !string.isEmpty else { return }
                    DispatchQueue.main.async { model.addText(string, atViewport: point) }
                }
            }
        }
    }

    private func openImagePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        let c = model.viewportCenter
        for (i, url) in panel.urls.enumerated() {
            model.addImage(from: url,
                           atViewport: CGPoint(x: c.x + CGFloat(i) * 30, y: c.y + CGFloat(i) * 30),
                           extend: i > 0)
        }
    }

    // MARK: Trackpad, Mausrad und Tastatur

    /// Zwei-Finger-Scrollen = verschieben, Pinch oder ⌘+Scrollen = zoomen.
    /// Tasten (wenn nicht getippt wird): V Auswahl, H Hand, T Text, L Linie, A Pfeil, R Rechteck,
    /// O Ellipse, Esc zurück zur Auswahl, Leertaste halten = Hand.
    private func installEventMonitor() {
        guard !monitorInstalled else { return }
        monitorInstalled = true
        NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify, .keyDown, .keyUp]) { event in
            handleEvent(event)
        }
    }

    private func handleEvent(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .magnify:
            guard model.cursorInCanvas else { return event }
            model.applyZoom(by: 1 + event.magnification, around: model.cursor)
        case .scrollWheel:
            guard model.cursorInCanvas else { return event }   // nicht über der Ebenen-Liste
            if event.modifierFlags.contains(.command) {
                model.applyZoom(by: exp(event.scrollingDeltaY * 0.01), around: model.cursor)
            } else {
                model.offset.x += event.scrollingDeltaX
                model.offset.y += event.scrollingDeltaY
            }
        case .keyDown:
            return handleKeyDown(event)
        case .keyUp:
            if event.keyCode == 49 && model.spaceDown {
                model.spaceDown = false
                return nil
            }
        default:
            break
        }
        return event
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard model.editingID == nil,
              event.window?.isMainWindow == true,
              event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        else { return event }

        if event.keyCode == 49 {                       // Leertaste
            if model.cursorInCanvas { model.spaceDown = true; return nil }
            return event
        }
        if event.keyCode == 53, model.tool != .select { // Esc
            model.setTool(.select)
            return nil
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "v": model.setTool(.select)
        case "h": model.setTool(.pan)
        case "l": model.setTool(.line)
        case "a": model.setTool(.arrow)
        case "r": model.setTool(.rectangle)
        case "o": model.setTool(.ellipse)
        case "t": model.addText(atViewport: model.cursor)
        default: return event
        }
        return nil
    }

    // MARK: Anzeige unten rechts

    private var hud: some View {
        HStack(spacing: 10) {
            Text("\(Int(model.zoom * 100)) %")
            Text("\(model.items.count) Elemente")
            Button("Zurücksetzen") {
                model.zoom = 1
                model.offset = .zero
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .font(.caption.monospacedDigit())
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(12)
    }
}

// MARK: - Werkzeugleiste

struct ToolPalette: View {
    var model: CanvasModel
    var onNewImage: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            toolButton(.select, "cursorarrow", "Auswahl (V)")
            toolButton(.pan, "hand.raised", "Verschieben (H) – oder Leertaste halten")

            Divider().frame(width: 22)

            Menu {
                Button { onNewImage() } label: { Label("Neues Bild …", systemImage: "photo") }
                Button { model.addText(atViewport: model.viewportCenter) } label: {
                    Label("Neuer Text", systemImage: "textformat")
                }
            } label: {
                Image(systemName: "plus.square.on.square")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Neu hinzufügen")

            Divider().frame(width: 22)

            // Linie / Pfeil: Klick auf das Symbol = zuletzt gewähltes Werkzeug, Pfeil daneben = Auswahl
            Menu {
                Button { model.setTool(.line) } label: { Label("Linie (L)", systemImage: "line.diagonal") }
                Button { model.setTool(.arrow) } label: { Label("Pfeil (A)", systemImage: "arrow.up.right") }
            } label: {
                Image(systemName: model.lastLineTool == .arrow ? "arrow.up.right" : "line.diagonal")
            } primaryAction: {
                model.setTool(model.lastLineTool)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .background(highlight(model.tool == .line || model.tool == .arrow))
            .help("Linie und Pfeil")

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
            .help("Formen (R = Rechteck, O = Ellipse)")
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

// MARK: - Raster aus Punkten

/// Punktraster, das mit dem Zoom mitwandert. Der Abstand verdoppelt/halbiert sich,
/// damit die Punkte auf dem Bildschirm immer etwa 18 bis 36 pt auseinander liegen.
struct GridView: View {
    let offset: CGPoint
    let zoom: CGFloat

    var body: some View {
        Canvas { context, size in
            let s = CanvasModel.gridStep(zoom: zoom) * zoom

            var startX = offset.x.truncatingRemainder(dividingBy: s)
            if startX < 0 { startX += s }
            var startY = offset.y.truncatingRemainder(dividingBy: s)
            if startY < 0 { startY += s }

            let r: CGFloat = 1.1
            var path = Path()
            var x = startX
            while x < size.width {
                var y = startY
                while y < size.height {
                    path.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                    y += s
                }
                x += s
            }
            context.fill(path, with: .color(Color.black.opacity(0.22)))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Hilfslinien

struct GuidesView: View {
    let guides: [Guide]
    let offset: CGPoint
    let zoom: CGFloat

    var body: some View {
        Canvas { context, _ in
            var path = Path()
            for g in guides {
                if g.vertical {
                    let x = g.position * zoom + offset.x
                    path.move(to: CGPoint(x: x, y: g.from * zoom + offset.y))
                    path.addLine(to: CGPoint(x: x, y: g.to * zoom + offset.y))
                } else {
                    let y = g.position * zoom + offset.y
                    path.move(to: CGPoint(x: g.from * zoom + offset.x, y: y))
                    path.addLine(to: CGPoint(x: g.to * zoom + offset.x, y: y))
                }
            }
            context.stroke(path, with: .color(Color(red: 1, green: 0.15, blue: 0.5)), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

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
    @State private var grabOffset: CGFloat = 0    // wo in der Zeile wurde sie angefasst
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

                    if let id = draggingID, let row = rows.first(where: { $0.id == id }) {
                        let slot = currentSlot(rowCount: rows.count)
                        if let target = model.dropTarget(dragging: id, slot: slot, rows: rows) {
                            Rectangle()
                                .fill(Color.accentColor)
                                .frame(height: 2)
                                .padding(.leading, indicatorIndent(target))
                                .offset(y: CGFloat(slot) * rowH - 1)
                                .allowsHitTesting(false)
                        }
                        rowContent(row, selected: true)
                            .background(.regularMaterial)
                            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                            .offset(y: pointerY + scrollY - grabOffset)
                            .allowsHitTesting(false)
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
                    grabOffset = value.startLocation.y + scrollY - CGFloat(index) * rowH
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
        let contentY = pointerY + scrollY
        return min(max(Int((contentY / rowH).rounded()), 0), rowCount)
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

// MARK: - Formen

struct TriangleShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct ShapeView: View {
    let kind: ShapeKind
    let look: Appearance

    var body: some View {
        switch kind {
        case .rectangle: styled(Rectangle())
        case .roundedRectangle: styled(RoundedRectangle(cornerRadius: 18))
        case .ellipse: styled(Ellipse())
        case .triangle: styled(TriangleShape())
        }
    }

    private func styled<S: Shape>(_ shape: S) -> some View {
        shape
            .fill(look.fill)
            .overlay(shape.stroke(look.stroke, lineWidth: look.lineWidth))
    }
}

struct LineShape: Shape {
    let data: LineData
    let headLength: CGFloat

    func path(in rect: CGRect) -> Path {
        let a = CGPoint(x: rect.minX + data.startUnit.x * rect.width,
                        y: rect.minY + data.startUnit.y * rect.height)
        let b = CGPoint(x: rect.minX + data.endUnit.x * rect.width,
                        y: rect.minY + data.endUnit.y * rect.height)
        var p = Path()
        p.move(to: a)
        p.addLine(to: b)
        if data.arrow {
            let angle = atan2(b.y - a.y, b.x - a.x)
            let spread = CGFloat.pi / 7
            p.move(to: b)
            p.addLine(to: CGPoint(x: b.x - headLength * cos(angle - spread),
                                  y: b.y - headLength * sin(angle - spread)))
            p.move(to: b)
            p.addLine(to: CGPoint(x: b.x - headLength * cos(angle + spread),
                                  y: b.y - headLength * sin(angle + spread)))
        }
        return p
    }
}

struct LineView: View {
    let data: LineData
    let look: Appearance

    var body: some View {
        LineShape(data: data, headLength: max(14, look.lineWidth * 5))
            .stroke(look.stroke, style: StrokeStyle(lineWidth: look.lineWidth, lineCap: .round, lineJoin: .round))
    }
}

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

#Preview {
    CanvasView(model: CanvasModel()).frame(width: 1100, height: 700)
}
