// Fabrique les icônes de l'îlot Android à partir des SF Symbols du Mac : exactement les mêmes
// que sur le Mac. Blanc sur fond transparent, à teinter côté Android.
import AppKit
let names = ["shuffle", "backward.fill", "play.fill", "pause.fill", "forward.fill", "repeat", "repeat.1",
             "star", "star.fill", "speaker.slash.fill", "speaker.wave.1.fill", "speaker.wave.2.fill", "speaker.wave.3.fill", "doc.on.doc", "music.note", "chevron.up", "mic.fill", "video.fill", "airpods"]
let out = CommandLine.arguments[1]
for name in names {
    let config = NSImage.SymbolConfiguration(pointSize: 100, weight: .regular)
    guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else {
        print("manque", name); continue
    }
    let size = symbol.size
    let pad: CGFloat = 8
    let image = NSImage(size: NSSize(width: size.width + pad * 2, height: size.height + pad * 2), flipped: false) { rect in
        symbol.draw(in: NSRect(x: pad, y: pad, width: size.width, height: size.height))
        NSColor.white.set()
        rect.fill(using: .sourceAtop)
        return true
    }
    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { continue }
    let file = "sym_" + name.replacingOccurrences(of: ".", with: "_") + ".png"
    try? png.write(to: URL(fileURLWithPath: out + "/" + file))
    print(file, Int(image.size.width), Int(image.size.height))
}
