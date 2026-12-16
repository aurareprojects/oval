package app.aurare.island;

import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.AudioManager;
import android.os.Handler;
import android.os.Looper;
import android.view.KeyEvent;
import android.widget.Toast;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;

/** Le dernier morceau joué, gardé sur le téléphone : l'îlot le montre en pause quand plus rien n'est ouvert. */
final class LastPlayed {
    private static Now kept;
    private static String saved = "";
    private static Bitmap savedArt;

    private static SharedPreferences prefs(Context ctx) { return ctx.getSharedPreferences("last_played", Context.MODE_PRIVATE); }
    private static File artFile(Context ctx) { return new File(ctx.getFilesDir(), "last_played.png"); }

    static void save(Context ctx, Now now) {
        if (now.remembered || now.title.isEmpty()) return;
        Now k = new Now();
        k.remembered = true;
        k.mac = now.mac;
        k.title = now.title;
        k.artist = now.artist;
        k.app = now.app;
        k.appBundle = now.appBundle;
        k.duration = now.duration;
        k.position = now.now();
        k.art = now.art;
        k.tint = now.tint;
        kept = k;
        String id = now.mac + "|" + now.app + "|" + now.title;
        if (id.equals(saved) && now.art == savedArt) return;
        saved = id;
        savedArt = now.art;
        prefs(ctx).edit().putBoolean("mac", k.mac).putString("title", k.title).putString("artist", k.artist)
                .putString("app", k.app).putString("bundle", k.appBundle).putLong("duration", k.duration)
                .putInt("tint", k.tint).apply();
        final Bitmap art = now.art;
        final File file = artFile(ctx);
        new Thread(() -> {
            synchronized (LastPlayed.class) {
                if (art == null || art.isRecycled()) { file.delete(); return; }
                try (FileOutputStream out = new FileOutputStream(file)) { art.compress(Bitmap.CompressFormat.PNG, 100, out); }
                catch (IOException ignored) { }
            }
        }).start();
    }

    static Now load(Context ctx) {
        if (kept != null) return kept;
        SharedPreferences p = prefs(ctx);
        String title = p.getString("title", "");
        if (title.isEmpty()) return null;
        Now k = new Now();
        k.remembered = true;
        k.mac = p.getBoolean("mac", false);
        k.title = title;
        k.artist = p.getString("artist", "");
        k.app = p.getString("app", "");
        k.appBundle = p.getString("bundle", "");
        k.duration = p.getLong("duration", 0);
        k.tint = p.getInt("tint", k.tint);
        k.art = BitmapFactory.decodeFile(artFile(ctx).getPath());
        kept = k;
        return k;
    }

    /** « Lecture » sur le morceau gardé : au Mac de rouvrir son app, ou au téléphone de rouvrir la sienne. */
    static void play(Context ctx, Now now) {
        if (now.mac) {
            RemoteService.macCommand("play", null);
            return;
        }
        // D'abord comme un casque : souvent l'app reprend sans s'ouvrir.
        AudioManager audio = (AudioManager) ctx.getSystemService(Context.AUDIO_SERVICE);
        key(audio);
        Handler main = new Handler(Looper.getMainLooper());
        main.postDelayed(() -> {
            if (audio.isMusicActive()) return;
            Intent open = ctx.getPackageManager().getLaunchIntentForPackage(now.app);
            if (open == null) { Toast.makeText(ctx, Tr.t("Impossible d'ouvrir l'application"), Toast.LENGTH_SHORT).show(); return; }
            try { ctx.startActivity(open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); } catch (RuntimeException e) { return; }
            main.postDelayed(() -> { if (!audio.isMusicActive()) key(audio); }, 2500);
            main.postDelayed(() -> { if (!audio.isMusicActive()) key(audio); }, 5500);
        }, 1500);
    }

    private static void key(AudioManager audio) {
        audio.dispatchMediaKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_MEDIA_PLAY));
        audio.dispatchMediaKeyEvent(new KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_MEDIA_PLAY));
    }
}
