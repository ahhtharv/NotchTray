import SwiftUI

/// True hardware-notch extension shape with concave top "ears" that melt into the MacBook bezel,
/// or a symmetric floating rounded pill on external / non-notch / cursor-summoned displays.
struct NotchShape: Shape {
    var dockedToNotch: Bool
    var topEarRadius: CGFloat = 14
    var bottomRadius: CGFloat = 20

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topEarRadius, bottomRadius) }
        set {
            topEarRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        if !dockedToNotch {
            return RoundedRectangle(cornerRadius: bottomRadius, style: .continuous).path(in: rect)
        }

        let w = rect.width
        let h = rect.height
        let ear = min(topEarRadius, w * 0.15, h * 0.45)
        let br = min(bottomRadius, (w - ear * 2) * 0.45, h - ear)

        var path = Path()
        // Start at top-left outer tip of left concave ear.
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Flat top edge flush with the screen top bezel.
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        // Top-right concave ear curving inward down to the right body wall.
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - ear, y: rect.minY + ear),
            control: CGPoint(x: rect.maxX - ear, y: rect.minY)
        )
        // Right side wall down to bottom-right corner.
        path.addLine(to: CGPoint(x: rect.maxX - ear, y: rect.maxY - br))
        // Bottom-right rounded corner.
        path.addArc(
            center: CGPoint(x: rect.maxX - ear - br, y: rect.maxY - br),
            radius: br,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        // Bottom edge.
        path.addLine(to: CGPoint(x: rect.minX + ear + br, y: rect.maxY))
        // Bottom-left rounded corner.
        path.addArc(
            center: CGPoint(x: rect.minX + ear + br, y: rect.maxY - br),
            radius: br,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        // Left side wall up to left concave ear.
        path.addLine(to: CGPoint(x: rect.minX + ear, y: rect.minY + ear))
        // Top-left concave ear curving outward back to the top bezel.
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.minY),
            control: CGPoint(x: rect.minX + ear, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}
