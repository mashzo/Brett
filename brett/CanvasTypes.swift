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
