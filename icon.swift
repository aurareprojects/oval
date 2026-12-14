import AppKit
func color(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}
let violet = NSGradient(colors: [color(0xC9A8FF), color(0x8B5CF6), color(0x5B2FD6)])!
// Dessin sur 1024 x 1024, même carré arrondi que l'icône de RAW.
func icon(_ v: Int) {
    let box = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: box, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow(); shadow.shadowColor = color(0, 0.35); shadow.shadowBlurRadius = 28; shadow.shadowOffset = NSSize(width: 0, height: -10); shadow.set()
    color(0x0C0C10).setFill(); shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState(); shape.addClip()
    if v == 1 { violet.draw(in: box, angle: -60) } else { NSGradient(starting: color(0x17171D), ending: color(0x060608))!.draw(in: box, angle: -90) }
    let pill = NSRect(x: 232, y: 512 - 105, width: 560, height: 210)
    let capsule = NSBezierPath(roundedRect: pill, xRadius: 105, yRadius: 105)
    func glow(_ fill: NSColor, _ blur: CGFloat, _ halo: NSColor) {
        NSGraphicsContext.saveGraphicsState()
        let s = NSShadow(); s.shadowColor = halo; s.shadowBlurRadius = blur; s.shadowOffset = .zero; s.set()
        fill.setFill(); capsule.fill()
        NSGraphicsContext.restoreGraphicsState()
    }
    switch v {
    case 0:  // A : pilule violette sur noir
        glow(color(0x8B5CF6), 110, color(0x8B5CF6, 0.55))
        violet.draw(in: capsule, angle: -50)
    case 1:  // B : pilule noire sur violet
        glow(color(0x07070A), 50, color(0x1B0750, 0.55))
    case 2:  // C : pilule noire, halo violet
        glow(color(0x8B5CF6), 170, color(0x9D6BFF, 1))
        glow(color(0x8B5CF6), 60, color(0xB794FF, 1))
        NSBezierPath(roundedRect: pill.insetBy(dx: 9, dy: 9), xRadius: 96, yRadius: 96).fill(with: color(0x050507))
    default: // D : pilule noire avec des barres de son violettes
        glow(color(0x000000), 70, color(0x8B5CF6, 0.75))
        color(0xFFFFFF, 0.10).setStroke(); capsule.lineWidth = 4; capsule.stroke()
        for (i, h) in [46.0, 92, 130, 72, 104].enumerated() {
            let bar = NSRect(x: 610 + CGFloat(i) * 28 - 6, y: 512 - h / 2, width: 16, height: h)
            violet.draw(in: NSBezierPath(roundedRect: bar, xRadius: 8, yRadius: 8), angle: -90)
        }
        violet.draw(in: NSBezierPath(roundedRect: NSRect(x: 278, y: 452, width: 120, height: 120), xRadius: 32, yRadius: 32), angle: -50)
    }
    color(0xFFFFFF, 0.08).setStroke(); shape.lineWidth = 4; shape.stroke()
    NSGraphicsContext.restoreGraphicsState()
}
extension NSBezierPath { func fill(with c: NSColor) { c.setFill(); fill() } }
func png(_ w: Int, _ h: Int, _ path: String, _ draw: () -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); draw(); NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func place(_ v: Int, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform(); t.translateX(by: x, yBy: y); t.scale(by: size / 1024); t.concat(); icon(v)
    NSGraphicsContext.restoreGraphicsState()
}
if CommandLine.arguments.count > 1 {                       // « swift icons.swift 2 » : l'icône seule
    png(1024, 1024, "icon.png") { icon(Int(CommandLine.arguments[1])!) }
} else {
    png(1600, 640, "maquettes.png") {
        color(0xEDEDF0).setFill(); NSRect(x: 0, y: 0, width: 1600, height: 640).fill()
        color(0x24242A).setFill(); NSRect(x: 0, y: 0, width: 1600, height: 170).fill()
        for v in 0..<4 {
            let x = CGFloat(v) * 400
            place(v, x + 10, 220, 380)
            place(v, x + 148, 30, 104)                      // taille du Dock
            (["A", "B", "C", "D"][v] as NSString).draw(at: NSPoint(x: x + 186, y: 190), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 38), .foregroundColor: color(0x111114)])
        }
    }
}
