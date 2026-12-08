// ShapeViews.swift

import SwiftUI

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
