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
    private static final String DEEZER = "deezer.android.app";
    private static PhoneWatch instance;

    private final Handler main = new Handler(Looper.getMainLooper());
    private final Map<String, MediaController.Callback> watching = new HashMap<>();
    private final Map<String, MediaController> controllers = new HashMap<>();
    private MediaSessionManager manager;
    private MediaController last;           // celui qu'on a mis en pause
    private String lastKey = "";
    private long lastAt;

    /** Le mode est-il demandé dans les réglages de l'appli ? */
    static boolean enabled(android.content.Context context) {
        return context.getSharedPreferences("island", MODE_PRIVATE).getBoolean("pcMode", false);
    }

    /** Le Mac n'a pas pu jouer le titre : le téléphone le reprend. */
    static void retake() {
        PhoneWatch watch = instance;
        if (watch == null) return;
        watch.main.post(() -> {
            if (watch.last != null) watch.last.getTransportControls().play();
        });
    }

    @Override public void onListenerConnected() {
        instance = this;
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

    /** Écoute Deezer, et lui seul. */
    private void follow(List<MediaController> list) {
        stopWatching();
        if (list == null) return;
        for (MediaController controller : list) {
            if (!DEEZER.equals(controller.getPackageName())) continue;
            MediaController.Callback callback = new MediaController.Callback() {
                @Override public void onPlaybackStateChanged(PlaybackState state) {
                    if (state != null && state.getState() == PlaybackState.STATE_PLAYING) check(controller);
                }
                @Override public void onMetadataChanged(MediaMetadata metadata) {
                    PlaybackState state = controller.getPlaybackState();
                    if (state != null && state.getState() == PlaybackState.STATE_PLAYING) check(controller);
                }
            };
            controller.registerCallback(callback, main);
            controllers.put(controller.getPackageName(), controller);
            watching.put(controller.getPackageName(), callback);
        }
    }

    /** Deezer joue : on laisse un instant aux informations du titre d'arriver. */
    private void check(MediaController controller) {
        if (!enabled(this)) return;
        main.postDelayed(() -> handOver(controller), 350);
    }

    private void handOver(MediaController controller) {
        PlaybackState state = controller.getPlaybackState();
        MediaMetadata metadata = controller.getMetadata();
        if (state == null || metadata == null || state.getState() != PlaybackState.STATE_PLAYING) return;
        String title = metadata.getString(MediaMetadata.METADATA_KEY_TITLE);
        String artist = metadata.getString(MediaMetadata.METADATA_KEY_ARTIST);
        if (title == null || title.isEmpty()) return;
        // Les deux alertes (état + titre) d'un même démarrage ne comptent qu'une fois.
        String key = title + "|" + artist;
        long now = System.currentTimeMillis();
        if (key.equals(lastKey) && now - lastAt < 3000) return;
        // La position donnée par Android date de sa dernière mise à jour : on ajoute le temps écoulé.
        double position = (state.getPosition() + state.getPlaybackSpeed()
                * (android.os.SystemClock.elapsedRealtime() - state.getLastPositionUpdateTime())) / 1000.0;
        try {
            JSONObject message = new JSONObject().put("title", title).put("artist", artist == null ? "" : artist)
                    .put("duration", Math.max(metadata.getLong(MediaMetadata.METADATA_KEY_DURATION), 0) / 1000.0)
                    .put("position", position);
            // Seulement si la liaison avec le Mac est là : sinon le téléphone continue de jouer.
            if (!RemoteService.phonePlay(message)) return;
        } catch (Exception e) {
            return;
        }
        lastKey = key;
        lastAt = now;
        last = controller;
        controller.getTransportControls().pause();
    }
}
