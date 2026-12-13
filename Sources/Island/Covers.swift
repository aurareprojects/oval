import AppKit
import CryptoKit

/// Les pochettes des listes du téléphone : prises dans Music, sinon dans le
/// catalogue d'Apple (iTunes Search), réduites à 300 px et gardées sur le disque.
final class Covers {
    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Island/covers", isDirectory: true)
    private var missing: Set<String> = []     // « rien trouvé », retenu jusqu'au redémarrage
    private let work: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 3
        return queue
    }()

    init() { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    /// `done` est appelé sur le fil principal (`nil` : pas de pochette).
    func jpeg(_ song: Song, done: @escaping (Data?) -> Void) {
        // Une seule pochette par album.
        let album = song.album.isEmpty ? "\(song.id)" : "\(song.artist)|\(song.album)"
        let name = SHA256.hash(data: Data(album.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent(name + ".jpg")
        if missing.contains(name) { return done(nil) }
        work.addOperation {
            var data = try? Data(contentsOf: file)
            if data == nil {
                let image = Self.fromMusic(song)
                    ?? (song.title.isEmpty ? nil : MediaPlayers.catalogArtwork(song.title, song.artist, song.album))
                data = image?.jpeg(width: 300)
                try? data?.write(to: file)
            }
            DispatchQueue.main.async {
                // Pas écrit sur le disque : le catalogue a pu simplement refuser (trop de demandes).
                if data == nil { self.missing.insert(name) }
                done(data)
            }
        }
    }

    private static func fromMusic(_ song: Song) -> NSImage? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("island-cover-\(song.id)")
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", """
        on run argv
          tell application id "com.apple.Music"
            set k to (item 1 of argv) as integer
            try
              set t to (first track of library playlist 1 whose database ID is k)
            on error
              set t to (first track of (first playlist whose persistent ID is (item 3 of argv)) whose database ID is k)
            end try
            set d to raw data of artwork 1 of t
          end tell
          set f to open for access POSIX file (item 2 of argv) with write permission
          write d to f
          close access f
        end run
        """, "\(song.id)", file.path, song.playlist ?? ""]
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        process.waitUntilExit()
        return (try? Data(contentsOf: file)).flatMap(NSImage.init(data:))
    }
}

extension NSImage {
    func jpeg(width: CGFloat) -> Data? {
        guard size.width > 0 else { return nil }
        let scale = min(1, width / size.width)
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let small = NSImage(size: target, flipped: false) { self.draw(in: $0); return true }
        guard let tiff = small.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.82])
    }
}
