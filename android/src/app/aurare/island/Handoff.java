package app.aurare.island;

import android.content.Context;
import android.media.session.MediaController;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

/** « Reprendre ici » : le titre du Mac continue sur Apple Music du téléphone, à la même seconde. */
final class Handoff {
    private static final String APPLE_MUSIC = "com.apple.android.music";
    private final Context ctx;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Host host;
    private int state;   // 0 : rien en cours, 1 : on attend qu'Apple Music joue

    /** Ce que Handoff demande à l'îlot. */
    interface Host {
        void toast(String text);
        void busy();                       // une reprise commence : cacher la puce
        void done(boolean moved);          // fini ; moved : le téléphone joue, l'îlot doit le montrer
    }

    Handoff(Context ctx, Host host) { this.ctx = ctx; this.host = host; }

    boolean idle() { return state == 0; }

    /**
     * Demande à Apple Music (téléphone) de jouer le même titre, se cale sur la même seconde, puis met le Mac
     * en pause. Le Mac continue de jouer tant qu'Apple Music n'a pas démarré : pas de silence si ça échoue.
     */
    void start(final Now from) {
        if (from == null || !from.mac || state != 0) return;
        state = 1;
        host.busy();
        host.toast("Apple Music : recherche de « " + from.title + " »…");
        final String query = (from.title + " " + from.artist).trim();
        android.os.Bundle extras = new android.os.Bundle();
        extras.putString(android.provider.MediaStore.EXTRA_MEDIA_FOCUS, "vnd.android.cursor.item/audio");
        extras.putString(android.provider.MediaStore.EXTRA_MEDIA_TITLE, from.title);
        extras.putString(android.provider.MediaStore.EXTRA_MEDIA_ARTIST, from.artist);
        MediaController apple = PhoneWatch.controllerFor(APPLE_MUSIC);
        try {
            if (apple != null) {
                apple.getTransportControls().playFromSearch(query, extras);   // Apple Music déjà ouvert : sans changer d'écran
            } else {
                android.content.Intent i = new android.content.Intent(android.provider.MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH);
                i.setPackage(APPLE_MUSIC);
                i.putExtras(extras);
                i.putExtra(android.app.SearchManager.QUERY, query);
                i.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK);
                ctx.startActivity(i);
            }
        } catch (RuntimeException e) {
            state = 0;
            host.toast("Apple Music n'a pas pu être lancé (est-il installé ?)");
            host.done(false);
            return;
        }
        final long started = SystemClock.elapsedRealtime();
        final Runnable[] poll = new Runnable[1];
        poll[0] = () -> {
            MediaController c = PhoneWatch.controllerFor(APPLE_MUSIC);
            android.media.MediaMetadata m = c == null ? null : c.getMetadata();
            android.media.session.PlaybackState st = c == null ? null : c.getPlaybackState();
            String t = m == null ? "" : String.valueOf(m.getString(android.media.MediaMetadata.METADATA_KEY_TITLE));
            boolean playing = st != null && st.getState() == android.media.session.PlaybackState.STATE_PLAYING;
            if (playing && sameTitle(t, from.title)) {
                // C'est le bon titre : même seconde que le Mac (+ le temps passé), puis le Mac se tait.
                c.getTransportControls().seekTo(from.now());
                RemoteService.macCommand("pause", null);
                state = 0;
                host.done(true);
            } else if (SystemClock.elapsedRealtime() - started > 15000) {
                state = 0;
                // On garde de quoi comprendre ce qui s'est passé (visible dans les réglages, sous « Mises à jour »).
                String seen = c == null ? "aucune session Apple Music sur le téléphone"
                        : "Apple Music " + (playing ? "joue" : "ne joue pas") + " « " + t + " »";
                ctx.getSharedPreferences("island", Context.MODE_PRIVATE).edit()
                        .putString("crash.note", "Reprendre ici : cherché « " + query + " » ; " + seen).apply();
                host.toast("Apple Music n'a pas lancé ce titre (" + seen + ") : le Mac continue.");
                host.done(false);
            } else {
                main.postDelayed(poll[0], 400);
            }
        };
        main.postDelayed(poll[0], 800);
    }

    /** Même titre malgré les « (feat. …) », « - Single », accents et majuscules. */
    static String plain(String t) {
        String x = java.text.Normalizer.normalize(t == null ? "" : t, java.text.Normalizer.Form.NFD).replaceAll("\\p{M}", "").toLowerCase();
        x = x.replaceAll("\\(.*?\\)|\\[.*?\\]", " ").replaceAll("\\s+-\\s+.*$", " ");
        return x.replaceAll("[^a-z0-9]+", " ").trim();
    }

    static boolean sameTitle(String a, String b) {
        String x = plain(a), y = plain(b);
        return !x.isEmpty() && !y.isEmpty() && (x.contains(y) || y.contains(x));
    }
}
