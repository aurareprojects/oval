import Foundation

/// Un morceau de la bibliothèque Music.
struct Song {
    let id: Int          // « database ID » de Music
    let title, artist, album: String
    var json: [String: Any] { ["id": id, "title": title, "artist": artist, "album": album] }
}

/// Lecture (seule) de la bibliothèque Apple Music.
enum Library {
    private static let field = "\u{1F}", record = "\u{1E}"

    static func playlists(then: @escaping ([[String: String]]) -> Void) {
        AppleScript.run("""
        tell application id "com.apple.Music"
          set theIds to persistent ID of (every user playlist whose special kind is none)
          set theTitles to name of (every user playlist whose special kind is none)
          try
            set theIds to theIds & (persistent ID of every subscription playlist)
            set theTitles to theTitles & (name of every subscription playlist)
          end try
        end tell
        set AppleScript's text item delimiters to character id 31
        set a to theIds as text
        set b to theTitles as text
        return a & (character id 30) & b
        """) { output in
            let parts = (output ?? "").components(separatedBy: record)
            guard parts.count == 2, !parts[0].isEmpty else { return then([]) }
            then(zip(parts[0].components(separatedBy: field), parts[1].components(separatedBy: field))
                .map { ["id": $0, "name": $1] })
        }
    }

    static func songs(inPlaylist id: String, then: @escaping ([Song]) -> Void) {
        guard !id.isEmpty, id.allSatisfy(\.isHexDigit) else { return then([]) }
        AppleScript.run("""
        on run argv
          tell application id "com.apple.Music"
            set p to (first playlist whose persistent ID is (item 1 of argv))
            set a to database ID of every track of p
            set b to name of every track of p
            set c to artist of every track of p
            set d to album of every track of p
          end tell
          set AppleScript's text item delimiters to character id 31
          set out to {a as text, b as text, c as text, d as text}
          set AppleScript's text item delimiters to character id 30
          return out as text
        end run
        """, [id]) { output in
            let columns = (output ?? "").components(separatedBy: record).map { $0.components(separatedBy: field) }
            guard columns.count == 4, columns.allSatisfy({ $0.count == columns[0].count }) else { return then([]) }
            then((0..<min(columns[0].count, 500)).compactMap { i in
                Int(columns[0][i]).map { Song(id: $0, title: columns[1][i], artist: columns[2][i], album: columns[3][i]) }
            })
        }
    }

    static func search(_ query: String, then: @escaping ([Song]) -> Void) {
        guard !query.isEmpty else { return then([]) }
        AppleScript.run("""
        on run argv
          set out to {}
          tell application id "com.apple.Music"
            set found to search library playlist 1 for (item 1 of argv)
            repeat with i from 1 to (count of found)
              if i > 60 then exit repeat
              try   -- certains titres refusent de répondre : on les saute
                set t to item i of found
                set s to character id 31
                set k to database ID of t
                set a to name of t
                set b to artist of t
                set c to album of t
                set end of out to (k as text) & s & a & s & b & s & c
              end try
            end repeat
          end tell
          set AppleScript's text item delimiters to character id 30
          return out as text
        end run
        """, [String(query.prefix(100))]) { output in
            then((output ?? "").components(separatedBy: record).compactMap { line in
                let f = line.components(separatedBy: field)
                guard f.count == 4, let id = Int(f[0]) else { return nil }
                return Song(id: id, title: f[1], artist: f[2], album: f[3])
            })
        }
    }

    /// Ce qui suit dans la playlist que Music joue (quand la file n'est pas celle d'Island).
    /// Vide en lecture aléatoire : l'ordre réel n'est pas lisible.
    static func upNextOnMac(then: @escaping ([Song]) -> Void) {
        AppleScript.run("""
        tell application id "com.apple.Music"
          if shuffle enabled then return ""
          set p to current playlist
          set i to index of current track
          set n to count of tracks of p
          if i is greater than or equal to n then return ""
          set j to i + 25
          if j > n then set j to n
          set out to {}
          repeat with n from (i + 1) to j
            set t to track n of p
            set s to character id 31
            set k to database ID of t
            set a to name of t
            set b to artist of t
            set c to album of t
            set end of out to (k as text) & s & a & s & b & s & c
          end repeat
        end tell
        set AppleScript's text item delimiters to character id 30
        return out as text
        """) { output in
            then((output ?? "").components(separatedBy: record).compactMap { line in
                let f = line.components(separatedBy: field)
                guard f.count == 4, let id = Int(f[0]) else { return nil }
                return Song(id: id, title: f[1], artist: f[2], album: f[3])
            })
        }
    }
}
