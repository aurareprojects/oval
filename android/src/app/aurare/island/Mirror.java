package app.aurare.island;

import android.app.NotificationManager;
import android.content.*;
import android.media.MediaMetadata;
import android.media.session.*;
import android.os.Handler;
import java.util.List;
import org.json.JSONObject;

/**
 * « Mode miroir » : quand Apple Music se met à jouer sur le téléphone, on le met en
 * pause et le Mac joue le même titre. Choisir un autre titre sur le téléphone refait
 * la même chose. Quand le Mac a fini le titre, le téléphone passe au suivant.
 */
final class Mirror {
    static final String MUSIC = "com.apple.android.music";

    interface Sender { boolean send(String type, JSONObject message); }

    private final Context context;
    private final Handler main;
    private final Sender sender;
    private final MediaSessionManager sessions;
    private final ComponentName listener;
    private MediaController music;
    private boolean started;
    private String ignored = "";   // titre absent du Mac : le téléphone le joue lui-même

    private final MediaController.Callback callback = new MediaController.Callback() {
        @Override public void onPlaybackStateChanged(PlaybackState state) { later(); }
        @Override public void onMetadataChanged(MediaMetadata metadata) { later(); }
    };
    private final MediaSessionManager.OnActiveSessionsChangedListener changed = this::pick;
    private final Runnable check = this::check;

    Mirror(Context context, Handler main, Sender sender) {
        this.context = context;
        this.main = main;
        this.sender = sender;
        sessions = context.getSystemService(MediaSessionManager.class);
        listener = new ComponentName(context, MirrorService.class);
    }

    static boolean allowed(Context context) {
        return context.getSystemService(NotificationManager.class)
                .isNotificationListenerAccessGranted(new ComponentName(context, MirrorService.class));
    }

    /** À rappeler quand le réglage change. */
    void update() {
        boolean wanted = context.getSharedPreferences("island", Context.MODE_PRIVATE).getBoolean("mirror", false)
                && allowed(context);
        if (wanted && !started) {
            sessions.addOnActiveSessionsChangedListener(changed, listener, main);
            started = true;
            ignored = "";
            pick(sessions.getActiveSessions(listener));
        } else if (!wanted && started) {
            stop();
        }
    }

    void stop() {
        if (!started) return;
        started = false;
        main.removeCallbacks(check);
        sessions.removeOnActiveSessionsChangedListener(changed);
        if (music != null) music.unregisterCallback(callback);
        music = null;
    }

    private void pick(List<MediaController> list) {
        MediaController found = null;
        if (list != null) for (MediaController c : list) if (MUSIC.equals(c.getPackageName())) found = c;
        if (found != null && music != null && found.getSessionToken().equals(music.getSessionToken())) return;
        if (music != null) music.unregisterCallback(callback);
        music = found;
        if (music != null) {
            music.registerCallback(callback, main);
            later();
        }
    }

    /** Titre et état arrivent l'un après l'autre : on attend qu'ils soient posés. */
    private void later() {
        main.removeCallbacks(check);
        main.postDelayed(check, 350);
    }

    private void check() {
        if (music == null) return;
        PlaybackState state = music.getPlaybackState();
        MediaMetadata metadata = music.getMetadata();
        if (state == null || metadata == null || state.getState() != PlaybackState.STATE_PLAYING) return;
        String title = metadata.getString(MediaMetadata.METADATA_KEY_TITLE);
        if (title == null || title.isEmpty() || title.equals(ignored)) return;
        try {
            JSONObject message = new JSONObject()
                    .put("title", title)
                    .put("artist", text(metadata, MediaMetadata.METADATA_KEY_ARTIST))
                    .put("album", text(metadata, MediaMetadata.METADATA_KEY_ALBUM));
            // Mac injoignable : on ne coupe pas la musique du téléphone.
            if (sender.send("mirror", message)) music.getTransportControls().pause();
        } catch (org.json.JSONException ignored) {
        }
    }

    private static String text(MediaMetadata metadata, String key) {
        String value = metadata.getString(key);
        return value == null ? "" : value;
    }

    /** Le Mac ne trouve pas ce titre : le téléphone reprend la main. */
    void missing(String title) {
        ignored = title;
        if (music != null) music.getTransportControls().play();
    }

    /** Le titre est fini sur le Mac : au suivant de la file du téléphone. */
    void ended() {
        if (music != null && started) {
            music.getTransportControls().skipToNext();
            music.getTransportControls().play();
        }
    }
}
