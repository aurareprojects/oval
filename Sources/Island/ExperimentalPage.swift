import AppKit
import SwiftUI

/// Tout ce qui est « expérimental » sur le Mac (docs/DECOUPAGE.md) au même endroit, comme sur le téléphone :
/// éteint au départ, et macOS ne demande son autorisation qu'au moment où l'on allume la ligne.
struct ExperimentalPage: View {
    @ObservedObject var settings: Settings

    private var agenda: Agenda? { (NSApp.delegate as? AppDelegate)?.model?.agenda }

    var body: some View {
        Note(text: "Ces fonctions sont en test. Elles sont éteintes tant que tu ne les allumes pas, et macOS ne te demande son autorisation qu’ici, au moment de les allumer.")
        Card(title: "Autres sources") {
            SwitchRow("Vidéos et sites (YouTube, navigateurs…)", isOn: $settings.otherSources, first: true)
        }
        Note(text: "De base, l’îlot ne montre et ne coupe que les apps de musique (Music, Spotify, Deezer…) : ta vidéo YouTube n’est jamais mise en pause. Allumé, il suit aussi ce qui joue dans un navigateur.")
        SpotifyCard()
        Note(text: "Relie ton compte Spotify (Premium) pour voir la file, chercher et ajouter des titres comme avec Apple Music. Rien n’est demandé à Spotify tant que l’îlot est fermé. La file de Spotify se lit seulement : on ne peut pas la réordonner.")
        Card(title: "Fichiers") {
            SwitchRow("Envoyer et recevoir des fichiers", isOn: $settings.files, symbol: "doc.on.doc", first: true)
        }
        Note(text: "Glisse un fichier sur l’îlot pour l’envoyer au téléphone ; le téléphone peut en envoyer au Mac (Téléchargements). Allume aussi « Fichiers » sur le téléphone.")
        Card(title: "Notifications") {
            SwitchRow("Notifications dans l'îlot", isOn: $settings.notifications, symbol: "bell.fill", first: true)
            SwitchRow("Fermer la bannière de macOS", isOn: $settings.closeBanners)
        }
        Card(title: "Calendrier") {
            SwitchRow("Calendrier", isOn: Binding(get: { settings.calendar }, set: {
                settings.calendar = $0
                if $0 { agenda?.enable() } else { agenda?.schedule() }
            }), symbol: "calendar.badge.clock", first: true)
        }
        if settings.calendar { CalendarPage(settings: settings) }      // ses réglages, seulement quand il est allumé
        HudAccess(settings: settings)
    }
}

private struct SpotifyCard: View {
    @ObservedObject private var spotify = SpotifyAPI.shared
    var body: some View {
        Card(title: "Spotify") {
            HStack {
                Text(spotify.connected ? "Compte relié" : spotify.connecting ? "Connexion dans le navigateur…" : spotify.failure.isEmpty ? "Pas relié" : spotify.failure)
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer()
                Button(spotify.connected ? "Déconnecter" : "Connecter Spotify") {
                    if spotify.connected { spotify.disconnect() } else { spotify.connect() }
                }.disabled(spotify.connecting)
            }.padding(.horizontal, 14).padding(.vertical, 10)
        }
    }
}
