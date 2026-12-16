import Foundation

extension MediaPlayers {
    /// Music ne dit pas « je joue un album » : on regarde sa file. Si les titres qui suivent
    /// sont du même album, c'en est un. Lu une fois par titre ; une fois reconnu, ça le reste
    /// pour cet album (sur le dernier titre, la suite est déjà autre chose).
    func isAlbum(_ track: NowPlaying) -> Bool {
        guard !track.album.isEmpty, !track.title.isEmpty else { return false }
        if albumPlays[track.album] == true { return true }
        let asked = "\(track.album)\u{1F}\(track.title)"
        guard albumPlays[asked] == nil else { return false }
        if albumPlays.count > 200 { albumPlays = [:] }
        albumPlays[asked] = false
        // Un instant après le changement de titre : Music met un moment à ranger sa file.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            NowQueue.run("list", pictures: false) { [weak self] state in
                let next = NowQueue.upcoming(state.items, current: track.title).filter { !$0.manual }.prefix(2)
                guard let self, !next.isEmpty, next.allSatisfy({ $0.album == track.album }) else { return }
                albumPlays[track.album] = true
                refresh()
            }
        }
        return false
    }
}
