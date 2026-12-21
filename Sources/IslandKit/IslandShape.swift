import SwiftUI

/// La forme de l'île. Collée au bord de l'écran: raccord évasé en haut (`flare`), coins continus
/// en bas. Sans raccord (la pilule): un rectangle à coins continus. Le rectangle reçu comprend
/// les deux raccords.
public struct IslandShape: Shape {
    public var flare: CGFloat
    public var bottomRadius: CGFloat
    public var isPill: Bool

    public init(flare: CGFloat, bottomRadius: CGFloat, isPill: Bool) {
        self.flare = flare
        self.bottomRadius = bottomRadius
        self.isPill = isPill
    }

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(flare, bottomRadius) }
        set { flare = newValue.first; bottomRadius = newValue.second }
    }

    public func path(in r: CGRect) -> Path {
        if isPill {
            return RoundedRectangle(cornerRadius: min(bottomRadius, r.height / 2), style: .continuous).path(in: r)
        }
        let t = max(0, min(flare, r.height / 2)), left = r.minX + t, right = r.maxX - t
        // Un coin continu s'étire un peu plus loin qu'un quart de cercle.
        let e = max(0, min(bottomRadius * 1.22, r.height - t)), k = e * 0.36, q = t * 0.36
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addCurve(
            to: CGPoint(x: left, y: r.minY + t),
            control1: CGPoint(x: left - q, y: r.minY), control2: CGPoint(x: left, y: r.minY + q))
        p.addLine(to: CGPoint(x: left, y: r.maxY - e))
        p.addCurve(
            to: CGPoint(x: left + e, y: r.maxY),
            control1: CGPoint(x: left, y: r.maxY - k), control2: CGPoint(x: left + k, y: r.maxY))
        p.addLine(to: CGPoint(x: right - e, y: r.maxY))
        p.addCurve(
            to: CGPoint(x: right, y: r.maxY - e),
            control1: CGPoint(x: right - k, y: r.maxY), control2: CGPoint(x: right, y: r.maxY - k))
        p.addLine(to: CGPoint(x: right, y: r.minY + t))
        p.addCurve(
            to: CGPoint(x: r.maxX, y: r.minY),
            control1: CGPoint(x: right, y: r.minY + q), control2: CGPoint(x: right + q, y: r.minY))
        p.closeSubpath()
        return p
    }
}
