// Dessine le mot « mirror » (blanc sur transparent, 714 × 234) : swiftc design/wordmark.swift -o /tmp/wm && /tmp/wm sortie.png
import AppKit
let size = NSSize(width: 714, height: 234)
let base = NSFont.systemFont(ofSize: 190, weight: .heavy)
let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 190) } ?? base
let text = NSAttributedString(string: "mirror", attributes: [.font: font, .foregroundColor: NSColor.white, .kern: -4])
let box = text.size()
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 714, pixelsHigh: 234, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
if CommandLine.arguments.count > 2 { NSColor(white: 0.04, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill() }   // aperçu sur fond sombre
text.draw(at: NSPoint(x: (size.width - box.width) / 2, y: (size.height - box.height) / 2))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
