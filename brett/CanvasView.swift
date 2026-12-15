// CanvasView.swift  (Prototyp v3)
// Ziel: macOS 14+ (wegen @Observable)

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Canvas

struct CanvasView: View {
    var model: CanvasModel

    @State private var marquee: CGRect?
    @State private var marqueeActive = false
    @State private var marqueeBase: Set<UUID> = []
    @State private var panStart: CGPoint?
    @State private var drawingID: UUID?
    @State private var drawDragged = false
    /// Falls back to false whenever the tool drag ends, even if it was cancelled
    /// and `onEnded` never ran. Then the drag is finished from `onChange`.
    @GestureState private var toolDragActive = false
    @State private var monitorInstalled = false
    @State private var isTargeted = false
    @FocusState private var canvasFocused: Bool
    @Environment(\.undoManager) private var windowUndoManager

    /// Panel order, left to right (see PanelOrder). UI state, remembered across launches.
    @AppStorage("panelOrder") private var panelOrderText = PanelOrder.encode(PanelOrder.standard)

    init(model: CanvasModel) {
        self.model = model
    }

    // MARK: Panels

    private func expandedBinding(_ panel: PanelID) -> Binding<Bool> {
        switch panel {
        case .properties: Binding(get: { model.propertiesExpanded }, set: { model.propertiesExpanded = $0 })
        case .history: Binding(get: { model.historyExpanded }, set: { model.historyExpanded = $0 })
        case .layers: Binding(get: { model.layersExpanded }, set: { model.layersExpanded = $0 })
        }
    }

    private func title(_ panel: PanelID) -> String {
        switch panel {
        case .properties: String(localized: "Properties")
        case .history: String(localized: "History")
        case .layers: String(localized: "Layers")
        }
    }

    private func shortcut(_ panel: PanelID) -> String {
        switch panel {
        case .properties: "⌘I"
        case .history: "⌘Y"
        case .layers: "⌘L"
        }
    }

    @ViewBuilder
    private func sidebarPanel(_ panel: PanelID) -> some View {
        switch panel {
        case .properties:
            SidebarPanel(title: title(panel), shortcut: shortcut(panel), isExpanded: expandedBinding(panel),
                         widthKey: "propertiesSidebarWidth", arrange: arrangeActions(panel)) {
                PropertiesPanel(model: model)
            }
        case .history:
            SidebarPanel(title: title(panel), count: model.history.steps.count, shortcut: shortcut(panel),
                         isExpanded: expandedBinding(panel),
                         widthKey: "historySidebarWidth", arrange: arrangeActions(panel)) {
                HistoryPanel(model: model)
            }
        case .layers:
            SidebarPanel(title: title(panel), count: model.items.count, shortcut: shortcut(panel),
                         isExpanded: expandedBinding(panel),
                         widthKey: "layersSidebarWidth", arrange: arrangeActions(panel)) {
                LayersPanel(model: model)
            }
        }
    }

    /// Collapsed panels as folder tabs, stacked top to bottom in panel order.
    private func tabColumn(_ panels: [PanelID]) -> some View {
        VStack(spacing: 6) {
            ForEach(panels, id: \.self) { panel in
                PanelTab(title: title(panel), shortcut: shortcut(panel), arrange: arrangeActions(panel)) {
                    expandedBinding(panel).wrappedValue = true
                }
                .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .frame(width: PanelTab.width + 4, alignment: .trailing)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .leading) {
            Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
        }
    }

    private func arrangeActions(_ panel: PanelID) -> PanelArrangeActions {
        let order = PanelOrder.decode(panelOrderText)
        func move(_ offset: Int) -> (() -> Void)? {
            let moved = PanelOrder.moving(panel, by: offset, in: order)
            guard moved != order else { return nil }
            return { panelOrderText = PanelOrder.encode(moved) }
        }
        return PanelArrangeActions(moveLeft: move(-1), moveRight: move(1),
                                   reset: { panelOrderText = PanelOrder.encode(PanelOrder.standard) })
    }

    var body: some View {
        HStack(spacing: 0) {
            canvas
            // Default order: canvas | Properties | History | Layers. Right-click a panel's
            // title or tab to move it. Open panels sit side by side; collapsed ones become
            // tabs in one column at the right edge.
            let order = PanelOrder.decode(panelOrderText)
            let open = order.filter { expandedBinding($0).wrappedValue }
            let collapsed = order.filter { !expandedBinding($0).wrappedValue }
            ForEach(open, id: \.self) { panel in
                sidebarPanel(panel)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            if !collapsed.isEmpty {
                tabColumn(collapsed)
                    .transition(.move(edge: .trailing))
            }
        }
        // Smooth open/close of the panels, however they are toggled (click, menu, shortcut).
        .animation(.easeInOut(duration: 0.25), value: model.propertiesExpanded)
        .animation(.easeInOut(duration: 0.25), value: model.historyExpanded)
        .animation(.easeInOut(duration: 0.25), value: model.layersExpanded)
        .animation(.easeInOut(duration: 0.25), value: panelOrderText)
        .preferredColorScheme(.light)   // remove this line if the app should follow the system appearance
        .toolbar {
            ToolbarItemGroup {
                Toggle(isOn: Binding(get: { model.snapToGrid }, set: { model.snapToGrid = $0 })) {
                    Label("Snap to Grid", systemImage: "grid")
                }
                .toggleStyle(.button)
                .help("Snap to Grid (⌘')")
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
            importFileURLs(from: providers, near: location)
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
            // The window's history only holds keystrokes of the text field being edited.
            // Clear it so ⌘Z in the next text field never reaches a field that is gone.
            windowUndoManager?.removeAllActions()
        }
        .onChange(of: toolDragActive) { _, active in if !active { finishToolDrag() } }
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
            .updating($toolDragActive) { _, active, _ in active = true }
            .onChanged { value in
                drawDragged = hypot(value.translation.width, value.translation.height) > 3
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
                drawDragged = hypot(value.translation.width, value.translation.height) > 3
                finishToolDrag()
            }
    }

    /// Runs on a normal end and when the drag was cancelled (see `toolDragActive`).
    private func finishToolDrag() {
        if let id = drawingID {
            model.finishDraw(id, tool: model.effectiveTool, dragged: drawDragged)
        }
        drawingID = nil
        panStart = nil
        drawDragged = false
    }

    // MARK: Import (Drop, Paste, Dialog)

    /// Something pasted or dropped, after loading.
    private enum Imported {
        case file(URL)
        case image(NSImage)
        case text(String)
    }

    /// Loads all providers first, then adds everything in ONE undo step.
    /// The index keeps the 30 pt offset per provider, as before.
    private func importFileURLs(from providers: [NSItemProvider], near point: CGPoint) {
        Task {
            var loaded: [(index: Int, url: URL)] = []
            for (index, provider) in providers.enumerated() {
                if let url = await Self.loadFileURL(provider) { loaded.append((index, url)) }
            }
            model.perform(loaded.count == 1 ? "Add Image" : "Add Images") {
                for (index, url) in loaded {
                    model.addImage(from: url, atViewport: Self.shifted(point, index), extend: index > 0)
                }
            }
        }
    }

    private func paste(_ providers: [NSItemProvider]) {
        let base = model.cursor
        Task {
            var loaded: [(index: Int, thing: Imported)] = []
            for (index, provider) in providers.enumerated() {
                if let thing = await Self.load(provider) { loaded.append((index, thing)) }
            }
            model.perform("Paste") {
                for (index, thing) in loaded {
                    let point = Self.shifted(base, index)
                    switch thing {
                    case .file(let url):
                        model.addImage(from: url, atViewport: point, extend: index > 0)
                    case .image(let image):
                        model.addImage(image, name: "Pasted Image", atViewport: point, extend: index > 0)
                    case .text(let string):
                        model.addText(string, atViewport: point)
                    }
                }
            }
        }
    }

    private static func shifted(_ p: CGPoint, _ index: Int) -> CGPoint {
        CGPoint(x: p.x + CGFloat(index) * 30, y: p.y + CGFloat(index) * 30)
    }

    // Loading happens on background threads, so these helpers are not tied to the main actor.

    nonisolated private static func load(_ provider: NSItemProvider) async -> Imported? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            return await loadFileURL(provider).map { .file($0) }
        } else if provider.canLoadObject(ofClass: NSImage.self) {
            return await withCheckedContinuation { cont in
                _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                    cont.resume(returning: (object as? NSImage).map { .image($0) })
                }
            }
        } else if provider.canLoadObject(ofClass: String.self) {
            return await withCheckedContinuation { cont in
                _ = provider.loadObject(ofClass: String.self) { string, _ in
                    guard let string, !string.isEmpty else { return cont.resume(returning: nil) }
                    cont.resume(returning: .text(string))
                }
            }
        }
        return nil
    }

    nonisolated private static func loadFileURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                cont.resume(returning: (data as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) })
            }
        }
    }

    private func openImagePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        // begin instead of runModal: a modal loop blocks clicks on the canvas afterwards
        panel.begin { response in
            guard response == .OK else { return }
            let c = model.viewportCenter
            model.perform(panel.urls.count == 1 ? "Add Image" : "Add Images") {
                for (i, url) in panel.urls.enumerated() {
                    model.addImage(from: url,
                                   atViewport: CGPoint(x: c.x + CGFloat(i) * 30, y: c.y + CGFloat(i) * 30),
                                   extend: i > 0)
                }
            }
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
              !(event.window?.firstResponder is NSTextView),   // typing in a field (e.g. Properties)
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
            Text("\(model.items.count) items")
            Button("Reset") {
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

#Preview {
    CanvasView(model: CanvasModel()).frame(width: 1100, height: 700)
}
