import AppKit

/// Le flou derrière l'îlot ouvert : fort en haut de l'écran et sur les côtés proches de l'îlot, de plus en plus léger
/// vers le bas, jusqu'à disparaître sous la pilule. C'est un vrai flou du bureau (comme les menus de macOS),
/// découpé par un dégradé.
enum BackdropBlur {
    /// La fenêtre du flou : transparente, sans clics, juste sous l'îlot. Invisible (alpha 0) tant que l'îlot est fermé.
    static func window(size: CGSize, level: NSWindow.Level) -> NSWindow {
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: level.rawValue - 1)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.contentView = view(size: size)
        window.alphaValue = 0
        return window
    }

    /// La vue de flou, de la taille du panneau. Invisible (alpha 0) tant que l'îlot est fermé.
    static func view(size: CGSize) -> NSVisualEffectView {
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.appearance = NSAppearance(named: .darkAqua)
        // Le dégradé découpe le flou : un masque posé sur la couche de la vue.
        effect.wantsLayer = true
        let maskLayer = CALayer()
        maskLayer.frame = effect.bounds
        maskLayer.contents = mask(size: size).cgImage(forProposedRect: nil, context: nil, hints: nil)
        maskLayer.contentsGravity = .resize
        effect.layer?.mask = maskLayer
        // Un voile sombre sous le flou (masqué avec lui) : le flou reste neutre, pas une lueur grise.
        let tint = CALayer()
        tint.frame = effect.bounds
        tint.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
        tint.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        effect.layer?.addSublayer(tint)
        effect.autoresizingMask = [.width, .height]
        return effect
    }

    /// Opaque en haut au milieu, transparent en bas et sur les côtés. Seul l'alpha compte.
    private static func mask(size: CGSize) -> NSImage {
        let w = Int(size.width), h = Int(size.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let reach: CGFloat = 330          // jusqu'où (depuis le haut) le flou descend
        let core: CGFloat = 170           // demi-largeur pleine, au centre (l'îlot en fait 186)
        func smooth(_ t: CGFloat) -> CGFloat { let c = min(max(t, 0), 1); return c * c * (3 - 2 * c) }
        for row in 0..<h {                // row 0 = haut de l'image
            let vertical = 1 - smooth((CGFloat(row) - 90) / (reach - 90))     // plein sur les 90 premiers points, puis il s'estompe
            for column in 0..<w {
                let dx = abs(CGFloat(column) - CGFloat(w) / 2)
                let horizontal = 1 - smooth((dx - core) / (CGFloat(w) / 2 - core))
                let alpha = UInt8(min(max(vertical * horizontal, 0), 1) * 255)
                let i = (row * w + column) * 4
                pixels[i + 3] = alpha          // blanc prémultiplié : seul l'alpha sert
                pixels[i] = alpha; pixels[i + 1] = alpha; pixels[i + 2] = alpha
            }
        }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: w * 4, bitsPerPixel: 32), let data = rep.bitmapData else { return NSImage() }
        pixels.withUnsafeBufferPointer { data.update(from: $0.baseAddress!, count: w * h * 4) }
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        // Étiré sur toute la vue (sans bords fixes).
        image.capInsets = NSEdgeInsetsZero
        image.resizingMode = .stretch
        return image
    }
}
