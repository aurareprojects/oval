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
        effect.maskImage = mask(size: size)
        effect.autoresizingMask = [.width, .height]
        return effect
    }

    /// Opaque en haut au milieu, transparent en bas et sur les côtés. Seul l'alpha compte.
    private static func mask(size: CGSize) -> NSImage {
        let w = Int(size.width), h = Int(size.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let reach: CGFloat = 520          // jusqu'où (depuis le haut) le flou descend
        let core: CGFloat = 230           // demi-largeur pleine, au centre (l'îlot en fait 186)
        func smooth(_ t: CGFloat) -> CGFloat { let c = min(max(t, 0), 1); return c * c * (3 - 2 * c) }
        for row in 0..<h {                // row 0 = haut de l'image
            let vertical = 1 - smooth((CGFloat(row) - 150) / (reach - 150))     // plein sur les 150 premiers points, puis il s'estompe
            for column in 0..<w {
                let dx = abs(CGFloat(column) - CGFloat(w) / 2)
                let horizontal = 1 - smooth((dx - core) / (CGFloat(w) / 2 - core))
                let alpha = UInt8(min(max(vertical * horizontal, 0), 1) * 255)
                let i = (row * w + column) * 4
                pixels[i + 3] = alpha          // blanc prémultiplié : seul l'alpha sert
                pixels[i] = alpha; pixels[i + 1] = alpha; pixels[i + 2] = alpha
            }
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return NSImage(cgImage: image, size: size)
    }
}
