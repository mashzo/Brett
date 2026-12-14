// CanvasTypes.swift
// Value types used by the canvas model and views.

import SwiftUI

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
        case .rectangle: return "Rectangle"
        case .roundedRectangle: return "Rounded Rectangle"
        case .ellipse: return "Ellipse"
        case .triangle: return "Triangle"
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

struct Appearance: Equatable {
    var fill: Color = Color(white: 0.85)
    var stroke: Color = Color(white: 0.12)
    var lineWidth: CGFloat = 2
}

/// Eine Linie liegt in einem Rahmen. Start und Ende sind relativ zu diesem Rahmen (0...1),
/// dadurch lassen sich Linien wie alle anderen Items verschieben, skalieren und ausrichten.
struct LineData: Equatable {
    var startUnit: CGPoint
    var endUnit: CGPoint
    var arrow: Bool
}

enum ItemContent: Equatable {
    case image(NSImage)
    case text(String)
    case shape(ShapeKind, Appearance)
    case line(LineData, Appearance)

    /// Images compare by identity (same NSImage object), which is cheap and enough
    /// to detect changes: editing never mutates an image, it only replaces it.
    static func == (lhs: ItemContent, rhs: ItemContent) -> Bool {
        switch (lhs, rhs) {
        case (.image(let a), .image(let b)): return a === b
        case (.text(let a), .text(let b)): return a == b
        case (.shape(let k1, let a1), .shape(let k2, let a2)): return k1 == k2 && a1 == a2
        case (.line(let d1, let a1), .line(let d2, let a2)): return d1 == d2 && a1 == a2
        default: return false
        }
    }
}

/// Ein Element auf der Canvas. Die Reihenfolge im Array = Ebenen-Reihenfolge
/// (letztes Element liegt ganz vorne).
struct CanvasItem: Identifiable, Equatable {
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
            // Full text on one line, like a file name; the panel cuts it off with "…".
            let oneLine = trimmed.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            return trimmed.isEmpty ? "Text" : oneLine
        case .shape(let kind, _):
            return kind.title
        case .line(let data, _):
            return data.arrow ? "Arrow" : "Line"
        }
    }
}

/// Document data of a group. Whether it is expanded in the layers panel is UI state
/// (`CanvasModel.collapsedGroups`), so it is not saved and not undoable.
struct ItemGroup: Equatable {
    var name: String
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
