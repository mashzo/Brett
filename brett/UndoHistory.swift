// UndoHistory.swift
// The board's undo history: a list of steps plus "where we are now".
// One list feeds the Edit menu, ⌘Z / ⇧⌘Z and the History panel.

import Foundation

/// One finished user action.
struct HistoryStep: Identifiable {
    let id = UUID()
    let name: String
    let change: DocumentChange
}

struct UndoHistory {
    private(set) var steps: [HistoryStep] = []
    /// Number of steps currently applied. `steps[position...]` are undone (they can be redone).
    /// 0 = the board as it was before the first step ("Start").
    private(set) var position = 0

    var canUndo: Bool { position > 0 }
    var canRedo: Bool { position < steps.count }
    var undoName: String? { canUndo ? steps[position - 1].name : nil }
    var redoName: String? { canRedo ? steps[position].name : nil }

    /// A new step. Undone steps are dropped first, as in every editor:
    /// after undoing, doing something new starts a new branch.
    mutating func record(_ change: DocumentChange, name: String) {
        steps.removeSubrange(position...)
        steps.append(HistoryStep(name: name, change: change))
        position = steps.count
    }

    /// Moves one step back and returns the change to apply (the inverted step).
    mutating func stepBack() -> DocumentChange? {
        guard canUndo else { return nil }
        position -= 1
        return steps[position].change.inverted
    }

    /// Moves one step forward and returns the change to apply.
    mutating func stepForward() -> DocumentChange? {
        guard canRedo else { return nil }
        position += 1
        return steps[position - 1].change
    }

    mutating func removeAll() {
        steps = []
        position = 0
    }
}
