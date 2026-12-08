// CanvasOverlays.swift
// Dot grid and snapping guides drawn over the canvas.

import SwiftUI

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
