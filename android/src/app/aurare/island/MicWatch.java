package app.aurare.island;

import android.content.Context;
import android.media.AudioManager;
import android.media.AudioRecordingConfiguration;
import android.media.session.MediaController;
import android.media.session.PlaybackState;
import android.os.Handler;
import java.util.List;
import org.json.JSONObject;

/**
 * Message vocal, dictée, appel : quand une app du téléphone se sert du micro, on le dit au Mac (qui met sa
 * musique en pause, puis la relance) et on fait pareil pour la musique qui joue sur le téléphone.
 * Android dit « quelqu'un enregistre » sans demander de permission, et jamais ce qui est enregistré.
 */
final class MicWatch {
    private final AudioManager audio;
    private final Handler main;
    private boolean on;
    private String paused;                 // l'app du téléphone qu'on a mise en pause, à relancer après

    MicWatch(Context context, Handler handler) {
        main = handler;
        audio = context.getSystemService(AudioManager.class);
        audio.registerAudioRecordingCallback(callback, main);
    }

    void stop() {
        audio.unregisterAudioRecordingCallback(callback);
        main.removeCallbacks(pause);
        main.removeCallbacks(resume);
    }

    /** Redit au Mac que le micro est ouvert (après une reconnexion). */
    void remind() { if (on) tell(); }

    private final AudioManager.AudioRecordingCallback callback = new AudioManager.AudioRecordingCallback() {
        @Override public void onRecordingConfigChanged(List<AudioRecordingConfiguration> configs) {
            boolean now = false;
            for (AudioRecordingConfiguration c : configs) {
                int source = c.getClientAudioSource();
                // Pas « Ok Google » en veille, ni l'annulation d'écho, ni la capture du son de l'écran.
                if (source != 1999 && source != 1997 && source != 8) now = true;
            }
            if (now == on) return;
            on = now;
            Live.mic(on);
            tell();
            main.removeCallbacks(pause);
            main.removeCallbacks(resume);
            // Beaucoup d'apps coupent la musique elles-mêmes : on laisse un instant, et on n'agit que si elle joue encore.
            if (on) main.postDelayed(pause, 600);
            else main.postDelayed(resume, 900);
        }
    };

    private void tell() {
        try {
            RemoteService.sendMac("phone_mic", new JSONObject().put("on", on));
        } catch (org.json.JSONException ignored) {
        }
    }

    private final Runnable pause = () -> {
        MediaController c = PhoneWatch.phoneController();
        if (c == null || !playing(c)) return;
        paused = c.getPackageName();
        c.getTransportControls().pause();
    };

    private final Runnable resume = () -> {
        String app = paused;
        paused = null;
        MediaController c = app == null ? null : PhoneWatch.controllerFor(app);
        if (c != null && !playing(c)) c.getTransportControls().play();
    };

    private static boolean playing(MediaController c) {
        PlaybackState state = c.getPlaybackState();
        return state != null && state.getState() == PlaybackState.STATE_PLAYING;
    }
}
