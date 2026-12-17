package app.aurare.island;

/**
 * Ce qui se passe sur le téléphone et mérite l'îlot, comme la Dynamic Island d'un iPhone.
 * Règles pures (aucune classe Android), testées par `sh android/test/run.sh`.
 */
final class LiveRules {
    private LiveRules() { }

    /** Dans l'ordre de priorité : si deux choses sont en cours, la première de la liste est montrée. */
    enum Kind { CALL, ALARM, TIMER, STOPWATCH, RECORD, NAVIGATION, HOTSPOT, MIC, CAMERA, TORCH }

    /**
     * À quoi correspond une notification, d'après ce qu'elle déclare. `null` : rien pour l'îlot.
     * `category` : la catégorie Android ; `chrono` : elle affiche un compteur ; `down` : ce compteur descend.
     */
    static Kind of(String pkg, String category, String channel, boolean ongoing, boolean chrono, boolean down, boolean media) {
        if (media) return null;
        String app = lower(pkg), cat = lower(category), chan = lower(channel);
        boolean clockApp = app.contains("deskclock") || app.contains("clockpackage") || app.endsWith(".clock");
        // L'Horloge de Google ne marque pas son minuteur « en cours » : son canal suffit.
        if (!ongoing && !(clockApp && (chan.equals("timers") || chan.equals("stopwatch")))) return null;
        if (cat.equals("call")) return Kind.CALL;
        // Un minuteur ou un réveil qui sonne (Samsung : canal « firing »), sans compteur : c'est à nous de proposer Arrêter.
        if (clockApp && chan.contains("firing") && !chrono) return Kind.ALARM;
        // L'enregistreur d'écran (Samsung : « smartcapture ») passe avant le trajet : les deux peuvent durer en même temps.
        boolean recorder = app.contains("recorder") || app.contains("voicenote") || app.contains("voicememo") || app.contains("smartcapture")
                || app.contains("screenrecord") || (app.equals("com.android.systemui") && chan.contains("record")) || chan.contains("recording");
        if (recorder) return Kind.RECORD;
        if (cat.equals("navigation") || app.equals("com.google.android.apps.maps")) return Kind.NAVIGATION;
        boolean clock = app.contains("deskclock") || app.contains("clockpackage") || app.endsWith(".clock");
        if (cat.equals("stopwatch") || (clock && chan.contains("stopwatch"))) return Kind.STOPWATCH;
        if ((chrono && down) || (clock && chan.contains("timer"))) return Kind.TIMER;
        if (clock && chrono) return Kind.STOPWATCH;
        return null;
    }

    private static final java.util.regex.Pattern LEFT = java.util.regex.Pattern.compile("\u23f3(\\d+):(\\d\\d):(\\d\\d)");

    /**
     * L'Horloge de Google dessine son compteur elle-même, mais écrit le temps restant dans la clé de tri de sa
     * notification (« …|RUNNING|…|⏳0:05:00 »). Rend ces secondes, ou -1.
     */
    static long timerLeft(String sortKey) {
        if (sortKey == null) return -1;
        java.util.regex.Matcher m = LEFT.matcher(sortKey);
        return m.find() ? Long.parseLong(m.group(1)) * 3600 + Long.parseLong(m.group(2)) * 60 + Long.parseLong(m.group(3)) : -1;
    }

    private static final java.util.regex.Pattern DISTANCE =
            java.util.regex.Pattern.compile("(\\d+(?:[.,]\\d+)?)[\\s\\u00a0\\u202f]?(km|mi|ft|m)(?![\\p{L}])");

    /** « Dans 250 m, tournez à droite » → « 250 m ». Vide : pas de distance. */
    static String distance(String text) {
        if (text == null) return "";
        java.util.regex.Matcher m = DISTANCE.matcher(text);
        return m.find() ? m.group(1) + " " + m.group(2) : "";
    }

    /**
     * Dans combien de ms le chiffre d'un compteur change. `when` : sa fin s'il descend, son départ s'il monte.
     * Un compteur qui descend affiche les secondes arrondies au-dessus : il change quand il reste un nombre entier de secondes.
     */
    static long nextTick(long when, boolean down, long now) {
        long into = Math.floorMod(down ? when - now : now - when, 1000L);
        if (down) return (into == 0 ? 1000 : into) + 15;
        return 1000 - into + 15;
    }

    /** 75 s → « 1:15 », 3 725 s → « 1:02:05 ». */
    static String clock(long seconds) {
        long s = Math.max(seconds, 0), h = s / 3600, m = s / 60 % 60;
        String end = (s % 60 < 10 ? ":0" : ":") + s % 60;
        return h > 0 ? h + (m < 10 ? ":0" : ":") + m + end : m + end;
    }

    private static String lower(String s) { return s == null ? "" : s.toLowerCase(java.util.Locale.ROOT); }
}
