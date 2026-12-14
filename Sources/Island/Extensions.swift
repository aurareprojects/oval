import AppKit

extension NSImage {
    /// En vrais pixels (`size` est en points et dépend de la résolution déclarée).
    var pixelSize: CGSize {
        let largest = representations.max { $0.pixelsWide < $1.pixelsWide }
        guard let largest, largest.pixelsWide > 0 else { return size }
        return CGSize(width: largest.pixelsWide, height: largest.pixelsHigh)
    }

    /// Réduit à `width` pixels au plus, jamais agrandi.
    func jpeg(width: CGFloat, quality: Double = 0.82) -> Data? {
        let source = pixelSize
        guard source.width > 0, source.height > 0 else { return nil }
        let scale = min(1, width / source.width)
        let wide = Int((source.width * scale).rounded()), high = Int((source.height * scale).rounded())
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        draw(in: NSRect(x: 0, y: 0, width: wide, height: high))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }
}

/// Comparaison de titres sans accents, casse ni mentions.
enum Text_ {
    /// Comparaison souple : sans accents, sans « (feat. …) », « [Remix] » ni « - suite ».
    static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+-\s.*$"#, with: "", options: .regularExpression)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }
}
