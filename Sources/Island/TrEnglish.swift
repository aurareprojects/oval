import Foundation

extension Tr {
    /// Français → English. Une phrase absente reste en français. Les clés d'interpolation suivent
    /// la forme de SwiftUI (`%@` pour un texte, `%lld` pour un nombre).
    static let english: [String: String] = [
        // Bascule entre appareils, quand elle rate
        "Introuvable sur le téléphone": "Not found on the phone", "Spotify ne voit pas le téléphone : ouvre Spotify dessus": "Spotify can’t see the phone: open Spotify on it", "Spotify ne voit pas le Mac : ouvre Spotify dessus": "Spotify can’t see the Mac: open Spotify on it", "Introuvable dans Deezer": "Not found in Deezer",
        "Introuvable dans Apple Music": "Not found in Apple Music", "Apple Music n'a pas pris le titre": "Apple Music didn't take the song",
        // Réglages : pages
        "Général": "General", "Batterie": "Battery", "Connectivité": "Connectivity", "Concentration": "Focus",
        "Écran": "Display", "Son": "Sound", "Lecture en cours": "Now Playing", "Calendrier": "Calendar",
        "Fichiers": "Files", "Écran verrouillé": "Lock Screen", "Téléphone": "Phone", "À propos": "About",
        "Qualité audio": "Audio quality", "Reprendre ce titre sur le Mac": "Continue this track on the Mac", "Activités en direct": "Live Activities",
        "Audio": "Audio", "Bientôt": "Soon", "Langue": "Language", "Automatique": "Automatic", "Français": "Français",
        // Général
        "Ouvrir au démarrage": "Open at login", "Afficher dans le Dock": "Show in Dock",
        "Application": "App", "Artiste": "Artist", "Lancer la station": "Start the station", "Alertes": "Alerts", "Affichage": "Display", "Cacher l'îlot": "Hide the island", "En plein écran": "In full screen",
        "Dans Mission Control": "In Mission Control", "Des captures d'écran": "From screenshots",
        "Afficher sur": "Show on", "Tous les écrans": "All displays", "L'écran à encoche": "The notched display",
        "L'écran principal": "The main display", "Sans encoche": "Without a notch", "Pilule": "Pill",
        "Encoche dessinée": "Drawn notch",
        "Téléphones": "Phones", "Aucun téléphone connecté": "No phone connected", "En ligne": "Online", "Hors ligne": "Offline",
        "Oublier": "Forget", "Annuler": "Cancel", "Oublier « %@ » ?": "Forget “%@”?", "Il faudra le connecter de nouveau avec un code.": "You will have to connect it again with a code.",
        "Oublier tous les téléphones": "Forget all phones", "Oublier tous les téléphones ?": "Forget all phones?", "Il faudra les connecter de nouveau avec un code.": "You will have to connect them again with a code.", 
        "Expérimental": "Experimental", "Autres sources": "Other sources",
        "Glisse un fichier sur l’îlot pour l’envoyer au téléphone ; le téléphone peut en envoyer au Mac (Téléchargements). Allume aussi « Fichiers » sur le téléphone.": "Drop a file on the island to send it to your phone; the phone can send files to the Mac (Downloads). Also turn on “Files” on the phone.",
        "Envoyer et recevoir des fichiers": "Send and receive files",
        "Ces fonctions sont en test. Elles sont éteintes tant que tu ne les allumes pas, et macOS ne te demande son autorisation qu’ici, au moment de les allumer.": "These features are in testing. They stay off until you turn them on, and macOS only asks for their permission here, when you do.",
        "Vidéos et sites (YouTube, navigateurs…)": "Videos and sites (YouTube, browsers…)",
        "De base, l’îlot ne montre et ne coupe que les apps de musique (Music, Spotify, Deezer…) : ta vidéo YouTube n’est jamais mise en pause. Allumé, il suit aussi ce qui joue dans un navigateur.": "By default the island only shows and pauses music apps (Music, Spotify, Deezer…): your YouTube video is never paused. Turned on, it also follows what plays in a browser.",
        "Le calendrier est éteint : allume-le dans Expérimental.": "The calendar is off: turn it on in Experimental.", "Expérimental, éteint par défaut : macOS ne te demande son autorisation qu’au moment où tu l’allumes.": "Experimental, off by default: macOS only asks for its permission when you turn it on.", "Une seule musique à la fois": "One music source at a time",
        "Reprendre la musique après une vidéo": "Resume music after a video", "Pause quand le micro s'ouvre": "Pause when the mic opens",
        "Activité au repos": "Idle activity", "Aucune": "None", "Aucun": "None", "Lecture": "Playback", "Duo": "Duo",
        "Comportement": "Behavior", "Contour contrasté": "High-contrast outline", "Flou progressif": "Progressive blur",
        "Retour haptique": "Haptic feedback", "Déplier au survol": "Expand on hover", "Gestes": "Gestures", "Raccourcis": "Shortcuts", "Ouvrir la recherche": "Open search", "Tape le raccourci…": "Type the shortcut…",
        "Mouvement naturel": "Natural movement", "Balayer pour ouvrir et fermer": "Swipe to open and close",
        "Balayer pour changer d'activité": "Swipe to switch activity", "Balayer pour écarter une activité": "Swipe to dismiss an activity",
        "Balayer pour changer de morceau": "Swipe to change track", "Réglage fin": "Fine tuning",
        "Hauteur de l'encoche": "Notch height", "Largeur de l'encoche": "Notch width", "Interface": "Interface",
        // Batterie / connectivité / concentration / écran / son
        "Prévenir quand la batterie est faible": "Warn when the battery is low", "Seuil de batterie faible": "Low battery threshold",
        "Signaler le mode économie": "Show Low Power Mode", "En charge": "Charging",
        "Prévenir quand le casque est faible": "Warn when headphones are low", "Son à la connexion": "Sound on connect",
        "Connecté": "Connected", "Déconnecté": "Disconnected", "Son quand elle est faible": "Sound when low",
        "Son avec « Sommeil »": "Sound with “Sleep”", "Remplacer l'onde pendant la concentration": "Replace the wave during Focus",
        "Remplacer les barres de macOS": "Replace the macOS bars", "Montrer le pourcentage": "Show percentage",
        "Cacher le pourcentage": "Hide percentage", "Cacher le texte": "Hide text", "Durée": "Duration", "Décibel": "Decibel",
        "Lueur": "Glow", "Doux": "Soft", "Rapide": "Fast", "Immédiat": "Instant", "Haut-parleur": "Speaker", "Appareil": "Device",
        "Son au verrouillage": "Sound on lock", "Son au déverrouillage": "Sound on unlock",
        // Lecture en cours
        "Délai avant de se ranger": "Delay before tucking away", "Explicite": "Explicit", "Format": "Format",
        "Monochrome": "Monochrome", "Couleur": "Color", "Dégradé": "Gradient", "Onde du vrai son": "Real sound wave",
        "Pas d'onde quand l'îlot est replié": "No wave when the island is collapsed", "Pas de retournement de pochette": "No cover flip",
        "Cacher quand l'app source est devant": "Hide when the source app is in front", "Cacher les mentions des titres": "Hide title tags",
        "Favori": "Favorite", "Aléatoire": "Shuffle", "Répéter": "Repeat", "Copier": "Copy", "Extension": "Extension",
        "Aperçu rapide au changement de titre": "Quick peek on track change", "Durée de l'aperçu": "Peek duration",
        "Rien en lecture": "Nothing playing", "Gauche": "Left", "Droite": "Right", "Boîtier": "Case", "Batterie non communiquée par ces écouteurs": "These earbuds do not report their battery", "Ce Mac": "This Mac", "en cours": "playing", "Continuer ici": "Continue here", "Continuer ici, à": "Continue here, at", "Lecture depuis %@": "Playing from %@",
        "Sur le Mac": "On the Mac", "Sur ce téléphone": "On this phone",
        "En pause": "Paused", "Introuvable sur YouTube": "Not found on YouTube", "Lancer le mix": "Start the mix", "Lancer l’album": "Play the album",
        "Notifications dans l'îlot": "Notifications in the island", "Appareils": "Devices", "Musique": "Music", "Luminosité": "Brightness", "Deezer": "Deezer", "Fermer la bannière de macOS": "Dismiss the macOS banner", "Notifications": "Notifications", "Tout effacer": "Clear all", "Rien de neuf": "Nothing new", "1 autre message": "1 more message", "%d autres messages": "%d more messages", "Toi": "You", "Effacer": "Clear",
        "la playlist": "playlist", "l’album": "album", "l’artiste": "artist", "ta": "your", "tes": "your",
        "bibliothèque": "library", "titres likés": "liked songs", "coups de cœur": "favorites",
        // Calendrier
        "Agendas": "Calendars", "Couleur de l'agenda dans l'alerte": "Calendar color in the alert", "Météo les jours vides": "Weather on empty days",
        "Prévenir avant l'évènement": "Alert before the event", "Prévenir quand il faut partir": "Alert when it's time to leave",
        "Son avant un évènement": "Sound before an event", "Toujours la vue du mois": "Always show the month view",
        "Rien de prévu aujourd'hui": "Nothing planned today", "Rien de prévu": "Nothing planned",
        "Vider": "Clear",
        "Précédemment": "Earlier",
        "Ouvrir dans": "Open in",
        "Confirmer": "Confirm",
        "Pas concerné": "Not affected",
        "Dans l’îlot ouvert, glisse à deux doigts vers la gauche pour l’agenda (et vers la droite pour les notifications) ; au bout, ça rebondit.":
            "In the open island, swipe left with two fingers for the agenda (and right for notifications); at the end it bounces.",
        "Mirror n'a pas accès au Calendrier : Réglages Système → Confidentialité et sécurité → Calendriers.":
            "Mirror can't access Calendar: System Settings → Privacy & Security → Calendars.",
        "Accent": "Accent", "Blanc": "White", "Symboles": "Symbols", "Mix": "Mix", "Studio": "Studio", "Sport": "Sport",
        "Modèles 3D": "3D models", "Sonner à chaque heure": "Chime every hour", "Garder éveillé": "Keep awake",
        "Montrer sur l'économiseur d'écran": "Show on the screen saver",
        // Téléphone
        "Téléphones connectés": "Connected phones", "Téléphone connecté ✓": "Phone connected ✓", "Téléphone connecté": "Phone connected", "Mirror est prêt : musique, notifications et fichiers entre ton Mac et ton téléphone.": "Mirror is ready: music, notifications and files between your Mac and your phone.", "Connecter un autre téléphone": "Connect another phone",
        
        
        "Valable 10 minutes, une seule fois.": "Valid for 10 minutes, one use.",
        "Empreinte de ce Mac": "This Mac's fingerprint",
        "Le téléphone doit être sur le même réseau que le Mac.": "The phone must be on the same network as the Mac.",
        "Le Mac n'est connecté à aucun réseau.": "The Mac isn't connected to any network.",
        "Rechercher une mise à jour": "Check for updates",
        "La lecture du média système utilise mediaremote-adapter (Jonas van den Berg, licence BSD-3).":
            "System media playback uses mediaremote-adapter (Jonas van den Berg, BSD-3 license).",
        // Spotify (carte)
        "Compte relié": "Account linked", "Connexion dans le navigateur…": "Signing in in your browser…", "Pas relié": "Not linked",
        "Déconnecter": "Disconnect", "Connecter Spotify": "Connect Spotify",
        "Relie ton compte Spotify (Premium) pour voir la file, chercher et ajouter des titres comme avec Apple Music. Rien n’est demandé à Spotify tant que l’îlot est fermé. La file de Spotify se lit seulement : on ne peut pas la réordonner.": "Link your Spotify account (Premium) to see the queue, search and add songs like with Apple Music. Nothing is requested from Spotify while the island is closed. Spotify’s queue is read-only: it can’t be reordered.",
        // Fichiers (carte)
        "Déposer pour envoyer": "Drop to send", "Aucun téléphone branché": "No phone connected", "Déposer sur un téléphone": "Drop on a phone",
        "Dépose sur un téléphone": "Drop on a phone", "Annuler ": "Cancel", "Fermer": "Close", "Afficher dans le Finder": "Show in Finder",
        "Préparation du dossier…": "Preparing the folder…", "N'est pas arrivé": "Didn't arrive", "Envoyé": "Sent", "Reçu": "Received",
        "Envoyé à %@": "Sent to %@", "Reçu de %@": "Received from %@",
        // Liste
        "À suivre": "Up Next", "Rechercher un titre": "Search for a song", "Rien trouvé": "Nothing found",
        "Ensuite": "Next", "À la fin": "Last",
        // Qualité audio
        "Sortie": "Output", "Format de sortie": "Output format", "Morceau": "Track", "Volume du Mac": "Mac volume",
        "Mirror dans le chemin du son": "Mirror in the signal path", "Mode audiophile": "Audiophile mode", "Oui": "Yes", "Non": "No",
        "Muet": "Muted", "Rien d'indiqué par l'app": "Not provided by the app", "Réglé sur la sortie (molette)": "Set on the output (knob)",
        "Mode audiophile : Mirror ne retraite jamais le son. Plus de fondu quand tu changes de source, et le volume général de Mirror (pour les cartes son à molette) est désactivé. Les sources ne s'arrêtent plus en douceur, mais le signal part tel quel vers la sortie.":
            "Audiophile mode: Mirror never processes the sound. No more fades when you switch source, and Mirror's master volume (for sound cards with a knob) is turned off. Sources no longer stop gently, but the signal goes untouched to the output.",
        "À savoir : un volume du Mac sous 100 % est appliqué en numérique par macOS ; Bluetooth et AirPlay compressent toujours le son ; pour du Hi-Res, la fréquence de la sortie doit suivre celle du morceau (Configuration audio et MIDI). Mirror ne peut pas lire la fréquence réelle jouée par Apple Music en streaming : la ligne « Morceau » n'apparaît que si l'app la donne.":
            "Good to know: a Mac volume below 100% is applied digitally by macOS; Bluetooth and AirPlay always compress the sound; for Hi-Res, the output rate must follow the track's (Audio MIDI Setup). Mirror can't read the real rate Apple Music plays when streaming: the “Track” line only shows if the app provides it.",
        "Résultats": "Results", "Ajouté": "Added", "En premier": "Play next", "En dernier": "Play last",
        "Rechercher": "Search", "Dépose sur un téléphone ": "Drop on a phone",
        // Textes calculés (voir tr())
        "Envoyé à ": "Sent to ", "Reçu de ": "Received from ", "Vers ": "To ", "De ": "From ", "à ": "to ", "Échec": "Failed",
        "dépasse 1 Go": "is over 1 GB", "Impossible de compresser ": "Couldn't compress ",
        "Mirror retraite le son en ce moment (fondu ou volume général). Ce n'est pas du « bit perfect ».": "Mirror is processing the sound right now (fade or master volume). This is not “bit perfect”.",
        "La liaison ": "The ", " compresse le son : ce n'est pas du « bit perfect », quel que soit le réglage.": " link compresses the sound: this is not “bit perfect”, whatever the setting.",
        "Le volume du Mac est à ": "The Mac volume is at ", " : sous 100 %, macOS réduit le signal numériquement (sauf DAC à volume matériel). Pour le « bit perfect », règle le volume sur l'ampli ou le DAC et laisse le Mac à 100 %.": ": below 100%, macOS reduces the signal digitally (except DACs with hardware volume). For “bit perfect”, set the volume on your amp or DAC and leave the Mac at 100%.",
        "Le morceau est en ": "The track is ", " mais la sortie tourne à ": " but the output runs at ", " : macOS rééchantillonne. Règle la fréquence de la sortie dans « Configuration audio et MIDI ».": ": macOS resamples. Set the output rate in “Audio MIDI Setup”.",
        "Mirror ne touche pas au son. Rien de détecté qui altère le signal.": "Mirror doesn't touch the sound. Nothing detected that alters the signal.",
        "Rien de détecté qui altère le signal. Pour que Mirror ne le retraite jamais, active le mode audiophile.": "Nothing detected that alters the signal. To make sure Mirror never processes it, turn on audiophile mode.",
    ]
}
