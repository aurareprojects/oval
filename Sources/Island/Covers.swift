import AppKit
import CryptoKit

/// Les pochettes des listes du téléphone : prises dans Music, sinon dans le
/// catalogue d'Apple (iTunes Search), réduites à 300 px et gardées sur le disque.
final class Covers {
    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Island/covers", isDirectory: true)
    /// « Rien trouvé » ou « pas encore » : pas avant cette date.
    private var missing: [String: Date] = [:]
    private let work: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 3
        return queue
    }()
    /// Le catalogue d'Apple refuse au-delà d'environ 20 demandes par minute : une à la
    /// fois, espacées, sans faire attendre le téléphone.
    private let catalog = DispatchQueue(label: "island.covers.catalog", qos: .utility)
    private var asked: Set<String> = []
    /// Préparation à l'avance : une à la fois, pour ne pas retarder ce qui est à l'écran.
    private let background: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        return queue
    }()
    private var prepared: Set<String> = []

    init() { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    /// La pochette d'un titre (une seule par album).
    func jpeg(_ song: Song, on queue: OperationQueue? = nil, done: @escaping (Data?) -> Void) {
        let key = Self.key(song)
        image(key, on: queue ?? work, done: { [weak self] data in
            if data == nil { self?.askCatalog(key, song) }
            done(data)
        }) { Self.fromMusic(song) }
    }

    /// Prépare à l'avance les pochettes d'une liste qu'on vient d'ouvrir.
    func prepare(_ songs: [Song]) {
        for song in songs.prefix(100) where prepared.insert(Self.key(song)).inserted {
            if !FileManager.default.fileExists(atPath: file(Self.key(song)).path) { jpeg(song, on: background) { _ in } }
        }
    }

    private static func key(_ song: Song) -> String {
        song.album.isEmpty ? "\(song.id)" : "\(song.artist)|\(song.album)"
    }

    private func file(_ key: String) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".jpg")
    }

    private func askCatalog(_ key: String, _ song: Song) {
        guard !song.title.isEmpty, asked.insert(key).inserted else { return }
        let file = file(key)
        catalog.async {
            let answer = MediaPlayers.catalogCover(song.title, song.artist, song.album)
            let marker = file.appendingPathExtension("none")
            if let data = answer.image?.jpeg(width: 300) {
                try? data.write(to: file)
                try? FileManager.default.removeItem(at: marker)
            } else if !answer.refused {
                try? Data().write(to: marker)
            }
            Thread.sleep(forTimeInterval: answer.refused ? 45 : 3)
            DispatchQueue.main.async {
                if answer.refused { self.asked.remove(key) }
                if answer.image != nil { self.missing[key] = nil }
            }
        }
    }

    /// La pochette d'une playlist : la sienne, sinon celle d'un de ses premiers titres.
    func playlist(_ id: String, first: Song?, done: @escaping (Data?) -> Void) {
        image("playlist|\(id)", done: done) {
            Self.export("""
            set p to (first playlist whose persistent ID is (item 1 of argv))
            try
              set d to raw data of artwork 1 of p
            on error
              set n to count of tracks of p
              if n > 8 then set n to 8
              repeat with i from 1 to n
                try
                  set d to raw data of artwork 1 of track i of p
                  exit repeat
                end try
              end repeat
            end try
            """, [id])
                ?? first.flatMap { MediaPlayers.catalogArtwork($0.title, $0.artist, $0.album) }
        }
    }

    /// `done` est appelé sur le fil principal (`nil` : pas de pochette pour l'instant).
    private func image(_ key: String, on queue: OperationQueue? = nil, done: @escaping (Data?) -> Void, make: @escaping () -> NSImage?) {
        let file = file(key)
        if let data = try? Data(contentsOf: file) { return done(data) }
        if let date = missing[key], date > Date() { return done(nil) }
        // Un fichier « .none » récent : déjà cherché sans succès, même avant un redémarrage.
        let marker = file.appendingPathExtension("none")
        if let written = (try? marker.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           Date().timeIntervalSince(written) < 86_400 { return done(nil) }
        (queue ?? work).addOperation {
            let data = make()?.jpeg(width: 300)
            try? data?.write(to: file)
            DispatchQueue.main.async {
                if data == nil { self.missing[key] = Date().addingTimeInterval(120) }
                done(data)
            }
        }
    }

    private static func fromMusic(_ song: Song) -> NSImage? {
        export("""
        set k to (item 1 of argv) as integer
        try
          set d to raw data of artwork 1 of (first track of library playlist 1 whose database ID is k)
        on error
          set d to raw data of artwork 1 of track ((item 3 of argv) as integer) of (first playlist whose persistent ID is (item 2 of argv))
        end try
        """, ["\(song.id)", song.playlist ?? "", "\(song.index)"])
    }

    /// Fait écrire par Music l'image `d` (définie par `lines`) dans un fichier.
    private static func export(_ lines: String, _ arguments: [String]) -> NSImage? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("island-cover-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", """
        on run argv
          tell application id "com.apple.Music"
        \(lines)
          end tell
          set f to open for access POSIX file (item (count of argv) of argv) with write permission
          write d to f
          close access f
        end run
        """] + arguments + [file.path]
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        process.waitUntilExit()
        return (try? Data(contentsOf: file)).flatMap(NSImage.init(data:))
    }
}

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
