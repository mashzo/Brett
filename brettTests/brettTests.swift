// brettTests.swift
// Tests for DocumentChange: every action must be reversible
// ("do → apply inverted → exactly the state before").

import Testing
import AppKit
@testable import brett

@MainActor
struct DocumentChangeTests {

    // MARK: Helpers

    /// Model with four text items in a row (A at the back, D in front), all selected.
    private func makeModel() -> CanvasModel {
        let model = CanvasModel()
        for (i, text) in ["A", "B", "C", "D"].enumerated() {
            model.addText(text, atViewport: CGPoint(x: 100 + i * 300, y: 100 + i * 40))
        }
        model.selection = Set(model.items.map(\.id))
        return model
    }

    /// Runs `action`, records the change, then checks undo (inverted) and redo restore both states.
    private func expectReversible(_ model: CanvasModel, _ action: (CanvasModel) -> Void,
                                  sourceLocation: SourceLocation = #_sourceLocation) {
        let before = model.documentState
        let selectionBefore = model.selection
        action(model)
        let after = model.documentState
        let selectionAfter = model.selection

        guard let change = DocumentChange(from: before, to: after,
                                          selectionBefore: selectionBefore,
                                          selectionAfter: selectionAfter) else {
            Issue.record("Action did not change the document", sourceLocation: sourceLocation)
            return
        }

        model.apply(change.inverted)
        #expect(model.documentState == before, "undo", sourceLocation: sourceLocation)
        #expect(model.selection == selectionBefore, "undo selection", sourceLocation: sourceLocation)

        model.apply(change)
        #expect(model.documentState == after, "redo", sourceLocation: sourceLocation)
        #expect(model.selection == selectionAfter, "redo selection", sourceLocation: sourceLocation)
    }

    // MARK: Equality and diff

    @Test func imagesCompareByIdentity() {
        let a = NSImage(size: CGSize(width: 10, height: 10))
        let b = NSImage(size: CGSize(width: 10, height: 10))
        #expect(ItemContent.image(a) == ItemContent.image(a))
        #expect(ItemContent.image(a) != ItemContent.image(b))
    }

    @Test func noChangeGivesNil() {
        let model = makeModel()
        let state = model.documentState
        #expect(DocumentChange(from: state, to: state, selectionBefore: [], selectionAfter: []) == nil)
    }

    @Test func selectionAloneIsNoChange() {
        let model = makeModel()
        let state = model.documentState
        let all = Set(model.items.map(\.id))
        #expect(DocumentChange(from: state, to: state, selectionBefore: [], selectionAfter: all) == nil)
    }

    @Test func changeStoresOnlyTouchedItems() throws {
        let model = makeModel()
        let before = model.documentState
        let id = model.items[1].id
        model.setText("changed", for: id)
        let change = try #require(DocumentChange(from: before, to: model.documentState,
                                                 selectionBefore: [], selectionAfter: []))
        #expect(change.items.map(\.id) == [id])
        #expect(change.orderBefore == nil)
        #expect(change.groupsBefore == nil)
    }

    @Test func collapsingAGroupIsNotADocumentChange() throws {
        let model = makeModel()
        model.groupSelection()
        let before = model.documentState
        let gid = try #require(model.items.first?.groupID)
        model.toggleGroupExpanded(gid)
        #expect(model.documentState == before)
        #expect(model.visibleRows().count == 1)
    }

    // MARK: Every kind of action is reversible

    @Test func addText() {
        expectReversible(makeModel()) { $0.addText("New", atViewport: CGPoint(x: 50, y: 50)) }
    }

    @Test func addImage() {
        let image = NSImage(size: CGSize(width: 200, height: 100))
        expectReversible(makeModel()) {
            $0.addImage(image, name: "Test", atViewport: CGPoint(x: 400, y: 400))
        }
    }

    @Test func deleteSelectionInsideAGroup() {
        let model = makeModel()
        model.groupSelection()
        model.selection = [model.items[1].id, model.items[2].id]
        expectReversible(model) { $0.deleteSelection() }
    }

    @Test func deleteEverything() {
        expectReversible(makeModel()) { $0.deleteSelection() }
    }

    @Test func setText() {
        let model = makeModel()
        let id = model.items[0].id
        expectReversible(model) { $0.setText("Hello", for: id) }
    }

    @Test func move() {
        let model = makeModel()
        let id = model.items[0].id
        expectReversible(model) {
            $0.beginMove(clicked: id, extend: false)
            $0.updateMove(screenTranslation: CGSize(width: 123, height: 45))
            $0.endMove(clicked: id)
        }
    }

    @Test func resize() {
        let model = makeModel()
        let id = model.items[2].id
        expectReversible(model) {
            $0.beginResize(id)
            $0.updateResize(screenTranslation: CGSize(width: 80, height: 60))
            $0.endResize()
        }
    }

    @Test func drawShapeAndArrow() {
        let model = makeModel()
        expectReversible(model) { m in
            let id = m.beginDraw(.ellipse, atViewport: CGPoint(x: 10, y: 10))
            m.updateDraw(id, tool: .ellipse, from: CGPoint(x: 10, y: 10), to: CGPoint(x: 200, y: 150))
            m.finishDraw(id, tool: .ellipse, dragged: true)
        }
        expectReversible(model) { m in
            let id = m.beginDraw(.arrow, atViewport: CGPoint(x: 10, y: 10))
            m.updateDraw(id, tool: .arrow, from: CGPoint(x: 10, y: 10), to: CGPoint(x: 300, y: 20))
            m.finishDraw(id, tool: .arrow, dragged: true)
        }
    }

    @Test func appearanceAndArrowToggle() {
        let model = makeModel()
        let id = model.beginDraw(.arrow, atViewport: .zero)
        model.updateDraw(id, tool: .arrow, from: .zero, to: CGPoint(x: 100, y: 100))
        expectReversible(model) { $0.updateAppearance(id) { $0.lineWidth = 9 } }
        expectReversible(model) { $0.setArrow(id, false) }
    }

    @Test func align() {
        expectReversible(makeModel()) { $0.align(.top) }
    }

    @Test func distribute() {
        let model = makeModel()
        model.items[1].center.x += 170   // makeModel places items evenly; make the gaps uneven
        expectReversible(model) { $0.distribute(horizontal: true) }
    }

    @Test func layerOrder() {
        let model = makeModel()
        model.selection = [model.items[0].id]
        expectReversible(model) { $0.bringToFront() }
        expectReversible(model) { $0.sendBackward() }
    }

    @Test func layerDragReorder() {
        let model = makeModel()
        let id = model.items[3].id          // front item = first row in the panel
        expectReversible(model) { $0.moveLayer(id, toSlot: 4) }
    }

    @Test func groupAndUngroup() {
        let model = makeModel()
        model.selection = [model.items[0].id, model.items[2].id]
        expectReversible(model) { $0.groupSelection() }
        expectReversible(model) { $0.ungroupSelection() }
    }
}

// MARK: - Undo steps (transactions)

/// Checks that actions are grouped into the right undo steps.
@MainActor
struct UndoStepTests {

    /// Collects every finished step the model reports.
    private final class Recorder {
        var steps: [(change: DocumentChange, name: String)] = []
        var names: [String] { steps.map(\.name) }
    }

    /// Model with three text items, plus a recorder that only sees steps from now on.
    private func makeModel() -> (CanvasModel, Recorder) {
        let model = CanvasModel()
        for i in 0..<3 {
            model.addText("T\(i)", atViewport: CGPoint(x: 100 + i * 300, y: 100 + i * 50))
        }
        let recorder = Recorder()
        model.onCommit = { change, name in recorder.steps.append((change, name)) }
        return (model, recorder)
    }

    private func drawRectangle(_ model: CanvasModel) -> UUID {
        let id = model.beginDraw(.rectangle, atViewport: CGPoint(x: 10, y: 10))
        model.updateDraw(id, tool: .rectangle, from: CGPoint(x: 10, y: 10), to: CGPoint(x: 90, y: 90))
        model.finishDraw(id, tool: .rectangle, dragged: true)
        return id
    }

    // MARK: One-shot actions

    @Test func oneShotActionIsOneStep() {
        let (model, rec) = makeModel()
        model.selection = Set(model.items.map(\.id))
        model.align(.top)
        #expect(rec.names == ["Align"])
    }

    @Test func actionWithoutEffectRecordsNothing() {
        let (model, rec) = makeModel()
        model.selection = []
        model.groupSelection()
        model.align(.left)
        model.deleteSelection()
        #expect(rec.names.isEmpty)
    }

    @Test func severalImagesAreOneStep() {
        let (model, rec) = makeModel()
        model.perform("Add Images") {
            for i in 0..<3 {
                model.addImage(NSImage(size: CGSize(width: 50, height: 50)), name: "img\(i)",
                               atViewport: CGPoint(x: i * 30, y: i * 30), extend: i > 0)
            }
        }
        #expect(rec.names == ["Add Images"])
        #expect(rec.steps.first?.change.items.count == 3)
    }

    // MARK: Gestures

    @Test func dragIsOneStep() {
        let (model, rec) = makeModel()
        let id = model.items[0].id
        model.beginMove(clicked: id, extend: false)
        for x in stride(from: 5, through: 250, by: 5) {
            model.updateMove(screenTranslation: CGSize(width: x, height: x / 2))
        }
        model.endMove(clicked: id)
        #expect(rec.names == ["Move"])
    }

    @Test func clickWithoutDragRecordsNothing() {
        let (model, rec) = makeModel()
        let id = model.items[1].id
        model.beginMove(clicked: id, extend: false)
        model.endMove(clicked: id)
        #expect(rec.names.isEmpty)
        #expect(model.selection == [id])     // selecting still works
    }

    @Test func resizeIsOneStep() {
        let (model, rec) = makeModel()
        let id = model.items[2].id
        model.beginResize(id)
        for d in 1...20 { model.updateResize(screenTranslation: CGSize(width: d * 4, height: d * 3)) }
        model.endResize()
        #expect(rec.names == ["Resize"])
    }

    @Test func drawingIsOneStepAndAClickedLineIsNone() {
        let (model, rec) = makeModel()
        _ = drawRectangle(model)
        let line = model.beginDraw(.line, atViewport: .zero)
        model.finishDraw(line, tool: .line, dragged: false)   // a click: no line is created
        #expect(rec.names == ["Draw Shape"])
    }

    @Test func unfinishedGestureIsClosedByTheNextStep() {
        let (model, rec) = makeModel()
        let id = model.items[0].id
        model.beginMove(clicked: id, extend: false)
        model.updateMove(screenTranslation: CGSize(width: 100, height: 0))
        // endMove never arrives (e.g. a cancelled gesture)
        model.deleteSelection()
        #expect(rec.names == ["Move", "Delete"])
    }

    /// Bug: the double-click that starts editing also began a move whose end never arrived.
    /// The next real drag then skipped recording its "Move".
    @Test func doubleClickToEditDoesNotSwallowTheNextMove() {
        let (model, rec) = makeModel()
        let id = model.items[0].id
        model.beginMove(clicked: id, extend: false)      // press of the double-click, never ended
        model.beginEditing(id)
        #expect(!model.isMoving)
        model.setText("Hello", for: id)
        model.endEditing()

        model.beginMove(clicked: id, extend: false)      // a normal drag afterwards
        model.updateMove(screenTranslation: CGSize(width: 100, height: 0))
        model.endMove(clicked: id)
        #expect(rec.names == ["Typing", "Move"])
    }

    /// The user's report: new text box, type, double-click straight into another box, type,
    /// then drag. Events in the order the UI sends them (each press of a double-click
    /// starts a move; the second one is cancelled by the double-click).
    @Test func typingInANewBoxThenSwitchingToAnotherBox() {
        let (model, rec) = makeModel()
        let other = model.items[0].id
        model.addText(atViewport: CGPoint(x: 500, y: 500))
        let new = model.items[model.items.count - 1].id
        model.setText("Hello", for: new)

        model.beginMove(clicked: other, extend: false)   // first press (ends editing of `new`)
        model.endMove(clicked: other)
        model.beginMove(clicked: other, extend: false)   // second press
        model.beginEditing(other)                       // double-click recognized
        model.endMove(clicked: other)                   // may arrive late, or never
        model.setText("World", for: other)
        model.endEditing()

        model.beginMove(clicked: other, extend: false)
        model.updateMove(screenTranslation: CGSize(width: 50, height: 0))
        model.endMove(clicked: other)

        #expect(rec.names == ["Add Text", "Typing", "Move"])
        #expect(model.history.position == model.history.steps.count)   // nothing undone
    }

    @Test func textLayerNameIsTheFullTextOnOneLine() {
        let (model, _) = makeModel()
        let id = model.items[0].id
        let long = String(repeating: "word ", count: 20) + "\nsecond line"
        model.setText(long, for: id)
        let name = model.item(id)?.displayName ?? ""
        #expect(name.hasSuffix("word second line"))
        #expect(!name.contains("\n"))
        #expect(name.count > 28)
    }

    // MARK: Rapid repeats (color picker, stepper)

    @Test func styleChangesAreMergedUntilCommitted() {
        let (model, rec) = makeModel()
        let id = drawRectangle(model)
        for w in 1...10 { model.updateAppearance(id) { $0.lineWidth = CGFloat(w) } }
        #expect(rec.names == ["Draw Shape"])                  // still open
        model.commitPendingChanges()
        #expect(rec.names == ["Draw Shape", "Change Style"])
    }

    @Test func styleStepEndsAfterAPause() async throws {
        let (model, rec) = makeModel()
        let id = drawRectangle(model)
        model.updateAppearance(id) { $0.lineWidth = 7 }
        model.updateAppearance(id) { $0.lineWidth = 8 }
        try await Task.sleep(for: .milliseconds(900))
        #expect(rec.names == ["Draw Shape", "Change Style"])
    }

    @Test func otherActionEndsStyleStep() {
        let (model, rec) = makeModel()
        let id = drawRectangle(model)
        model.updateAppearance(id) { $0.lineWidth = 5 }
        model.deleteSelection()
        #expect(rec.names == ["Draw Shape", "Change Style", "Delete"])
    }

    // MARK: Text editing

    @Test func newTextAndTypingIsOneStep() throws {
        let (model, rec) = makeModel()
        model.addText(atViewport: CGPoint(x: 500, y: 500))
        let id = try #require(model.editingID)
        model.setText("H", for: id)
        model.setText("Hi", for: id)
        model.endEditing()
        #expect(rec.names == ["Add Text"])
        let added = try #require(rec.steps.first?.change.items.first?.after)
        #expect(added.content == .text("Hi"))
    }

    @Test func emptyNewTextRecordsNothing() {
        let (model, rec) = makeModel()
        model.addText(atViewport: CGPoint(x: 500, y: 500))
        model.endEditing()
        #expect(rec.names.isEmpty)
        #expect(model.items.count == 3)
    }

    @Test func editingExistingTextIsOneStep() {
        let (model, rec) = makeModel()
        let id = model.items[0].id
        model.beginEditing(id)
        model.setText("T0 a", for: id)
        model.setText("T0 ab", for: id)
        model.endEditing()
        #expect(rec.names == ["Typing"])
    }

    @Test func actionWhileTypingSplitsTheSteps() {
        let (model, rec) = makeModel()
        let id = model.items[0].id
        model.selection = [id]
        model.beginEditing(id)
        model.setText("x", for: id)
        model.bringToFront()                // e.g. ⌥⌘] from the menu while typing
        model.setText("xy", for: id)
        model.endEditing()
        #expect(rec.names == ["Typing", "Change Layer Order", "Typing"])
    }

    // MARK: The whole history

    /// Many different actions, then undo all of them backwards and redo them forwards.
    @Test func undoingEverythingRestoresTheStart() throws {
        let (model, rec) = makeModel()
        let start = model.documentState
        let ids = model.items.map(\.id)

        model.selection = Set(ids)
        model.align(.top)
        model.groupSelection()
        model.beginMove(clicked: ids[0], extend: false)
        model.updateMove(screenTranslation: CGSize(width: 40, height: 60))
        model.endMove(clicked: ids[0])
        let rect = drawRectangle(model)
        model.updateAppearance(rect) { $0.lineWidth = 12 }
        model.moveLayer(rect, toSlot: 2)
        model.addText(atViewport: CGPoint(x: 50, y: 400))
        let text = try #require(model.editingID)
        model.setText("note", for: text)
        model.endEditing()
        model.selection = [ids[1]]
        model.deleteSelection()
        model.selection = Set(ids)
        model.ungroupSelection()
        let end = model.documentState

        #expect(rec.steps.count >= 9)
        for step in rec.steps.reversed() { model.apply(step.change.inverted) }
        #expect(model.documentState == start)
        for step in rec.steps { model.apply(step.change) }
        #expect(model.documentState == end)
    }
}

// MARK: - Undo / Redo through the UndoManager

@MainActor
struct UndoRedoTests {

    /// Three text items; the history starts empty after setup.
    private func makeModel() -> CanvasModel {
        let model = CanvasModel()
        for i in 0..<3 {
            model.addText("T\(i)", atViewport: CGPoint(x: 100 + i * 300, y: 100 + i * 50))
        }
        model.clearHistory()
        return model
    }

    @Test func undoAndRedoOneAction() {
        let model = makeModel()
        model.selection = Set(model.items.map(\.id))
        let before = model.documentState
        model.align(.top)
        let after = model.documentState

        #expect(model.canUndo)
        #expect(model.history.undoName == "Align")
        model.undo()
        #expect(model.documentState == before)
        #expect(model.canRedo)
        #expect(model.history.redoName == "Align")
        model.redo()
        #expect(model.documentState == after)
    }

    @Test func undoRestoresSelection() {
        let model = makeModel()
        let ids = model.items.map(\.id)
        model.selection = [ids[0], ids[1]]
        model.deleteSelection()
        #expect(model.selection.isEmpty)
        model.undo()
        #expect(model.selection == [ids[0], ids[1]])
    }

    @Test func twoStepsInARowAreTwoUndos() {
        let model = makeModel()
        model.selection = Set(model.items.map(\.id))
        let start = model.documentState
        model.align(.top)
        let afterAlign = model.documentState
        model.groupSelection()
        model.undo()
        #expect(model.documentState == afterAlign)
        model.undo()
        #expect(model.documentState == start)
        #expect(!model.canUndo)
    }

    @Test func newActionAfterUndoClearsRedo() {
        let model = makeModel()
        model.selection = Set(model.items.map(\.id))
        model.align(.top)
        model.undo()
        #expect(model.canRedo)
        model.align(.left)
        #expect(!model.canRedo)
    }

    @Test func undoWhileTypingUndoesTheTyping() throws {
        let model = makeModel()
        let id = model.items[0].id
        let before = model.documentState
        model.beginEditing(id)
        model.setText("changed", for: id)
        model.undo()                          // editing ends, the typing is undone
        #expect(model.editingID == nil)
        #expect(model.documentState == before)
    }

    @Test func undoAPendingStyleChange() {
        let model = makeModel()
        let id = model.beginDraw(.rectangle, atViewport: .zero)
        model.updateDraw(id, tool: .rectangle, from: .zero, to: CGPoint(x: 80, y: 80))
        model.finishDraw(id, tool: .rectangle, dragged: true)
        let drawn = model.documentState
        for w in 1...5 { model.updateAppearance(id) { $0.lineWidth = CGFloat(w) } }
        model.undo()                          // the style step is still open: it is closed, then undone
        #expect(model.documentState == drawn)
        model.undo()
        #expect(model.item(id) == nil)
    }

    @Test func undoEverythingAndRedoEverything() throws {
        let model = makeModel()
        let start = model.documentState
        let ids = model.items.map(\.id)

        model.selection = Set(ids)
        model.align(.top)
        model.groupSelection()
        model.beginMove(clicked: ids[0], extend: false)
        model.updateMove(screenTranslation: CGSize(width: 40, height: 60))
        model.endMove(clicked: ids[0])
        model.addText(atViewport: CGPoint(x: 50, y: 400))
        let text = try #require(model.editingID)
        model.setText("note", for: text)
        model.endEditing()
        model.selection = [ids[1]]
        model.deleteSelection()
        let end = model.documentState

        var undos = 0
        while model.canUndo { model.undo(); undos += 1 }
        #expect(undos == 5)
        #expect(model.documentState == start)
        while model.canRedo { model.redo() }
        #expect(model.documentState == end)
    }
}

// MARK: - History panel (list of steps, jumping)

@MainActor
struct HistoryTests {

    /// Three text items, empty history; then three named steps: Align, Group, Delete.
    private func makeModel() -> CanvasModel {
        let model = CanvasModel()
        for i in 0..<3 {
            model.addText("T\(i)", atViewport: CGPoint(x: 100 + i * 300, y: 100 + i * 50))
        }
        model.clearHistory()
        model.selection = Set(model.items.map(\.id))
        model.align(.top)
        model.groupSelection()
        model.selection = [model.items[0].id]
        model.deleteSelection()
        return model
    }

    @Test func listsStepsInOrder() {
        let model = makeModel()
        #expect(model.history.steps.map(\.name) == ["Align", "Group", "Delete"])
        #expect(model.history.position == 3)
    }

    @Test func undoMovesThePositionAndKeepsTheStep() {
        let model = makeModel()
        model.undo()
        #expect(model.history.position == 2)
        #expect(model.history.steps.count == 3)     // still listed, shown dimmed
        model.redo()
        #expect(model.history.position == 3)
    }

    @Test func jumpBackAndForward() throws {
        let model = makeModel()
        let end = model.documentState
        let firstStep = try #require(model.history.steps.first)

        model.jumpInHistory(to: nil)                // "Start"
        #expect(model.history.position == 0)
        let start = model.documentState

        model.jumpInHistory(to: firstStep.id)       // right after "Align"
        #expect(model.history.position == 1)

        model.jumpInHistory(to: model.history.steps.last?.id)
        #expect(model.history.position == 3)
        #expect(model.documentState == end)

        model.jumpInHistory(to: nil)
        #expect(model.documentState == start)
    }

    @Test func newActionAfterJumpDropsUndoneSteps() throws {
        let model = makeModel()
        let firstStep = try #require(model.history.steps.first)
        model.jumpInHistory(to: firstStep.id)
        model.selection = Set(model.items.map(\.id))
        model.align(.left)
        #expect(model.history.steps.map(\.name) == ["Align", "Align"])
        #expect(model.history.position == 2)
        #expect(!model.canRedo)
    }

    @Test func menuTitlesUseTheStepNames() {
        let model = makeModel()
        #expect(model.undoMenuTitle.contains("Delete"))
        model.undo()
        #expect(model.redoMenuTitle.contains("Delete"))
        model.clearHistory()
        #expect(!model.canUndo && !model.canRedo)
    }
}

// MARK: - Properties panel (style of several items at once)

@MainActor
struct PropertiesTests {

    private func draw(_ model: CanvasModel, _ tool: Tool, at x: CGFloat) -> UUID {
        let id = model.beginDraw(tool, atViewport: CGPoint(x: x, y: 10))
        model.updateDraw(id, tool: tool, from: CGPoint(x: x, y: 10), to: CGPoint(x: x + 80, y: 90))
        model.finishDraw(id, tool: tool, dragged: true)
        return id
    }

    private func look(_ model: CanvasModel, _ id: UUID) -> Appearance? {
        model.item(id)?.appearance
    }

    @Test func styleOfSeveralItemsIsOneStep() {
        let model = CanvasModel()
        let a = draw(model, .rectangle, at: 10)
        let b = draw(model, .ellipse, at: 200)
        let line = draw(model, .line, at: 400)
        model.addText("note", atViewport: CGPoint(x: 600, y: 10))
        let text = model.items[model.items.count - 1].id
        let stepsBefore = model.history.steps.count
        let widthsBefore = [a, b, line].map { look(model, $0)?.lineWidth }

        for w in 1...5 { model.updateAppearance([a, b, line, text]) { $0.lineWidth = CGFloat(w) } }
        model.commitPendingChanges()

        #expect(model.history.steps.count == stepsBefore + 1)     // merged into one step
        #expect(model.history.undoName == "Change Style")
        #expect([a, b, line].allSatisfy { look(model, $0)?.lineWidth == 5 })
        model.undo()
        #expect([a, b, line].map { look(model, $0)?.lineWidth } == widthsBefore)
    }

    @Test func styleChangeWithoutStyledItemsRecordsNothing() {
        let model = CanvasModel()
        model.addText("note", atViewport: CGPoint(x: 10, y: 10))
        let text = model.items[0].id
        let stepsBefore = model.history.steps.count
        model.updateAppearance([text]) { $0.lineWidth = 9 }
        model.commitPendingChanges()
        #expect(model.history.steps.count == stepsBefore)
    }

    @Test func arrowheadForSeveralLinesIsOneStep() {
        let model = CanvasModel()
        let l1 = draw(model, .line, at: 10)
        let l2 = draw(model, .arrow, at: 200)
        let rect = draw(model, .rectangle, at: 400)
        let stepsBefore = model.history.steps.count

        model.setArrow([l1, l2, rect], true)
        #expect(model.history.steps.count == stepsBefore + 1)
        #expect(model.history.undoName == "Add Arrowhead")
        for id in [l1, l2] {
            guard case .line(let data, _)? = model.item(id)?.content else { Issue.record("not a line"); continue }
            #expect(data.arrow)
        }
        model.undo()
        guard case .line(let data, _)? = model.item(l1)?.content else { Issue.record("not a line"); return }
        #expect(!data.arrow)
    }

    @Test func transformPositionAndSize() {
        let model = CanvasModel()
        let a = draw(model, .rectangle, at: 10)
        let b = draw(model, .ellipse, at: 200)
        let before = model.documentState

        model.setFrame([a, b], x: 300)
        model.commitPendingChanges()
        #expect(model.history.undoName == "Move")
        #expect(model.item(a)?.frame.minX == 300 && model.item(b)?.frame.minX == 300)
        let heightA = model.item(a)?.frame.height

        model.setFrame([a], width: 500)
        model.commitPendingChanges()
        #expect(model.history.undoName == "Resize")
        #expect(model.item(a)?.frame.width == 500)
        #expect(model.item(a)?.frame.minX == 300)              // top-left corner stays
        #expect(model.item(a)?.frame.height == heightA)        // shapes resize freely

        model.undo()
        model.undo()
        #expect(model.documentState == before)
    }

    @Test func transformStepperClicksMergeIntoOneStep() {
        let model = CanvasModel()
        let a = draw(model, .rectangle, at: 10)
        let steps = model.history.steps.count
        for h in [100, 101, 102] { model.setFrame([a], height: CGFloat(h)) }
        model.commitPendingChanges()
        #expect(model.history.steps.count == steps + 1)
    }

    @Test func transformKeepsImageAspectRatio() {
        let model = CanvasModel()
        model.perform("Add Image") {
            model.items.append(CanvasItem(name: "photo.jpg", content: .image(NSImage(size: NSSize(width: 4, height: 2))),
                                          center: CGPoint(x: 100, y: 50), size: CGSize(width: 200, height: 100)))
        }
        let id = model.items[0].id
        model.setFrame([id], width: 400)
        #expect(model.item(id)?.frame.size == CGSize(width: 400, height: 200))
        model.setFrame([id], height: 50)
        #expect(model.item(id)?.frame.size == CGSize(width: 100, height: 50))
    }

    @Test func panelOrder() {
        #expect(PanelOrder.standard == [.properties, .history, .layers])
        #expect(PanelOrder.decode("") == PanelOrder.standard)
        #expect(PanelOrder.decode("layers,bogus,history,layers") == [.layers, .history, .properties])
        #expect(PanelOrder.decode(PanelOrder.encode([.history, .layers, .properties])) == [.history, .layers, .properties])
        #expect(PanelOrder.moving(.history, by: -1, in: PanelOrder.standard) == [.history, .properties, .layers])
        #expect(PanelOrder.moving(.properties, by: -1, in: PanelOrder.standard) == PanelOrder.standard)
        #expect(PanelOrder.moving(.layers, by: 1, in: PanelOrder.standard) == PanelOrder.standard)
    }
}
