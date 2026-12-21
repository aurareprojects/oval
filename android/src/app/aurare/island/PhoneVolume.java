package app.aurare.island;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.session.PlaybackState;

/** Le volume de la musique de CE téléphone : de 10 % en 10 %, comme le Mac, avec la pause à zéro et la reprise en remontant. */
final class PhoneVolume {
    private PhoneVolume() {}

    /** L'app mise en pause parce que le volume est tombé à zéro (vide : une app sans lecteur déclaré). Elle repart en remontant. */
    static String zeroApp;
    /** Le contexte de l'appli (posé par le service) : les lancements de la liste n'en reçoivent pas. */
    static Context app;

    /** On lance la lecture de ce téléphone avec sa musique à zéro : elle jouerait sans qu'on entende rien. Elle remonte à 10 %. */
    static void makeAudible(Context context) {
        android.media.AudioManager audio = context.getSystemService(android.media.AudioManager.class);
        int music = android.media.AudioManager.STREAM_MUSIC;
        if (audio.getStreamVolume(music) > 0) return;
        zeroApp = null;
        audio.adjustStreamVolume(music, android.media.AudioManager.ADJUST_UNMUTE, 0);
        audio.setStreamVolume(music, Math.max(1, Math.round(audio.getStreamMaxVolume(music) * .1f)), 0);
    }

    /** Une app fait du son sur ce téléphone, là, maintenant (avec ou sans lecteur déclaré). Une app en pause n'y est plus. */
    static boolean sounding(android.media.AudioManager audio) {
        for (android.media.AudioPlaybackConfiguration playing : audio.getActivePlaybackConfigurations()) {
            int usage = playing.getAudioAttributes().getUsage();
            if (usage == AudioAttributes.USAGE_MEDIA || usage == AudioAttributes.USAGE_GAME) return true;
        }
        return false;
    }

    /** Une touche de volume du Mac pendant que c'est ce téléphone qu'on écoute. */
    static void fromMac(Context context, int way) {
        Island island = RemoteService.islandNow();
        if (island != null && way != 0) step(context.getSystemService(android.media.AudioManager.class), island, way);
    }

    /** Un cran du volume de la musique du téléphone : en pause à zéro, ça repart en remontant. */
    static void step(android.media.AudioManager audio, Island island, int way) {
            int music = android.media.AudioManager.STREAM_MUSIC;
            android.media.session.MediaController c = zeroApp == null ? PhoneWatch.phoneController() : zeroApp.isEmpty() ? null : PhoneWatch.controllerFor(zeroApp);
            int tenth = tenthStep(audio, music, way);
            int now = audio.getStreamVolume(music);
            boolean playing = c != null && c.getPlaybackState() != null && c.getPlaybackState().getState() == PlaybackState.STATE_PLAYING;
            if (now == 0 && playing) { zeroApp = c.getPackageName(); c.getTransportControls().pause(); }
            else if (now == 0 && zeroApp == null && audio.isMusicActive()) { zeroApp = ""; mediaKey(audio, android.view.KeyEvent.KEYCODE_MEDIA_PAUSE); }   // une app sans lecteur déclaré : comme un casque
            else if (now > 0 && zeroApp != null) {
                if (zeroApp.isEmpty()) mediaKey(audio, android.view.KeyEvent.KEYCODE_MEDIA_PLAY);
                else if (c != null && !playing) c.getTransportControls().play();
                zeroApp = null;
            }
            if (island.canGauge()) island.gauge(tenth / 10f, zeroApp != null);
    }

    /** Le volume du téléphone va de 10 % en 10 %, comme sur le Mac (Android n'a que 15 crans : 6,7 % chacun). Rend le nouveau dixième (0 à 10). */
    static int tenthStep(android.media.AudioManager audio, int stream, int way) {
        int max = audio.getStreamMaxVolume(stream);
        double now = audio.getStreamVolume(stream) * 10.0 / max;
        int tenth = way > 0 ? (int) Math.floor(now + 0.01) + 1 : (int) Math.ceil(now - 0.01) - 1;
        tenth = Math.max(0, Math.min(10, tenth));
        int before = audio.getStreamVolume(stream);
        int target = (int) (way > 0 ? Math.ceil(tenth * max / 10.0) : Math.floor(tenth * max / 10.0));
        if (target == before && tenth > 0 && tenth < 10) target += way > 0 ? 1 : -1;      // jamais deux pressions pour un cran
        audio.setStreamVolume(stream, Math.max(0, Math.min(max, target)), 0);
        return tenth;
    }

    private static void mediaKey(android.media.AudioManager audio, int code) {
        audio.dispatchMediaKeyEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_DOWN, code));
        audio.dispatchMediaKeyEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_UP, code));
    }

    // --- Fondu de lecture / pause (comme sur le Mac) ---------------------------------------------------------

    private static final android.os.Handler main = new android.os.Handler(android.os.Looper.getMainLooper());
    private static int token;          // un nouveau fondu annule le précédent
    private static int full = -1;      // le volume de la musique avant le fondu (rendu à la fin)

    /**
     * Lecture ou pause en fondu : à la pause le volume du média descend en 0,3 s, puis `act` met en pause et le volume est rendu ;
     * à la lecture il part de zéro, `act` lance, et il remonte en 0,35 s une fois le son là. Le volume de la personne ne change pas.
     */
    static void fade(Context context, boolean playing, Runnable act) {
        if (context == null) { act.run(); return; }
        android.media.AudioManager audio = context.getSystemService(android.media.AudioManager.class);
        int stream = android.media.AudioManager.STREAM_MUSIC;
        final int mine = ++token;
        int now = audio.getStreamVolume(stream);
        if (full < 0) full = now;      // en plein fondu, on garde le volume d'origine
        final int target = full;
        if (target <= 0 || zeroApp != null) { full = -1; act.run(); return; }
        if (playing) {
            ramp(audio, stream, now, 0, 300, mine, () -> {
                act.run();
                main.postDelayed(() -> { if (mine == token) { audio.setStreamVolume(stream, target, 0); full = -1; } }, 350);
            });
        } else {
            audio.setStreamVolume(stream, 0, 0);
            act.run();
            main.postDelayed(() -> { if (mine == token) ramp(audio, stream, 0, target, 350, mine, () -> full = -1); }, 160);
        }
    }

    /** Descend ou monte le volume par crans, sur `ms` millisecondes. */
    private static void ramp(android.media.AudioManager audio, int stream, int from, int to, long ms, int mine, Runnable done) {
        int steps = Math.abs(to - from);
        if (steps == 0) { done.run(); return; }
        long each = Math.max(ms / steps, 12);
        final int[] i = {0};
        Runnable tick = new Runnable() {
            @Override public void run() {
                if (mine != token) return;
                i[0]++;
                audio.setStreamVolume(stream, from + (to > from ? i[0] : -i[0]), 0);
                if (i[0] >= steps) done.run(); else main.postDelayed(this, each);
            }
        };
        main.postDelayed(tick, each);
    }
}
