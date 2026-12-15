// CanvasModel.swift
// Single source of truth for the canvas (document + UI state).

import SwiftUI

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
    // Sidebar panels: expanded or collapsed to a narrow tab (UI state, not part of the board).
    var layersExpanded = false
    var historyExpanded = false
    var propertiesExpanded = false

    // Kamera: bildschirmPunkt = canvasPunkt * zoom + offset
    var offset: CGPoint = .zero
    var zoom: CGFloat = 1

    var cursor: CGPoint = CGPoint(x: 300, y: 200)   // Maus im Viewport
    var cursorInCanvas = false
    var viewportSize = CGSize(width: 800, height: 600)
    var viewportCenter: CGPoint { CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2) }

    /// Groups that are collapsed in the layers panel (UI state, not saved, not undoable).
    var collapsedGroups: Set<UUID> = []

    @ObservationIgnored private var moveOrigins: [UUID: CGPoint]?
    @ObservationIgnored private var moveMoved = false
    @ObservationIgnored private var resizeStart: (id: UUID, size: CGSize, center: CGPoint)?
    @ObservationIgnored private var groupCounter = 0

    /// Undo history of the board (separate from the window's UndoManager, which text fields
    /// use while typing). Observed: the Edit menu and the History panel read it.
    private(set) var history = UndoHistory()

    /// Also called once per finished undo step (used by the tests to watch the steps).
    @ObservationIgnored var onCommit: ((DocumentChange, String) -> Void)?
    @ObservationIgnored private var openStep: OpenStep?
    @ObservationIgnored private var editingSession: OpenStep?
    @ObservationIgnored private var coalesceTask: Task<Void, Never>?
    /// > 0 while the body of a perform runs. Only then do nested calls join the outer step.
    @ObservationIgnored private var performDepth = 0

    var isMoving: Bool { moveOrigins != nil }
    var isResizing: Bool { resizeStart != nil }

    var effectiveTool: Tool { spaceDown ? .pan : tool }

    func setTool(_ new: Tool) {
        endEditing()
        tool = new
        if new == .line || new == .arrow { lastLineTool = new }
        if new.shapeKind != nil { lastShapeTool = new }
    }

    // MARK: Undo steps (transactions)
    //
    // Every document change runs inside a step. The model remembers the document
    // at the start and, at the end, records only the difference (DocumentChange).
    // - perform: one-shot actions (delete, add, …). Calls nested inside a perform join its step.
    // - beginStep / commitStep: gestures (move, resize, draw) = one step per drag.
    //   Long top-level methods use `beginStep(…); defer { commitStep() }` instead of perform.
    // - performCoalesced: rapid repeats (color picker drag) = one step until 0.6 s pause.
    // - Text editing is its own session: everything typed until editing ends = one step.

    private struct OpenStep {
        let name: String
        let before: DocumentState
        let selectionBefore: Set<UUID>
        var coalesceKey: String? = nil
    }

    func perform(_ name: String, _ body: () -> Void) {
        if performDepth > 0 {
            body()                      // nested (e.g. one image of a multi-drop): joins the outer step
            return
        }
        beginStep(name)
        performDepth += 1
        body()
        performDepth -= 1
        commitStep()
    }

    func beginStep(_ name: String) {
        guard performDepth == 0 else { return }
        forgetUnfinishedGesture()
        commitPendingChanges()
        openStep = OpenStep(name: name, before: documentState, selectionBefore: selection)
    }

    /// A gesture that never reported its end (e.g. cancelled by the system):
    /// forget its leftover state, so the next drag starts cleanly. Its step is committed after this.
    private func forgetUnfinishedGesture() {
        guard let step = openStep, step.coalesceKey == nil else { return }
        moveOrigins = nil
        moveMoved = false
        resizeStart = nil
        if !guides.isEmpty { guides = [] }
    }

    func commitStep() {
        guard performDepth == 0, let step = openStep else { return }
        openStep = nil
        coalesceTask?.cancel()
        record(step)
    }

    func performCoalesced(_ name: String, key: String, _ body: () -> Void) {
        if performDepth > 0 {
            body()
            return
        }
        if openStep?.coalesceKey != key {
            beginStep(name)
            openStep?.coalesceKey = key
        }
        body()
        coalesceTask?.cancel()
        coalesceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.commitStep()
        }
    }

    /// Closes everything still open (a coalesced step, the text typed so far),
    /// so the next action or an undo starts from a clean state. Editing stays active;
    /// the next keystroke starts a new typing step (see setText).
    func commitPendingChanges() {
        if openStep != nil { commitStep() }
        if let session = editingSession {
            editingSession = nil
            record(session)
        }
    }

    /// Never during an open step, so each change is recorded exactly once.
    private func startEditingSession(_ name: String) {
        guard openStep == nil else { return }
        editingSession = OpenStep(name: name, before: documentState, selectionBefore: selection)
    }

    private func record(_ step: OpenStep) {
        guard let change = DocumentChange(from: step.before, to: documentState,
                                          selectionBefore: step.selectionBefore,
                                          selectionAfter: selection) else { return }
        history.record(change, name: step.name)
        onCommit?(change, step.name)
        logHistory("record \"\(step.name)\"")
    }

    /// Debug builds only: one line per history change in Xcode's console (⇧⌘C),
    /// to trace hard-to-reproduce timing bugs. Remove once the history is stable.
    private func logHistory(_ event: String) {
        #if DEBUG
        let names = history.steps.enumerated().map { i, s in i < history.position ? s.name : "(\(s.name))" }
        print("[History] \(event) → position \(history.position)/\(history.steps.count): \(names.joined(separator: ", "))")
        #endif
    }

    // MARK: Undo / Redo

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    /// "Undo Move" etc. for the Edit menu.
    var undoMenuTitle: String {
        history.undoName.map { String(localized: "Undo \($0)") } ?? String(localized: "Undo")
    }
    var redoMenuTitle: String {
        history.redoName.map { String(localized: "Redo \($0)") } ?? String(localized: "Redo")
    }

    func undo() {
        finishOpenWork()                 // e.g. text typed so far: undo that first
        if let change = history.stepBack() { apply(change) }
        logHistory("undo")
    }

    func redo() {
        finishOpenWork()                 // a pending change is new work and clears redo, as usual
        if let change = history.stepForward() { apply(change) }
        logHistory("redo")
    }

    /// History panel click: show the board right after `stepID` (nil = "Start", before all steps).
    func jumpInHistory(to stepID: UUID?) {
        finishOpenWork()                 // may record a pending change, which drops undone steps
        let target: Int
        if let stepID {
            guard let i = history.steps.firstIndex(where: { $0.id == stepID }) else { return }
            target = i + 1
        } else {
            target = 0
        }
        while history.position > target, let change = history.stepBack() { apply(change) }
        while history.position < target, let change = history.stepForward() { apply(change) }
        logHistory("jump to \(target) (History panel click)")
    }

    /// Forgets all steps (e.g. after loading a board). The board itself stays as it is.
    func clearHistory() {
        finishOpenWork()
        history.removeAll()
    }

    private func finishOpenWork() {
        endEditing()
        forgetUnfinishedGesture()
        commitPendingChanges()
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
        perform("Add Image") {
            let aspect = image.size.height / max(image.size.width, 1)
            let item = CanvasItem(name: name, content: .image(image),
                                  center: canvasPoint(fromViewport: p),
                                  size: CGSize(width: 300, height: 300 * aspect))
            items.append(item)
            if extend { selection.insert(item.id) } else { selection = [item.id] }
        }
    }

    func addImage(from url: URL, atViewport p: CGPoint, extend: Bool = false) {
        guard let image = NSImage(contentsOf: url) else { return }
        addImage(image, name: url.lastPathComponent, atViewport: p, extend: extend)
    }

    /// Ohne Text: leeres Textfeld, direkt im Bearbeiten-Modus.
    /// Empty text: adding it and typing into it is one undo step ("Add Text").
    /// If it stays empty it is removed again and no step is recorded at all.
    func addText(_ text: String = "", atViewport p: CGPoint) {
        endEditing()
        let add = {
            let item = CanvasItem(name: "Text", content: .text(text),
                                  center: self.canvasPoint(fromViewport: p),
                                  size: CGSize(width: 280, height: 120))
            self.items.append(item)
            self.selection = [item.id]
            if text.isEmpty { self.editingID = item.id }
        }
        if text.isEmpty && openStep == nil {
            commitPendingChanges()
            startEditingSession("Add Text")
            add()
        } else {
            perform("Add Text", add)
        }
    }

    /// Double-click on a text item.
    func beginEditing(_ id: UUID) {
        // The double-click's second press also starts a move; that drag may never report
        // its end. Close it here, otherwise the next real drag would not be recorded.
        forgetUnfinishedGesture()
        commitPendingChanges()
        endEditing()
        editingID = id
    }

    func endEditing() {
        guard let id = editingID else { return }
        editingID = nil
        // Leere Textfelder wieder entfernen
        let removeIfEmpty = {
            if let i = self.index(of: id), case .text(let s) = self.items[i].content,
               s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.items.remove(at: i)
                self.selection.remove(id)
            }
        }
        if let session = editingSession {
            editingSession = nil
            removeIfEmpty()
            record(session)
        } else {
            perform("Delete Text", removeIfEmpty)
        }
    }

    /// While editing, every keystroke lands here. The first one starts the typing step,
    /// which ends with endEditing (or the next other action).
    func setText(_ text: String, for id: UUID) {
        guard let i = index(of: id), case .text = items[i].content else { return }
        guard editingID == id else {
            perform("Edit Text") { items[i].content = .text(text) }
            return
        }
        if editingSession == nil { startEditingSession("Typing") }
        items[i].content = .text(text)
    }

    // MARK: Resize (handle at the bottom right; the top left corner stays fixed)

    func beginResize(_ id: UUID) {
        guard let i = index(of: id) else { return }
        beginStep("Resize")
        resizeStart = (id, items[i].size, items[i].center)
    }

    /// Images keep their aspect ratio, everything else can be resized freely.
    func updateResize(screenTranslation t: CGSize) {
        guard let start = resizeStart, let i = index(of: start.id) else { return }
        let isImage: Bool = { if case .image = items[i].content { return true } else { return false } }()

        let topLeft = CGPoint(x: start.center.x - start.size.width / 2,
                              y: start.center.y - start.size.height / 2)
        let grid = Self.gridStep(zoom: zoom)
        let snap = snapToGrid && !NSEvent.modifierFlags.contains(.command)

        var w = max(40, start.size.width + t.width / zoom)
        if snap { w = max(grid, ((topLeft.x + w) / grid).rounded() * grid - topLeft.x) }

        var h: CGFloat
        if isImage {
            h = w * start.size.height / start.size.width
        } else {
            h = max(30, start.size.height + t.height / zoom)
            if snap { h = max(grid, ((topLeft.y + h) / grid).rounded() * grid - topLeft.y) }
        }

        items[i].size = CGSize(width: w, height: h)
        items[i].center = CGPoint(x: topLeft.x + w / 2, y: topLeft.y + h / 2)
    }

    func endResize() {
        guard resizeStart != nil else { return }
        resizeStart = nil
        commitStep()
    }

    // MARK: Zeichnen (Linie, Pfeil, Formen)

    /// Starts the "Draw" step; finishDraw ends it.
    func beginDraw(_ tool: Tool, atViewport p: CGPoint) -> UUID {
        let content: ItemContent
        let name: String
        let stepName: String
        switch tool {
        case .line:
            var look = Appearance()
            look.lineWidth = 3
            content = .line(LineData(startUnit: .zero, endUnit: CGPoint(x: 1, y: 1), arrow: false), look)
            name = "Line"
            stepName = "Draw Line"
        case .arrow:
            var look = Appearance()
            look.lineWidth = 3
            content = .line(LineData(startUnit: .zero, endUnit: CGPoint(x: 1, y: 1), arrow: true), look)
            name = "Arrow"
            stepName = "Draw Arrow"
        default:
            let kind = tool.shapeKind ?? .rectangle
            content = .shape(kind, Appearance())
            name = kind.title
            stepName = "Draw Shape"
        }
        beginStep(stepName)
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
        commitStep()
        setTool(.select)
    }

    /// Color pickers and steppers fire many times per second: one step until a short pause.
    func updateAppearance(_ id: UUID, _ change: (inout Appearance) -> Void) {
        updateAppearance([id], change)
    }

    /// Style change for one or several items (Properties panel). Items without a style
    /// (images, text) are skipped. All of them together are one "Change Style" step;
    /// rapid repeats on the same set of items merge (see performCoalesced).
    func updateAppearance(_ ids: Set<UUID>, _ change: (inout Appearance) -> Void) {
        let targets = items.indices.filter { ids.contains(items[$0].id) && items[$0].appearance != nil }
        guard !targets.isEmpty else { return }
        let key = "style-" + targets.map { items[$0].id.uuidString }.sorted().joined(separator: ",")
        performCoalesced("Change Style", key: key) {
            for i in targets {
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
        }
    }

    func setArrow(_ id: UUID, _ on: Bool) {
        setArrow([id], on)
    }

    /// Arrowhead on/off for all lines among `ids`, as one step.
    func setArrow(_ ids: Set<UUID>, _ on: Bool) {
        let targets = items.indices.filter {
            guard ids.contains(items[$0].id), case .line = items[$0].content else { return false }
            return true
        }
        guard !targets.isEmpty else { return }
        perform(on ? "Add Arrowhead" : "Remove Arrowhead") {
            for i in targets {
                if case .line(var data, let look) = items[i].content {
                    data.arrow = on
                    items[i].content = .line(data, look)
                }
            }
        }
    }

    /// Properties panel, Transform: position (top-left corner) and/or size of one or several
    /// items, in canvas points. nil = keep that value. Each item gets the given value.
    /// Changing only one side of an image keeps its aspect ratio (like the resize handle).
    /// Position changes are a "Move" step, size changes a "Resize" step; rapid repeats
    /// (stepper clicks) on the same items merge (see performCoalesced).
    func setFrame(_ ids: Set<UUID>, x: CGFloat? = nil, y: CGFloat? = nil,
                  width: CGFloat? = nil, height: CGFloat? = nil) {
        let targets = items.indices.filter { ids.contains(items[$0].id) }
        guard !targets.isEmpty else { return }
        let isResize = width != nil || height != nil
        let key = (isResize ? "size-" : "position-")
            + targets.map { items[$0].id.uuidString }.sorted().joined(separator: ",")

        performCoalesced(isResize ? "Resize" : "Move", key: key) {
            for i in targets {
                var f = items[i].frame
                let ratio = f.height > 0 ? f.width / f.height : 1
                let keepRatio: Bool = { if case .image = items[i].content { return true } else { return false } }()

                if let x { f.origin.x = x }
                if let y { f.origin.y = y }
                if let width {
                    f.size.width = max(1, width)
                    if keepRatio && height == nil { f.size.height = f.width / ratio }
                }
                if let height {
                    f.size.height = max(1, height)
                    if keepRatio && width == nil { f.size.width = f.height * ratio }
                }
                items[i].size = f.size
                items[i].center = CGPoint(x: f.midX, y: f.midY)
            }
        }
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
        perform("Delete") {
            items.removeAll { selection.contains($0.id) }
            selection = []
            let used = Set(items.compactMap(\.groupID))
            groups = groups.filter { used.contains($0.key) }
        }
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
        beginStep("Move")               // a plain click changes no item, so it records nothing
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
        commitStep()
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
                if isGroupExpanded(entry.id) {
                    for c in entry.children { rows.append(LayerRow(id: c, isGroup: false, groupID: entry.id)) }
                }
            } else {
                rows.append(LayerRow(id: entry.id, isGroup: false, groupID: nil))
            }
        }
        return rows
    }

    func isGroupExpanded(_ gid: UUID) -> Bool {
        !collapsedGroups.contains(gid)
    }

    func toggleGroupExpanded(_ gid: UUID) {
        if collapsedGroups.contains(gid) { collapsedGroups.remove(gid) } else { collapsedGroups.insert(gid) }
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
        beginStep("Reorder Layers"); defer { commitStep() }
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
        beginStep("Group"); defer { commitStep() }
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
        groups[gid] = ItemGroup(name: "Group \(groupCounter)")
        rebuild(from: result)
    }

    func ungroupSelection() {
        beginStep("Ungroup"); defer { commitStep() }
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
        beginStep("Change Layer Order"); defer { commitStep() }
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
        beginStep("Align"); defer { commitStep() }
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
        beginStep("Distribute"); defer { commitStep() }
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
