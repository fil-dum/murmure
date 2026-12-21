import AppKit
import SwiftUI

/// Le flou du fond autour du panneau ouvert: le plus fort au bord, nul à environ 60 pt.
///
/// macOS n'offre pas de flou progressif. On prend le calque de fond d'un `NSVisualEffectView`,
/// et on remplace ses filtres par le filtre privé `variableBlur`. Si le filtre disparaît, aucun flou ne s'affiche.
struct IslandBackdropBlur: NSViewRepresentable {
    let mask: CGImage?
    static let reach: CGFloat = 60
    static let radius: CGFloat = 1.6

    func makeNSView(context: Context) -> IslandBlurView { IslandBlurView() }
    func updateNSView(_ view: IslandBlurView, context: Context) { view.maskImage_ = mask }

    /// L'intensité du flou dans une fenêtre de `size`: 1 sur le panneau, puis elle décroît.
    static func mask(size: CGSize, panel: CGRect, radius: CGFloat) -> CGImage? {
        let w = Int(size.width / 2), h = Int(size.height / 2)
        guard w > 0, h > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let half = CGSize(width: panel.width / 2 - radius, height: panel.height / 2 - radius)
        for y in 0..<h {
            for x in 0..<w {
                // Distance au rectangle arrondi du panneau.
                let dx = abs(CGFloat(x) * 2 + 1 - panel.midX) - half.width
                let dy = abs(CGFloat(y) * 2 + 1 - panel.midY) - half.height
                let d = hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0) - radius
                let t = 1 - min(1, max(0, d / reach))
                pixels[(y * w + x) * 4 + 3] = UInt8(255 * t * t * (3 - 2 * t))
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

final class IslandBlurView: NSVisualEffectView {
    var maskImage_: CGImage? { didSet { if oldValue !== maskImage_ { applyFilter() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        blendingMode = .behindWindow
        material = .underWindowBackground
        state = .active
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // Le système remet ses propres filtres quand le calque se met à jour ou que le thème change.
    override func updateLayer() {
        super.updateLayer()
        applyFilter()
    }

    override func layout() {
        super.layout()
        applyFilter()
    }

    private func applyFilter() {
        guard let layer, let mask = maskImage_ else { return }
        // Le calque de fond n'existe qu'une fois la fenêtre à l'écran: on réessaie alors.
        guard let backdrop = Self.backdrop(in: layer) else {
            if window != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.applyFilter() } }
            return
        }
        guard let filter = Self.variableBlur() else { return isHidden = true }
        // Tout ce qui n'est pas le fond lui-même teinte l'image: on le cache.
        for sub in backdrop.superlayer?.sublayers ?? [] where sub !== backdrop { sub.isHidden = true }
        filter.setValue(IslandBackdropBlur.radius, forKey: "inputRadius")
        filter.setValue(mask, forKey: "inputMaskImage")
        filter.setValue(true, forKey: "inputNormalizeEdges")
        backdrop.filters = [filter]
        // Par défaut le fond est lu au quart de sa taille: flou même là où le masque est nul.
        backdrop.setValue(1, forKey: "scale")
        backdrop.backgroundColor = nil
    }

    private static func backdrop(in layer: CALayer) -> CALayer? {
        if String(describing: type(of: layer)).contains("Backdrop") { return layer }
        for sub in layer.sublayers ?? [] { if let found = backdrop(in: sub) { return found } }
        return nil
    }

    private static func variableBlur() -> NSObject? {
        guard let filterClass = NSClassFromString("CAFilter") as? NSObject.Type else { return nil }
        let selector = NSSelectorFromString("filterWithType:")
        guard filterClass.responds(to: selector) else { return nil }
        return filterClass.perform(selector, with: "variableBlur")?.takeUnretainedValue() as? NSObject
    }
}
