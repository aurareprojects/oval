import AppKit

/// Ce que Spotify ne dit à personne mais écrit sur ce Mac, dans sa base locale (LevelDB) et
/// quelques fichiers à côté : on les lit, sans jamais y écrire.
/// Le like : clé « !col#col#<longueur>spotify:track:ID# », présente = liké, supprimée = retiré.
/// Le nom d'une playlist : clé « !pl#attr#<longueur>adresse# ».
final class SpotifyLikes {
    private let users = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Spotify/PersistentCache/Users")
    /// Première et dernière clé de chaque table : un fichier ne change jamais, on le note une fois.
    private var ranges: [String: (first: [UInt8], last: [UInt8])] = [:]

    /// Une écriture de la clé cherchée : la plus récente (numéro le plus grand) a raison.
    private struct Entry { var sequence: UInt64 = 0, present = false, value: [UInt8] = [] }
    private struct Unreadable: Error {}

    /// `nil` : base introuvable ou illisible, on ne sait pas.
    func isLiked(_ uri: String) -> Bool? {
        guard uri.hasPrefix("spotify:track:") else { return nil }
        do {
            guard let found = try search("!col#col#", uri) else { return nil }
            return found?.present ?? false
        } catch {
            return nil
        }
    }

    /// Le nom d'une playlist telle que Spotify l'affiche.
    private func playlistName(_ uri: String) -> String? {
        if let name = names[uri] { return name }
        // La fiche commence par le nom : un octet 0x0A, sa longueur, puis le texte.
        guard let entry = (try? search("!pl#attr#", uri)) ?? nil, entry.present,
              entry.value.first == 10 else { return nil }
        var at = 1
        guard let size = try? varint(entry.value, &at), size > 0, size <= entry.value.count - at else { return nil }
        let name = String(decoding: entry.value[at..<(at + size)], as: UTF8.self)
        names[uri] = name
        return name
    }
    private var names: [String: String] = [:]

    /// D'où vient la lecture : la dernière demande de lecture le note.
    func origin(of track: NowPlaying) -> NowPlaying.Origin? {
        guard let account = database()?.deletingLastPathComponent(),
              let data = try? Data(contentsOf: account.appendingPathComponent("list_player_play_request")) else { return nil }
        let text = String(decoding: data.map { $0 < 128 ? $0 : 32 }, as: UTF8.self)
        guard let range = text.range(of: #"spotify:(playlist|album|artist):[A-Za-z0-9]{22}|spotify:(user:[^:"]+:)?collection"#,
                                     options: .regularExpression) else { return nil }
        let uri = String(text[range])
        if uri.hasSuffix(":collection") {
            return .init(kind: "tes", name: "titres likés", path: "spotify:collection:tracks")
        }
        switch uri.split(separator: ":")[1] {
        case "album": return .init(kind: "l’album", name: track.album, path: uri)
        case "artist": return .init(kind: "l’artiste", name: track.artist, path: uri)
        default:
            return playlistName(uri).map {
                $0 == "Titres likés" || $0 == "Liked Songs" ? .init(kind: "tes", name: "titres likés", path: uri)
                    : .init(kind: "la playlist", name: $0, path: uri)
            }
        }
    }

    /// La dernière écriture de la clé « préfixe + longueur + adresse + # ».
    /// Rien (extérieur) : pas de base. Rien (intérieur) : la clé n'y est pas.
    private func search(_ prefix: String, _ uri: String) throws -> Entry?? {
        guard uri.utf8.count < 128, let folder = database() else { return nil }
        let key = Array(prefix.utf8) + [UInt8(uri.utf8.count)] + Array(uri.utf8) + Array("#".utf8)
        var best: Entry?
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        for file in files where file.pathExtension == "log" {
            try log(Data(contentsOf: file), find: key, into: &best)
        }
        for file in files where file.pathExtension == "ldb" {
            try table(file, find: key, into: &best)
        }
        return .some(best)
    }

    /// La base du compte utilisé en dernier.
    private func database() -> URL? {
        let manager = FileManager.default
        func changed(_ url: URL) -> Date {
            (try? manager.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
        }
        return (try? manager.contentsOfDirectory(at: users, includingPropertiesForKeys: nil))?
            .map { $0.appendingPathComponent("primary.ldb") }
            .filter { manager.fileExists(atPath: $0.path) }
            .max { changed($0) < changed($1) }
    }

    // MARK: - La file

    /// Les titres ajoutés à la file et pas encore joués. Spotify garde les ajouts dans
    /// `list_player_queue_operations` (protobuf : champ 1 répété = repère et adresse) et note
    /// chaque titre joué, avec son repère, dans `list_player_play_history`.
    func added() -> [(uid: String, uri: String)] {
        guard let account = database()?.deletingLastPathComponent(),
              let data = try? Data(contentsOf: account.appendingPathComponent("list_player_queue_operations")),
              let played = try? Data(contentsOf: account.appendingPathComponent("list_player_play_history")) else { return [] }
        return fields([UInt8](data)).filter { $0.number == 1 }.compactMap { entry in
            let parts = fields(entry.value)
            func text(_ number: Int) -> String {
                parts.first { $0.number == number }.map { String(decoding: $0.value, as: UTF8.self) } ?? ""
            }
            let uid = text(1), uri = text(2)
            guard !uid.isEmpty, uri.hasPrefix("spotify:track:"), played.range(of: Data(uid.utf8)) == nil else { return nil }
            return (uid, uri)
        }
    }

    /// Les champs « texte ou sous-message » d'un message protobuf.
    private func fields(_ bytes: [UInt8]) -> [(number: Int, value: [UInt8])] {
        var at = 0, found: [(Int, [UInt8])] = []
        while at < bytes.count {
            guard let tag = try? varint(bytes, &at) else { break }
            switch tag & 7 {
            case 0:
                guard (try? varint(bytes, &at)) != nil else { return found }
            case 2:
                guard let size = try? varint(bytes, &at), size >= 0, size <= bytes.count - at else { return found }
                found.append((tag >> 3, Array(bytes[at..<(at + size)])))
                at += size
            default:
                return found
            }
        }
        return found
    }

    // MARK: - Liker

    /// Presse ⌥⇧B dans Spotify (« ajouter / retirer des titres likés »). C'est un
    /// interrupteur : on relit d'abord, pour ne jamais retirer un like en voulant en mettre un.
    static func set(_ liked: Bool) {
        AppleScript.run("tell application id \"com.spotify.client\" to return spotify url of current track") { uri in
            DispatchQueue.global(qos: .userInitiated).async {
                let likes = SpotifyLikes()
                guard let uri, likes.isLiked(uri) == !liked,
                      let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").first else { return }
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: nil, virtualKey: 11, keyDown: down)      // la touche B
                    event?.flags = [.maskAlternate, .maskShift]
                    event?.postToPid(app.processIdentifier)
                }
                // Pour le journal : Spotify a-t-il bien pris la touche ?
                Thread.sleep(forTimeInterval: 1.5)
                OneAtATime.log("like Spotify : \(likes.isLiked(uri) == liked ? "fait" : "Spotify n'a pas réagi")")
            }
        }
    }

    // MARK: - Le journal (les écritures récentes)

    private func log(_ data: Data, find key: [UInt8], into best: inout Entry?) throws {
        let bytes = [UInt8](data)
        var at = 0, record: [UInt8] = []
        while at + 7 <= bytes.count {
            // Le journal est découpé en pages de 32 Ko ; un reste trop court est vide.
            let left = 32768 - at % 32768
            if left < 7 { at += left; continue }
            let size = Int(bytes[at + 4]) | Int(bytes[at + 5]) << 8, kind = bytes[at + 6]
            guard at + 7 + size <= bytes.count else { return }      // écriture en cours
            let body = bytes[(at + 7)..<(at + 7 + size)]
            at += 7 + size
            switch kind {
            case 1: try batch(Array(body), find: key, into: &best)
            case 2: record = Array(body)
            case 3: record += body
            case 4: try batch(record + body, find: key, into: &best)
            default: break
            }
        }
    }

    private func batch(_ bytes: [UInt8], find key: [UInt8], into best: inout Entry?) throws {
        guard bytes.count >= 12 else { return }
        var sequence = little(bytes, 0, 8), at = 12
        func slice() throws -> ArraySlice<UInt8> {
            let size = try varint(bytes, &at)
            guard size <= bytes.count - at else { throw Unreadable() }
            defer { at += size }
            return bytes[at..<(at + size)]
        }
        while at < bytes.count {
            let kind = bytes[at]
            at += 1
            let found = try slice()
            let value = kind == 1 ? try slice() : []
            if found.elementsEqual(key), sequence >= best?.sequence ?? 0 {
                best = Entry(sequence: sequence, present: kind == 1, value: Array(value))
            }
            sequence += 1
        }
    }

    // MARK: - Les tables triées (tout le reste)

    private func table(_ file: URL, find key: [UInt8], into best: inout Entry?) throws {
        let name = file.path
        if let range = ranges[name], key.lexicographicallyPrecedes(range.first) || range.last.lexicographicallyPrecedes(key) {
            return
        }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        guard data.count > 48 else { throw Unreadable() }
        // Les 48 derniers octets disent où est l'index des blocs.
        let footer = [UInt8](data.suffix(48))
        var at = 0
        _ = try varint(footer, &at)
        _ = try varint(footer, &at)
        let offset = try varint(footer, &at), size = try varint(footer, &at)
        var index: [(last: [UInt8], offset: Int, size: Int)] = []
        try entries(block(data, offset, size)) { separator, value in
            var at = 0
            let value = Array(value)
            index.append((Array(separator.dropLast(8)), try varint(value, &at), try varint(value, &at)))
        }
        guard let end = index.last else { return }
        if ranges[name] == nil {
            var first: [UInt8]?
            try entries(block(data, index[0].offset, index[0].size)) { found, _ in
                if first == nil { first = Array(found.dropLast(8)) }
            }
            ranges[name] = (first ?? [], end.last)
        }
        for part in index where !part.last.lexicographicallyPrecedes(key) {
            try entries(block(data, part.offset, part.size)) { found, value in
                guard found.count >= 8, found.dropLast(8).elementsEqual(key) else { return }
                let tag = little(Array(found.suffix(8)), 0, 8)      // numéro d'écriture, puis 1 ou 0
                if tag >> 8 >= best?.sequence ?? 0 {
                    best = Entry(sequence: tag >> 8, present: tag & 0xff == 1, value: Array(value))
                }
            }
            if key.lexicographicallyPrecedes(part.last) { break }
        }
    }

    private func block(_ data: Data, _ offset: Int, _ size: Int) throws -> [UInt8] {
        guard offset >= 0, size >= 0, offset + size < data.count else { throw Unreadable() }
        let start = data.startIndex + offset
        let raw = [UInt8](data[start..<(start + size)])
        switch data[start + size] {                                 // la compression du bloc
        case 0: return raw
        case 1: return try unsnappy(raw)
        default: throw Unreadable()
        }
    }

    /// Les paires d'un bloc : chaque clé reprend le début de la précédente.
    private func entries(_ bytes: [UInt8], each: (_ key: [UInt8], _ value: ArraySlice<UInt8>) throws -> Void) throws {
        guard bytes.count >= 4 else { throw Unreadable() }
        let restarts = Int(little(bytes, bytes.count - 4, 4))
        let end = bytes.count - 4 - 4 * restarts
        guard end >= 0 else { throw Unreadable() }
        var at = 0, key: [UInt8] = []
        while at < end {
            let shared = try varint(bytes, &at), own = try varint(bytes, &at), size = try varint(bytes, &at)
            guard shared <= key.count, own <= end - at, size <= end - at - own else { throw Unreadable() }
            key.removeSubrange(shared...)
            key += bytes[at..<(at + own)]
            at += own
            try each(key, bytes[at..<(at + size)])
            at += size
        }
    }

    /// Décompression « Snappy » : des morceaux recopiés tels quels, ou repris de plus haut.
    private func unsnappy(_ input: [UInt8]) throws -> [UInt8] {
        var at = 0
        let total = try varint(input, &at)
        guard total <= 1 << 24 else { throw Unreadable() }
        var out: [UInt8] = []
        out.reserveCapacity(total)
        while at < input.count {
            let tag = Int(input[at])
            at += 1
            var length = 0, back = 0
            switch tag & 3 {
            case 0:                                                 // texte tel quel
                length = tag >> 2
                if length >= 60 {
                    let extra = length - 59
                    guard at + extra <= input.count else { throw Unreadable() }
                    length = Int(little(input, at, extra))
                    at += extra
                }
                length += 1
                guard at + length <= input.count else { throw Unreadable() }
                out += input[at..<(at + length)]
                at += length
                continue
            case 1:
                guard at < input.count else { throw Unreadable() }
                length = (tag >> 2 & 7) + 4
                back = (tag >> 5) << 8 | Int(input[at])
                at += 1
            default:
                let extra = tag & 3 == 2 ? 2 : 4
                guard at + extra <= input.count else { throw Unreadable() }
                length = (tag >> 2) + 1
                back = Int(little(input, at, extra))
                at += extra
            }
            guard back > 0, back <= out.count else { throw Unreadable() }
            for _ in 0..<length { out.append(out[out.count - back]) }
        }
        guard out.count == total else { throw Unreadable() }
        return out
    }

    private func little(_ bytes: [UInt8], _ at: Int, _ count: Int) -> UInt64 {
        (0..<count).reduce(0) { $0 | UInt64(bytes[at + $1]) << (8 * $1) }
    }

    private func varint(_ bytes: [UInt8], _ at: inout Int) throws -> Int {
        var value = 0, shift = 0
        while at < bytes.count, shift < 56 {
            let byte = bytes[at]
            at += 1
            value |= Int(byte & 127) << shift
            if byte < 128 { return value }
            shift += 7
        }
        throw Unreadable()
    }
}
