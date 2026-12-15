package app.aurare.island;

import android.content.ComponentName;
import android.content.SharedPreferences;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.os.Handler;
import android.os.Looper;
import android.service.notification.NotificationListenerService;
import java.util.*;
import org.json.JSONObject;

/**
 * « Mode ordinateur » : quand Deezer se met à jouer sur le téléphone, on le met en pause
 * et on demande au Mac de jouer le même titre. Le téléphone ne sert plus qu'à choisir.
 * Il faut l'accès aux notifications d'Android : c'est lui qui laisse lire les lecteurs ouverts.
 * Si le Mac n'y arrive pas, le téléphone reprend (voir `retake`).
 */
public class PhoneWatch extends NotificationListenerService {
    private static final String DEEZER = "deezer.android.app", APPLE = "com.apple.android.music";
    private static PhoneWatch instance;

    private final Handler main = new Handler(Looper.getMainLooper());
    private final Map<String, MediaController.Callback> watching = new HashMap<>();
    private final Map<String, MediaController> controllers = new HashMap<>();
    private MediaSessionManager manager;
    private MediaController last;           // celui qu'on a mis en pause

    /**
     * Mis de côté le 15/12 (Deezer et Apple Music n'aiment pas qu'on les pilote par-derrière,
     * et un compte pourrait être sanctionné). Le code reste ; remettre à `true` pour le réactiver
     * (et la ligne des réglages dans web/remote.html, et `handoffEnabled` côté Mac).
     */
    static final boolean AVAILABLE = false;

    /** Le mode est-il demandé dans les réglages de l'appli ? */
    static boolean enabled(android.content.Context context) {
        return AVAILABLE && context.getSharedPreferences("island", MODE_PRIVATE).getBoolean("pcMode", false);
    }

    /** Le Mac n'a pas pu jouer le titre : le téléphone le reprend. */
    static void retake() {
        PhoneWatch watch = instance;
        if (watch == null) return;
        watch.main.post(() -> {
            if (watch.last == null) return;
            watch.ignoreUntil = System.currentTimeMillis() + 4000;
            watch.last.getTransportControls().play();
        });
    }

    @Override public void onListenerConnected() {
        instance = this;
        restoreVolume();                    // un son resté coupé par un arrêt brutal
        manager = getSystemService(MediaSessionManager.class);
        ComponentName me = new ComponentName(this, PhoneWatch.class);
        manager.addOnActiveSessionsChangedListener(this::follow, me, main);
        follow(manager.getActiveSessions(me));
    }

    @Override public void onListenerDisconnected() {
        stopWatching();
        instance = null;
    }

    @Override public void onDestroy() {
        stopWatching();
        if (instance == this) instance = null;
        super.onDestroy();
    }

    private void stopWatching() {
        for (Map.Entry<String, MediaController> entry : controllers.entrySet())
            entry.getValue().unregisterCallback(watching.get(entry.getKey()));
        controllers.clear();
        watching.clear();
    }

    /** Toutes les apps qui jouent sur le téléphone (Oval mis à part) : l'îlot montre l'une d'elles. */
    private void follow(List<MediaController> list) {
        stopWatching();
        sessions.clear();
        if (list != null) {
            for (MediaController controller : list) {
                if (getPackageName().equals(controller.getPackageName())) continue;
                sessions.add(controller);
                final boolean handoffApp = DEEZER.equals(controller.getPackageName()) || APPLE.equals(controller.getPackageName());
                MediaController.Callback callback = new MediaController.Callback() {
                    @Override public void onPlaybackStateChanged(PlaybackState state) {
                        changed();
                        if (AVAILABLE && handoffApp && state != null && state.getState() == PlaybackState.STATE_PLAYING) check(controller);
                    }
                    @Override public void onMetadataChanged(MediaMetadata metadata) {
                        changed();
                        PlaybackState state = controller.getPlaybackState();
                        if (AVAILABLE && handoffApp && state != null && state.getState() == PlaybackState.STATE_PLAYING) check(controller);
                    }
                };
                controller.registerCallback(callback, main);
                controllers.put(controller.getPackageName(), controller);
                watching.put(controller.getPackageName(), callback);
            }
        }
        changed();
    }

    // --- Ce que joue le téléphone, pour l'îlot ---------------------------------------------

    private static final List<MediaController> sessions = new ArrayList<>();

    private void changed() {
        RemoteService.phoneChanged();
    }

    /** L'app qui joue, sinon la première en pause. */
    static MediaController phoneController() {
        MediaController first = null;
        for (MediaController c : sessions) {
            PlaybackState state = c.getPlaybackState();
            if (state != null && state.getState() == PlaybackState.STATE_PLAYING) return c;
            if (first == null && c.getMetadata() != null) first = c;
        }
        return first;
    }

    /** `null` : rien sur le téléphone. */
    static Now phoneNow() {
        MediaController c = phoneController();
        if (c == null || c.getMetadata() == null) return null;
        MediaMetadata m = c.getMetadata();
        String title = m.getString(MediaMetadata.METADATA_KEY_TITLE);
        if (title == null || title.isEmpty()) return null;
        PlaybackState state = c.getPlaybackState();
        Now now = new Now();
        now.mac = false;
        now.title = title;
        now.artist = m.getString(MediaMetadata.METADATA_KEY_ARTIST) == null ? "" : m.getString(MediaMetadata.METADATA_KEY_ARTIST);
        now.app = c.getPackageName();
        now.duration = Math.max(m.getLong(MediaMetadata.METADATA_KEY_DURATION), 0);
        if (state != null) {
            now.playing = state.getState() == PlaybackState.STATE_PLAYING;
            now.position = state.getPosition();
            now.at = state.getLastPositionUpdateTime();
        }
        android.graphics.Bitmap art = m.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART);
        if (art == null) art = m.getBitmap(MediaMetadata.METADATA_KEY_ART);
        if (art == null) art = m.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON);
        now.art = art;
        now.tint = Now.tintOf(art);
        return now;
    }

    private long ignoreUntil;               // le téléphone reprend : ce démarrage-là ne repart pas au Mac
    private boolean pending;                // un transfert est en cours
    private android.media.AudioManager audio;

    /**
     * Deezer joue : on coupe le son et on met en pause tout de suite (pour que le téléphone ne
     * s'entende pas), puis on lit le titre et on le passe au Mac. Le son revient ensuite.
     */
    private void check(MediaController controller) {
        if (System.currentTimeMillis() < ignoreUntil || !enabled(this) || !RemoteService.linked()) return;
        // Un nouveau départ pendant un transfert (skip rapide) : on repart pour un tour, sans quoi
        // le téléphone resterait à jouer.
        main.removeCallbacks(handOverTask);
        main.removeCallbacks(restoreTask);
        audio = getSystemService(android.media.AudioManager.class);
        if (!pending) {
            // Retenu sur le disque : si l'appli s'arrête avant, `onListenerConnected` le rend.
            getSharedPreferences("island", MODE_PRIVATE).edit()
                    .putInt("savedVolume", audio.getStreamVolume(android.media.AudioManager.STREAM_MUSIC)).apply();
        }
        pending = true;
        audio.setStreamVolume(android.media.AudioManager.STREAM_MUSIC, 0, 0);
        controller.getTransportControls().pause();
        handOverTask = () -> handOver(controller);
        main.postDelayed(handOverTask, 200);
        main.postDelayed(restoreTask, 900);
    }

    private Runnable handOverTask = () -> {};
    private final Runnable restoreTask = this::restoreVolume;

    private void restoreVolume() {
        pending = false;
        android.content.SharedPreferences prefs = getSharedPreferences("island", MODE_PRIVATE);
        int saved = prefs.getInt("savedVolume", -1);
        if (saved < 0) return;
        if (audio == null) audio = getSystemService(android.media.AudioManager.class);
        audio.setStreamVolume(android.media.AudioManager.STREAM_MUSIC, saved, 0);
        prefs.edit().remove("savedVolume").apply();
    }

    private void handOver(MediaController controller) {
        PlaybackState state = controller.getPlaybackState();
        MediaMetadata metadata = controller.getMetadata();
        String title = metadata == null ? null : metadata.getString(MediaMetadata.METADATA_KEY_TITLE);
        String artist = metadata == null ? null : metadata.getString(MediaMetadata.METADATA_KEY_ARTIST);
        RemoteService.debug("titre=" + title + " état=" + (state == null ? "?" : state.getState()));
        if (state == null || title == null || title.isEmpty()) { giveBack(controller); return; }
        // La position donnée par Android date de sa dernière mise à jour : on ajoute le temps écoulé.
        double position = (state.getPosition() + state.getPlaybackSpeed()
                * (android.os.SystemClock.elapsedRealtime() - state.getLastPositionUpdateTime())) / 1000.0;
        try {
            JSONObject message = new JSONObject().put("app", APPLE.equals(controller.getPackageName()) ? "apple" : "deezer")
                    .put("title", title).put("artist", artist == null ? "" : artist)
                    .put("duration", Math.max(metadata.getLong(MediaMetadata.METADATA_KEY_DURATION), 0) / 1000.0)
                    .put("position", position);
            if (!RemoteService.phonePlay(message)) { giveBack(controller); return; }
        } catch (Exception e) {
            { giveBack(controller); return; }
        }
        last = controller;
    }

    /** Le Mac ne peut pas le jouer : le téléphone reprend (le son revient à 900 ms). */
    private void giveBack(MediaController controller) {
        last = controller;
        ignoreUntil = System.currentTimeMillis() + 4000;
        controller.getTransportControls().play();
    }
}
