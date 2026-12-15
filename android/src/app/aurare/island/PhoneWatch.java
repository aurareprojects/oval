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

    /** Le lecteur d'une app précise, s'il est ouvert sur le téléphone. */
    static MediaController controllerFor(String pkg) {
        for (MediaController c : sessions) if (pkg.equals(c.getPackageName())) return c;
        return null;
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

    /**
     * Commande le lecteur du téléphone. D'abord les commandes de transport ; si l'app ne déclare pas l'action
     * (certaines ne le font pas), on lui envoie la touche média, comme un casque. Un refus est noté dans les
     * réglages de Mirror (sous « Mises à jour »).
     */
    static void control(android.content.Context ctx, String action, boolean playing) {
        MediaController c = phoneController();
        if (c == null) return;
        try {
            PlaybackState st = c.getPlaybackState();
            long actions = st == null ? 0 : st.getActions();
            MediaController.TransportControls t = c.getTransportControls();
            int key;
            boolean declared;
            switch (action) {
                case "next":
                    key = android.view.KeyEvent.KEYCODE_MEDIA_NEXT;
                    declared = (actions & PlaybackState.ACTION_SKIP_TO_NEXT) != 0;
                    if (declared) t.skipToNext();
                    break;
                case "previous":
                    key = android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS;
                    declared = (actions & PlaybackState.ACTION_SKIP_TO_PREVIOUS) != 0;
                    if (declared) t.skipToPrevious();
                    break;
                case "toggle":
                    key = playing ? android.view.KeyEvent.KEYCODE_MEDIA_PAUSE : android.view.KeyEvent.KEYCODE_MEDIA_PLAY;
                    declared = (actions & (playing ? PlaybackState.ACTION_PAUSE : PlaybackState.ACTION_PLAY)) != 0;
                    if (declared) { if (playing) t.pause(); else t.play(); }
                    break;
                default:
                    return;
            }
            if (!declared) {
                c.dispatchMediaButtonEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_DOWN, key));
                c.dispatchMediaButtonEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_UP, key));
            }
            // Vérification : si rien n'a bougé au bout d'un instant, on passe par le système (comme un casque),
            // et on note ce qui s'est passé dans les réglages de Mirror pour comprendre.
            final String pkg = c.getPackageName();
            final MediaMetadata beforeMeta = c.getMetadata();
            final String beforeTitle = beforeMeta == null ? "" : String.valueOf(beforeMeta.getString(MediaMetadata.METADATA_KEY_TITLE));
            final boolean beforePlaying = st != null && st.getState() == PlaybackState.STATE_PLAYING;
            final boolean wasDeclared = declared;
            final long beforeActions = actions;
            final int sysKey = key;
            new Handler(Looper.getMainLooper()).postDelayed(() -> {
                MediaController now = phoneController();
                boolean moved;
                if (now == null) moved = true;
                else if (action.equals("toggle")) {
                    PlaybackState ns = now.getPlaybackState();
                    moved = (ns != null && ns.getState() == PlaybackState.STATE_PLAYING) != beforePlaying;
                } else {
                    MediaMetadata nm = now.getMetadata();
                    moved = nm == null || !beforeTitle.equals(String.valueOf(nm.getString(MediaMetadata.METADATA_KEY_TITLE)));
                }
                String note = action + " → " + pkg + " : actions=" + beforeActions + (wasDeclared ? " (transport)" : " (touche)") + customNames(st)
                        + (moved ? " : OK" : " : sans effet, repli système");
                ctx.getSharedPreferences("island", android.content.Context.MODE_PRIVATE).edit().putString("crash.note", note).apply();
                if (!moved) {
                    android.media.AudioManager am = ctx.getSystemService(android.media.AudioManager.class);
                    am.dispatchMediaKeyEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_DOWN, sysKey));
                    am.dispatchMediaKeyEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_UP, sysKey));
                }
            }, 900);
        } catch (RuntimeException e) {
            ctx.getSharedPreferences("island", android.content.Context.MODE_PRIVATE).edit()
                    .putString("crash.note", "Commande " + action + " refusée par " + c.getPackageName() + " : " + e).apply();
        }
    }

    /** Les boutons spéciaux que l'app déclare (mélange, répétition…) : utile pour savoir ce qu'on peut commander. */
    private static String customNames(PlaybackState st) {
        if (st == null || st.getCustomActions() == null || st.getCustomActions().isEmpty()) return "";
        StringBuilder b = new StringBuilder(" ; boutons : ");
        for (PlaybackState.CustomAction a : st.getCustomActions()) b.append(a.getName()).append(" / ");
        return b.toString();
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
