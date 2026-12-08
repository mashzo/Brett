// DocumentChange.swift
// One recorded change of the document, as plain data. Basis for Undo/Redo
// (and later for saving and collaboration).

import SwiftUI

/// The part of the model that is saved and undoable: items (in layer order) and groups.
struct DocumentState: Equatable {
    var items: [CanvasItem]
    var groups: [UUID: ItemGroup]
}

/// What happened to one item. `before == nil` means it was added, `after == nil` means it was removed.
struct ItemChange: Equatable {
    let id: UUID
    var before: CanvasItem?
    var after: CanvasItem?
}

/// Difference between two document states. Only touched items are stored,
/// so a change stays small even on a board with hundreds of images.
struct DocumentChange: Equatable {
    var items: [ItemChange]
    /// Layer order (item IDs, back to front). Only stored when it changed.
    var orderBefore: [UUID]?
    var orderAfter: [UUID]?
    /// All groups. Only stored when they changed (the dictionary is small).
    var groupsBefore: [UUID: ItemGroup]?
    var groupsAfter: [UUID: ItemGroup]?
    /// Selection is UI state, but restoring it on undo shows the user what changed.
    var selectionBefore: Set<UUID>
    var selectionAfter: Set<UUID>

    /// Compares two states. Returns nil if the document did not change
    /// (a selection change alone is not an undo step).
    init?(from before: DocumentState, to after: DocumentState,
          selectionBefore: Set<UUID>, selectionAfter: Set<UUID>) {
        let oldByID = Dictionary(uniqueKeysWithValues: before.items.map { ($0.id, $0) })
        let newByID = Dictionary(uniqueKeysWithValues: after.items.map { ($0.id, $0) })

        var changes: [ItemChange] = []
        for old in before.items where newByID[old.id] != old {
            changes.append(ItemChange(id: old.id, before: old, after: newByID[old.id]))
        }
        for new in after.items where oldByID[new.id] == nil {
            changes.append(ItemChange(id: new.id, before: nil, after: new))
        }

        let oldOrder = before.items.map(\.id)
        let newOrder = after.items.map(\.id)
        let orderChanged = oldOrder != newOrder
        let groupsChanged = before.groups != after.groups

        guard !changes.isEmpty || orderChanged || groupsChanged else { return nil }

        items = changes
        orderBefore = orderChanged ? oldOrder : nil
        orderAfter = orderChanged ? newOrder : nil
        groupsBefore = groupsChanged ? before.groups : nil
        groupsAfter = groupsChanged ? after.groups : nil
        self.selectionBefore = selectionBefore
        self.selectionAfter = selectionAfter
    }

    /// The same change, backwards (undo = apply the inverted change).
    var inverted: DocumentChange {
        var c = self
        c.items = items.map { ItemChange(id: $0.id, before: $0.after, after: $0.before) }
        c.orderBefore = orderAfter
        c.orderAfter = orderBefore
        c.groupsBefore = groupsAfter
        c.groupsAfter = groupsBefore
        c.selectionBefore = selectionAfter
        c.selectionAfter = selectionBefore
        return c
    }
}

extension CanvasModel {
    /// Snapshot of the document. Cheap: arrays are copy-on-write and images are shared references.
    var documentState: DocumentState {
        DocumentState(items: items, groups: groups)
    }

    /// Applies a change in the "after" direction. For undo, pass `change.inverted`.
    func apply(_ change: DocumentChange) {
        var byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        for c in change.items { byID[c.id] = c.after }

        if let order = change.orderAfter {
            items = order.compactMap { byID[$0] }
        } else {
            items = items.compactMap { byID[$0.id] }
        }
        if let g = change.groupsAfter { groups = g }

        selection = change.selectionAfter.filter { byID[$0] != nil }
        if let e = editingID, byID[e] == nil { editingID = nil }
    }
}
