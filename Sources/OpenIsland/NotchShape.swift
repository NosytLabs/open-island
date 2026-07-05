import SwiftUI

/// Animatable Dynamic Island shape — matches DynamicNotchKit exactly.
///
/// Draws a pill silhouette with four quadratic curves:
///   - **topCornerRadius**: small (6pt) — nestles under the camera bezel
///   - **bottomCornerRadius**: larger (14pt compact, 22pt expanded) — smooth
///     transition from pill to expanded card
///
/// Both radii are wrapped in `AnimatablePair` so SwiftUI animates them
/// simultaneously during state transitions.
struct NotchShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat

    init(topCornerRadius: CGFloat, bottomCornerRadius: CGFloat) {
        self.topCornerRadius = topCornerRadius
        self.bottomCornerRadius = bottomCornerRadius
    }

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()

        // ═══════════ Top edge (flat) ═══════════
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // ┌─ Top-left ear (quad curve)
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + topCornerRadius, y: rect.minY + topCornerRadius),
            control: CGPoint(x: rect.minX + topCornerRadius, y: rect.minY)
        )

        // │ Left edge (straight down)
        path.addLine(to: CGPoint(x: rect.minX + topCornerRadius, y: rect.maxY - bottomCornerRadius))

        // └─ Bottom-left corner (quad curve)
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + topCornerRadius + bottomCornerRadius, y: rect.maxY),
            control: CGPoint(x: rect.minX + topCornerRadius, y: rect.maxY)
        )

        // ═══════════ Bottom edge ═══════════
        path.addLine(to: CGPoint(x: rect.maxX - topCornerRadius - bottomCornerRadius, y: rect.maxY))

        // └─ Bottom-right corner (quad curve)
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - topCornerRadius, y: rect.maxY - bottomCornerRadius),
            control: CGPoint(x: rect.maxX - topCornerRadius, y: rect.maxY)
        )

        // │ Right edge (straight up)
        path.addLine(to: CGPoint(x: rect.maxX - topCornerRadius, y: rect.minY + topCornerRadius))

        // ┌─ Top-right ear (quad curve)
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - topCornerRadius, y: rect.minY)
        )

        path.closeSubpath()
        return path
    }
}

// MARK: - Preview

#if DEBUG
struct NotchShape_Preview: View {
    var body: some View {
        VStack(spacing: 20) {
            NotchShape(topCornerRadius: 6, bottomCornerRadius: 14)
                .stroke(Color.white.opacity(0.3), lineWidth: 1)
                .background(Color.black)
                .frame(width: 260, height: 32)
            NotchShape(topCornerRadius: 12, bottomCornerRadius: 22)
                .stroke(Color.white.opacity(0.3), lineWidth: 1)
                .background(Color.black)
                .frame(width: 260, height: 112)
        }
        .padding(40)
        .background(Color.gray.opacity(0.3))
    }
}
#endif
