package app.aurare.island;

import android.content.Context;
import android.content.SharedPreferences;

/**
 * Les fonctions « expérimentales » (voir docs/DECOUPAGE.md) : toutes éteintes tant que la personne ne les a pas
 * allumées dans Réglages › Expérimental, et leur droit n'est demandé qu'à ce moment-là.
 * Le socle (lecteur, télécommande, pont avec le téléphone) n'en dépend pas.
 */
final class Experiments {
    private Experiments() { }

    /** Les lecteurs de musique que le pont suit de base (paquet Android de chaque app). */
    private static final String[] MUSIC = {
        "com.apple.android.music", "deezer.android.app", "com.spotify.music", "com.aspiro.tidal",
        "com.google.android.apps.youtube.music", "com.amazon.mp3", "com.soundcloud.android",
    };

    /** Calage de la pilule livré avec l'appli (valeurs d'Andy, 21/12) : « Remettre par défaut » y revient. */
    static float nudge(String axis) {
        switch (axis) {
            case "x": return 1;
            case "y": return 4;
            case "w": return -16;
            case "h": return -4;
            default: return 0;
        }
    }

    static SharedPreferences prefs(Context c) { return c.getSharedPreferences("island", Context.MODE_PRIVATE); }

    static boolean notifications(Context c) { return NotifCard.enabled(c); }
    static boolean live(Context c) { return Live.enabled(c); }
    /** Vidéos, vocaux, sites web, autres apps : montrés comme lecteurs seulement si on l'a demandé. */
    /** Envoyer des fichiers au Mac (menu Partager) et en recevoir : éteint tant qu'on ne l'a pas demandé. */
    static boolean files(Context c) { return prefs(c).getBoolean("exp.files", false); }

    /** L'entrée « Mirror (Mac) » du menu Partager n'existe que quand la fonction est allumée. */
    static void syncShareTarget(Context c) {
        c.getPackageManager().setComponentEnabledSetting(new android.content.ComponentName(c, ShareActivity.class),
                files(c) ? android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED : android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                android.content.pm.PackageManager.DONT_KILL_APP);
    }

    static boolean otherMedia(Context c) { return prefs(c).getBoolean("exp.media", false); }

    static boolean music(String pkg) {
        for (String known : MUSIC) if (known.equals(pkg)) return true;
        return false;
    }

    /** Ce lecteur de téléphone entre-t-il dans le pont ? */
    static boolean followed(Context c, String pkg) { return music(pkg) || otherMedia(c); }

    /** Une notification a-t-elle une raison d'être regardée ? Sinon on ne la lit même pas. */
    static boolean anyNotificationUse(Context c) { return notifications(c) || live(c) || OneUi.on(c); }

    /** Nouvelle version « de base » : les réglages expérimentaux repartent de zéro, une seule fois. */
    static void resetOnce(Context c) {
        SharedPreferences p = prefs(c);
        if (p.getInt("edition.reset", 0) >= 1) return;
        p.edit().putBoolean("notifs.island", false).putBoolean("live.island", false).remove("exp.media").putInt("edition.reset", 1).apply();
    }
}
