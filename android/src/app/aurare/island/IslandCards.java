package app.aurare.island;

import android.os.Build;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.*;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.media.session.MediaController;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.Settings;
import android.util.DisplayMetrics;
import android.util.TypedValue;
import android.view.*;
import android.view.Choreographer;
import android.widget.*;
import org.json.JSONObject;

/**
 * L'îlot flottant : la même pilule que sur le Mac, par-dessus tout. Replié, elle montre la
 * pochette et les barres ; un toucher la déplie en lecteur (mêmes boutons, mêmes icônes, même
 * barre que sur le Mac). Elle montre ce que joue le Mac ; Mac éteint ou muet, ce que joue le
 * téléphone lui-même. Rien ne joue : aucune fenêtre, aucune consommation.
 */

/** L'îlot, étage 3 : la carte « Fichier », l'arrivée de la fenêtre, l'icône de la source. */
abstract class IslandCards extends IslandLink {
    IslandCards(Context context, Context window) { super(context, window); }


    /** Un fichier circule : nom, octets passés sur total (la barre), et ce qu'on en dit (« Reçu du Mac »…). */
    void fileState(String name, long bytes, long total, String status) {
        if (fileNow == null) {
            fileNow = new Now();
            fileNow.file = true;
            fileNow.mac = true;
            fileNow.tint = 0xFFB4B1C2;
        }
        fileUri = null;
        main.removeCallbacks(fileEnd);
        main.removeCallbacks(fileCount);
        main.removeCallbacks(fileStall);
        main.postDelayed(fileStall, 25000);       // plus rien n'avance : on le dit, la carte ne reste jamais coincée
        fileNow.title = name;
        fileNow.duration = total;
        fileNow.position = bytes;
        fileNow.at = SystemClock.elapsedRealtime();
        fileNow.artist = total > 0 ? status + " · " + (int) (100f * bytes / total) + " %" : status;
        fileNow.playing = false;
        refresh();
        if (!expanded) main.postDelayed(() -> { if (fileNow != null && !expanded) setExpanded(true); }, 600);
    }

    /** Annulé : la carte disparaît tout de suite. */
    void fileClose() {
        main.removeCallbacks(fileStall);
        main.removeCallbacks(fileEnd);
        main.removeCallbacks(fileCount);
        fileNow = null;
        fileCancel = null;
        refresh();
    }

    /** Fini (ou raté) : on le dit (avec « Ouvrir » pour un fichier reçu), puis la pilule retrouve la musique. */
    void fileDone(String name, boolean ok, String text, android.net.Uri uri, String mime) {
        if (ok && uri != null && fileNow != null) {
            // Arrivé : la pilule s'ouvre sur un aperçu du fichier, qu'il y ait de la musique ou non.
            Now card = fileNow;
            fileNow = null;
            fileUri = uri;
            fileMime = mime;
            if (FilePreview.show((Island) this, ctx, name, uri, mime, this::openFile)) {
                main.removeCallbacks(fileStall);
                main.removeCallbacks(fileEnd);
                fileCancel = null;
                return;
            }
            fileNow = card;
        }
        long total = fileNow == null ? 0 : fileNow.duration;
        fileState(name, ok ? total : 0, total, text);
        fileNow.artist = ok ? text : Tr.t("N'est pas arrivé");
        if (!ok) fileNow.position = 0;
        main.removeCallbacks(fileStall);
        fileCancel = null;
        fileUri = ok ? uri : null;
        fileMime = mime;
        draw(fileNow);
        main.removeCallbacks(fileCount);
        fileEndAt = SystemClock.elapsedRealtime() + (uri != null ? 8000 : 4000);
        fileText = fileNow.artist;
        fileCount.run();
    }

    /** « Ouvrir » : le fichier reçu s'ouvre dans l'appli du téléphone qui sait le lire. */
    void openFile() {
        if (fileUri == null) return;
        try {
            ctx.startActivity(new android.content.Intent(android.content.Intent.ACTION_VIEW)
                    .setDataAndType(fileUri, fileMime == null || fileMime.isEmpty() ? "*/*" : fileMime)
                    .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK | android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION));
        } catch (RuntimeException e) {
            toast(Tr.t("Aucune appli pour ouvrir ce fichier"));
        }
    }

    void relabel() { refresh(); }

    void refresh() {
        if (notif != null && shown) return;      // la carte d'abord ; on relira après
        Now now = current();
        boolean playing = (mac != null && mac.playing) || (phone != null && phone.playing);
        if (playing) pausedSince = SystemClock.elapsedRealtime();
        else if (last != null && pausedSince == 0) pausedSince = SystemClock.elapsedRealtime();
        if (now == null || !allowed(ctx)) {
            hide();
            main.removeCallbacks(idle);
            return;
        }
        last = now;
        if (!now.file && !now.live && !calibrating) LastPlayed.save(ctx, now);
        if (!shown) show();
        draw(now);
        main.removeCallbacks(idle);
        // Une relecture après la pause, pour changer de source s'il le faut ; rien ne tourne ensuite.
        boolean justPaused = !playing && SystemClock.elapsedRealtime() - pausedSince < IDLE_MS;
        if (justPaused || (playing && !now.playing)) main.postDelayed(idle, IDLE_MS + 200);
    }

    // --- La fenêtre ---------------------------------------------------------------------

    void show() {
        build();
        params = new WindowManager.LayoutParams(WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
                // Le service d'accessibilité passe au-dessus de la barre d'état (touchable) ; sinon, une
                // fenêtre ordinaire, sous elle (le toucher près de la caméra n'y arrive pas).
                windowContext != ctx ? WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY
                        : WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
                        | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
                        | WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH,
                PixelFormat.TRANSLUCENT);
        params.gravity = Gravity.TOP | Gravity.CENTER_HORIZONTAL;
        params.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
        params.setTitle("Mirror");
        noMoveAnimation(params);
        place();
        try {
            wm.addView(host, params);
            shown = true;
        } catch (RuntimeException e) {
            shown = false;
            return;
        }
        setOpen(0);
        // Apparition : la pilule sort de la caméra en grandissant (fondu + léger rebond).
        island.setPivotX(pillW() / 2f);   // du milieu, pas du coin gauche
        island.setPivotY(pillH() / 2f);
        island.setAlpha(0);
        island.setScaleX(.55f);
        island.setScaleY(.55f);
        island.animate().alpha(1).scaleX(1).scaleY(1).setDuration(380)
                .setInterpolator(new android.view.animation.OvershootInterpolator(1.3f)).start();
        // Le vrai trou de la caméra n'est connu qu'une fois la fenêtre posée.
        host.post(this::measureHole);
    }

    /** Certaines versions d'Android font glisser une fenêtre qui change de taille : on le leur interdit (si possible). */
    static void noMoveAnimation(WindowManager.LayoutParams p) {
        try {
            java.lang.reflect.Field flags = WindowManager.LayoutParams.class.getField("privateFlags");
            flags.setInt(p, flags.getInt(p) | 0x00000040);   // PRIVATE_FLAG_NO_MOVE_ANIMATION
        } catch (ReflectiveOperationException | RuntimeException ignored) {
        }
    }

    void showSourceIcon(Now now) {
        String key = now.mac ? now.appBundle : now.app;
        Drawable icon = key == null || key.isEmpty() ? null : icons.get(key);
        if (icon == null && key != null && !key.isEmpty() && asked.add(key)) {
            if (now.mac) {
                RemoteService.fetchAppIcon(key, bitmap -> {
                    if (bitmap == null) { asked.remove(key); return; }
                    icons.put(key, new android.graphics.drawable.BitmapDrawable(ctx.getResources(), bitmap));
                    if (last != null) draw(last);
                });
            } else {
                try {
                    icons.put(key, ctx.getPackageManager().getApplicationIcon(key));
                    icon = icons.get(key);
                } catch (Exception ignored) {
                }
            }
        }
        // Le logo du site (YouTube) plutôt que celui du navigateur ; un site inconnu dans un navigateur : aucun logo ; Apple Music : le même que sur le Mac.
        boolean appleMusic = now.mac ? "com.apple.Music".equals(now.appBundle) : "com.apple.android.music".equals(now.app);
        boolean deezer = now.mac ? "com.deezer.deezer-desktop".equals(now.appBundle) : PhoneQueue.DEEZER.equals(now.app);
        if (!now.platform.isEmpty()) icon = new PlatformLogo(ctx, now.platform);
        else if (deezer) icon = new PlatformLogo(ctx, "deezer");
        else if (now.mac && PlatformLogo.isBrowser(now.appBundle)) icon = null;
        else if (appleMusic) icon = new PlatformLogo(ctx, "applemusic");
        tagIcon.setVisibility(icon == null || now.file ? View.GONE : View.VISIBLE);
        if (icon != null) tagIcon.setImageDrawable(icon.getConstantState() == null ? icon : icon.getConstantState().newDrawable().mutate());
        tag.setCompoundDrawablesRelative(null, null, null, null);
        tag.setPadding(0, dp(1), dp(8), dp(2));
    }
}
