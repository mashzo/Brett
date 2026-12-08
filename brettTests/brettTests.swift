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
