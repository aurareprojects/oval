package app.aurare.island;

import android.content.ComponentName;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.os.Handler;
import android.os.Looper;
import android.service.notification.NotificationListenerService;
import java.util.*;

/**
 * Lit les lecteurs ouverts sur le téléphone (Apple Music, YouTube…) pour que l'îlot montre ce qui y joue
 * quand le Mac est éteint. Il faut l'accès aux notifications d'Android : c'est lui qui laisse les lire.
 */
public class PhoneWatch extends NotificationListenerService {
    private static PhoneWatch instance;

    private final Handler main = new Handler(Looper.getMainLooper());
    private final Map<String, MediaController.Callback> watching = new HashMap<>();
    private final Map<String, MediaController> controllers = new HashMap<>();
    private MediaSessionManager manager;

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

    /** Toutes les apps qui jouent sur le téléphone (Oval mis à part) : l'îlot montre l'une d'elles. */
    private void follow(List<MediaController> list) {
        stopWatching();
        sessions.clear();
        if (list != null) {
            for (MediaController controller : list) {
                if (getPackageName().equals(controller.getPackageName())) continue;
                sessions.add(controller);
                MediaController.Callback callback = new MediaController.Callback() {
                    @Override public void onPlaybackStateChanged(PlaybackState state) { changed(); }
                    @Override public void onMetadataChanged(MediaMetadata metadata) { changed(); }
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
}
