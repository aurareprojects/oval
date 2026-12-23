package app.aurare.island;

import android.content.Context;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;

/**
 * Langue de l'interface : Automatique (celle du téléphone), Français ou English (réglage « Langue »).
 * Les textes sont écrits en français ; `Tr.t("…")` rend la version anglaise quand la langue est l'anglais.
 * Un texte absent du dictionnaire reste en français.
 */
final class Tr {
    private static final Map<String, String> EN = new HashMap<>();
    private static Context ctx;

    private static void add(String fr, String en) { EN.put(fr, en); }

    static {
        add("Ce Mac", "This Mac"); add("Ce téléphone", "This phone"); add("en cours", "playing");
        add("Continuer ici, à", "Continue here, at"); add("Le titre n'a pas pu être lancé ici", "Couldn't play this song here");
        add("Sur le Mac", "On the Mac"); add("Sur ce téléphone", "On this phone"); add("Sur le téléphone", "On the phone"); add("Reprendre ici", "Play here");
        add("Reprendre sur le Mac", "Play on Mac"); add("Le Mac cherche le titre…", "The Mac is looking for it…"); add("Agenda", "Agenda"); add("Ordinateur injoignable", "Computer unreachable"); add("Spotify ne voit pas le Mac : ouvre Spotify dessus", "Spotify can’t see the Mac: open Spotify on it"); add("Spotify ne voit pas ce téléphone : ouvre Spotify dessus", "Spotify can’t see this phone: open Spotify on it"); add("Rien aujourd'hui", "Nothing today"); add("Haut-parleur", "Speaker"); add("Écouteurs Bluetooth", "Bluetooth headphones"); add("Écouteurs", "Headphones");
        add("Notifications", "Notifications"); add("Tout effacer", "Clear all"); add("Rien de neuf", "Nothing new"); add("1 autre message", "1 more message"); add("%d autres messages", "%d more messages"); add("Effacer", "Clear");
        add("Précédemment", "Earlier");
        add("Envoyer au Mac", "Send to Mac"); add("Galerie", "Photos"); add("Fichiers", "Files");
        add("Ouvrir", "Open"); add("Annuler", "Cancel"); add("Fermer", "Close"); add("Fichier", "File"); add("Allume « Fichiers » dans Réglages › Expérimental", "Turn on “Files” in Settings › Experimental");
        add("Reçu du Mac", "Received from the Mac"); add("Envoi au Mac", "Sending to the Mac"); add("Envoyé au Mac", "Sent to the Mac");
        add("Enregistré dans Téléchargements", "Saved in Downloads"); add("N'est pas arrivé", "Didn't arrive");
        add("Impossible d'ouvrir l'application", "Can't open the app");
        add("Répondre", "Reply"); add("Reçu du Mac · toucher pour ouvrir", "From the Mac · tap to open");
        add("Notifications passées par l'îlot", "Notifications shown in the island");
        add("Vider", "Clear");
        add("Confirmer", "Confirm");
        add("Lancer le mix", "Start the mix");
        add("Lancer l’album", "Play the album");
        add("Lancer la station", "Start the station");
        add("Artiste", "Artist");
        add("En pause", "Paused");
        add("Active d'abord « Îlot au-dessus de la barre d'état » et « Lire ce que joue le téléphone »", "First turn on “Island above the status bar” and “Read what the phone plays”");
        add("Je n'ai pas pu finir. Réessaie, sans toucher l'écran le temps que ça se fasse.", "I couldn't finish. Try again, without touching the screen while it works.");
        add("C'est fait : Mirror remplace l'affichage d'Android", "Done: Mirror replaces Android's display");
        add("C'est remis comme avant", "Everything is back as it was");
        add("Minuteur", "Timer"); add("Chrono", "Stopwatch"); add("Appel", "Call"); add("Enregistrement", "Recording"); add("Itinéraire", "Directions");
        add("Partage de connexion", "Hotspot"); add("Lampe torche", "Flashlight"); add("Allumée", "On"); add("Éteinte", "Off");
                add("Batterie non communiquée par ces écouteurs", "These earbuds do not report their battery");
        add("Déconnectés", "Disconnected");
        add("Allumer", "Turn on"); add("Éteindre", "Turn off");
        add("Arrêter", "Stop"); add("Redémarrer", "Restart"); add("Terminé", "Done"); add("Arrivé", "Arrived"); add("Réveil", "Alarm"); add("Minuteur terminé", "Timer done");
        add("Silence", "Silent"); add("Vibreur", "Vibrate"); add("Sonnerie", "Ring");
        add("Une mise à jour de Mirror attend ton accord", "A Mirror update needs your OK");
        add("La réponse n'est pas partie", "The reply wasn't sent");
        add("Aucune appli pour ouvrir ce fichier", "No app can open this file");
        add("Rien à envoyer", "Nothing to send"); add("Mirror n'est pas relié au Mac", "Mirror isn't linked to the Mac");
        add("Réglage de la position", "Position setup");
        add("À suivre", "Up Next"); add("Résultats", "Results"); add("Rechercher un titre", "Search for a song");
        add("Rien de prévu", "Nothing up next"); add("Rien trouvé", "Nothing found"); add("Ajouté", "Added");
        add("En premier", "Play next"); add("En dernier", "Play last");
        add("La télécommande de ton Mac", "Your Mac's remote"); add("Code à 6 chiffres", "6-digit code");
        add("Adresse du Mac (192.168....)", "Mac address (192.168....)"); add("Connecter", "Connect");
        add("Connecter mon Mac", "Connect my Mac");
        add("Dernière étape", "Last step"); add("Quelques autorisations, et ton Mac est dans ta poche.", "A few permissions, and your Mac is in your pocket.");
        add("Rester actif en arrière-plan", "Stay active in the background"); add("Garde le lien avec ton Mac ouvert", "Keeps the link with your Mac open");
        add("Sinon Android coupe le lien écran éteint", "Otherwise Android cuts the link when the screen is off"); add("L'îlot sur ton écran", "The island on your screen");
        add("Affiche l'îlot au-dessus des autres applis", "Shows the island above other apps");
        add("Appuie sur « Autoriser » dans la fenêtre qui s'ouvre.", "Tap “Allow” in the window that opens.");
        add("Appuie sur « Autoriser » (ou choisis « Sans restriction » pour Mirror).", "Tap “Allow” (or choose “Unrestricted” for Mirror).");
        add("Touche Mirror dans la liste, puis l'interrupteur en haut.", "Tap Mirror in the list, then the switch at the top."); add("Plus tard", "Later"); add("Îlot coupé", "Island off"); add("L'îlot est coupé par Android", "Android turned the island off"); add("Touche pour le réactiver (écran verrouillé, volume…)", "Tap to turn it back on (lock screen, volume…)"); add("L'îlot est coupé", "The island is off"); add("Android a arrêté le service de Mirror (souvent après « Forcer l'arrêt »). Sans lui, l'îlot ne s'affiche pas sur l'écran verrouillé. Dans la page qui s'ouvre, touche « Mirror, îlot » puis rallume-le.", "Android stopped Mirror's service (often after “Force stop”). Without it, the island is not shown on the lock screen. On the page that opens, tap “Mirror, îlot” and turn it back on."); add("Réactiver", "Turn on"); add("Plus me le dire", "Don't tell me again"); add("Applications installées", "Installed apps"); add("Applications téléchargées", "Downloaded apps"); add("Utiliser Mirror", "Use Mirror");
        add("Touche « Applications installées », puis Mirror, puis l'interrupteur.", "Tap “Installed apps”, then Mirror, then the switch.");
        add("Touche « Applications téléchargées », puis Mirror, puis l'interrupteur.", "Tap “Downloaded apps”, then Mirror, then the switch.");
        add("Touche Mirror dans la liste (ou « Applications téléchargées »), puis l'interrupteur.", "Tap Mirror in the list (or “Downloaded apps”), then the switch."); add("Saisir l'adresse à la main", "Enter the address by hand"); add("Préférences", "Preferences"); add("Téléphone", "Phone"); add("Scanne le QR code de ton Mac", "Scan your Mac's QR code"); add("La caméra ne sert qu'à lire ce code", "The camera only reads this code");
        add("Ta musique, à portée de pouce", "Your music, within thumb's reach"); add("Lecture, volume, file d'attente", "Playback, volume, queue");
        add("Tes notifications Mac", "Your Mac notifications"); add("Sur ton téléphone, en un coup d'œil", "On your phone, at a glance");
        add("Fichiers dans les deux sens", "Files both ways"); add("Partager vers le Mac en un geste", "Share to your Mac in one tap");
        add("Connexion chiffrée, uniquement sur ton Wi-Fi", "Encrypted, on your Wi-Fi only"); add("ou à la main", "or by hand");
        add("Vise le QR code de la fenêtre « Téléphone » du Mac", "Point at the QR code in the Mac's Phone window");
        add("Mirror, la télécommande de ton Mac", "Mirror, your Mac's remote");
        add("Continuer", "Continue");
        add("Pour parler à ton Mac, Android va te demander deux autorisations : le réseau local (c'est le Wi-Fi de la maison) et les notifications (celle qui garde le lien ouvert).\n\nMirror ne lit ni tes messages, ni tes photos, ni ton écran. Les fonctions qui en ont besoin sont dans Réglages › Expérimental, éteintes tant que tu ne les allumes pas.",
                "To talk to your Mac, Android will ask for two permissions: local network (your home Wi-Fi) and notifications (the one that keeps the link open).\n\nMirror does not read your messages, photos or screen. Features that need more are in Settings › Experimental, off until you turn them on.");
        add("Sur le Mac : Préférences → Téléphone", "On the Mac: Preferences → Phone");
        add("Code refusé : rouvre la fenêtre sur le Mac.", "Code refused: reopen the window on the Mac.");
        add("C'est bien ton Mac ?", "Is this your Mac?");
        add("La fenêtre « Téléphone » du Mac affiche la même empreinte :", "The Mac's “Phone” window shows the same fingerprint:");
        add("Oui, c'est la même", "Yes, it matches");
        add("Non", "No");
        add("Ce n'est pas le Mac du QR code : scanne-le à nouveau.", "This isn't the Mac from the QR code: scan it again.");
        add("Mac injoignable : vérifie l'adresse et le Wi-Fi.", "Mac unreachable: check the address and Wi-Fi.");
        add("Impossible d'ouvrir le relais : redémarre l'appli.", "Couldn't open the relay: restart the app.");
        add("Téléchargement de la mise à jour…", "Downloading the update…");
        add("Déjà à jour (", "Already up to date ("); add("Mise à jour impossible : ", "Update failed: ");
        add("Playlist ouverte dans Apple Music : appuie sur lecture", "Playlist opened in Apple Music: press play");
        add("Apple Music : recherche de « ", "Apple Music: looking for “");
    }

    static void init(Context c) { ctx = c.getApplicationContext(); }

    /** « auto », « fr » ou « en ». */
    static String choice() {
        return ctx == null ? "auto" : ctx.getSharedPreferences("island", Context.MODE_PRIVATE).getString("lang", "auto");
    }

    static void setChoice(String choice) {
        if (ctx != null) ctx.getSharedPreferences("island", Context.MODE_PRIVATE).edit().putString("lang", choice).apply();
    }

    /** La langue réellement utilisée : « fr » ou « en ». */
    static String code() {
        String c = choice();
        if (c.equals("fr") || c.equals("en")) return c;
        return Locale.getDefault().getLanguage().equals("fr") ? "fr" : "en";
    }

    static String t(String fr) {
        if (code().equals("fr")) return fr;
        String en = EN.get(fr);
        return en == null ? fr : en;
    }
}
