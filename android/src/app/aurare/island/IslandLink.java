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

/** L'îlot, étage 2 : ce qui arrive du Mac et du téléphone, ce qu'on leur dit, quelle source on montre. */
abstract class IslandLink extends IslandBase {
    IslandLink(Context context, Context window) { super(context, window); }


    /** Le calibrage a changé (réglages) : on relit et on replace. */
    void recalibrate() {
        android.content.SharedPreferences prefs = ctx.getSharedPreferences("island", Context.MODE_PRIVATE);
        nudgeX = prefs.getFloat("nudge.x", Experiments.nudge("x"));
        nudgeY = prefs.getFloat("nudge.y", Experiments.nudge("y"));
        nudgeW = prefs.getFloat("nudge.w", Experiments.nudge("w"));
        nudgeH = prefs.getFloat("nudge.h", Experiments.nudge("h"));
        if (shown) { if (!expanded) fixWindow(false); setOpen(open); }
    }

    /** Les réglages s'ouvrent ou se ferment : l'îlot de calibrage apparaît ou part. */
    void calibrationChanged() { refresh(); }

    /** Largeur réelle de l'écran, telle que la voit le gestionnaire de fenêtres (et non les ressources de l'appli). */
    int screenW() {
        try {
            int w = wm.getMaximumWindowMetrics().getBounds().width();
            int h = wm.getMaximumWindowMetrics().getBounds().height();
            if (w > 0) return Math.min(w, h > 0 ? Math.max(Math.min(w, h), 1) : w);   // portrait : la petite dimension
        } catch (RuntimeException ignored) {
        }
        return ctx.getResources().getDisplayMetrics().widthPixels;
    }

    int openW() {
        int screen = screenW();
        return Math.min(dp(OPEN_W), screen - dp(44));
    }

    /** Largeur de la pilule repliée : le trou, plus une aile de chaque côté. */
    int pillW() {
        // Avec un compteur ou un mot à droite de la caméra, les ailes s'élargissent pour lui.
        Live.Item live = Live.current();
        int wing = live == null ? 46 : live.label().length() > 8 ? 84 : live.label().length() > 5 ? 68 : 56;
        float base = holeW > 0 ? Math.max(holeW + dp(2 * wing), dp(150)) : dp(PILL_W + 2 * (wing - 46));
        return Math.round(base + dp(nudgeW));
    }
    Now calibrationNow() {
        if (calibration == null) {
            calibration = new Now();
            calibration.mac = false;
            calibration.title = "Mirror";
            calibration.artist = Tr.t("Réglage de la position");
            calibration.playing = true;
            calibration.tint = 0xFFB4B1C2;
        }
        return calibration;
    }

    static boolean allowed(Context context) {
        return IslandService.instance != null || Settings.canDrawOverlays(context);
    }

    void holdSeek(Now n) {
        long t = SystemClock.elapsedRealtime();
        if (n == null || t > seekUntil || n.mac != seekOnMac) return;
        long expected = seekTarget + (n.playing ? t - seekAt : 0);
        if (Math.abs(n.now() - expected) > 2500) {
            n.position = expected;
            n.at = t;
        }
    }

    void macChanged(Now now) {
        holdSeek(now);
        transition(true, mac, now);
        mac = now;
        refresh();
    }

    /** Une app du téléphone a changé. */
    void phoneChanged() {
        Now next = PhoneWatch.phoneNow();
        tellMac(next);
        holdSeek(next);
        transition(false, phone, next);
        phone = next;
        if (last != null && !last.mac && upNext != null) feedPhoneQueue(false);
        refresh();
    }
    void forgetPhoneKey() { phoneKey = ""; artSent = ""; }
    void tellMac(Now now) {
        String key = now == null ? "" : now.title + "|" + now.playing + "|" + now.app + "|" + now.duration + "|" + now.badge;
        long t = SystemClock.elapsedRealtime();
        boolean jumped = now != null && Math.abs(now.now() - (toldPosition + (now.playing ? t - toldAt : 0))) > 2500;
        if (!key.equals(phoneKey) || jumped) {
            phoneKey = key;
            toldPosition = now == null ? 0 : now.now();
            toldAt = t;
            try {
            if (now != null) appToMac = now.app;
                RemoteService.sendMac("phone_state", new JSONObject().put("playing", now != null && now.playing)
                        .put("title", now == null ? "" : now.title).put("artist", now == null ? "" : now.artist)
                        .put("position", toldPosition / 1000.0).put("duration", now == null ? 0 : now.duration / 1000.0)
                        .put("app", now == null ? "" : now.app).put("badge", now == null ? "" : now.badge)
                        .put("output", now == null ? "" : Output.device(ctx)));      // le nom de ce téléphone
            } catch (Exception ignored) { }
        }
        if (now == null || now.art == null || now.title.equals(artSent) || !RemoteService.linked()) return;
        artSent = now.title;
        try {
            RemoteService.sendMac("phone_art", new JSONObject().put("title", now.title).put("data", jpeg(now.art, 320, 78)));
        } catch (Exception ignored) { }
    }

    /** Une pochette réduite, en JPEG base64, pour l'envoyer au Mac. */
    static String jpeg(android.graphics.Bitmap art, int max, int quality) {
        float k = Math.min(1f, max / (float) Math.max(art.getWidth(), art.getHeight()));
        android.graphics.Bitmap small = android.graphics.Bitmap.createScaledBitmap(art,
                Math.max(1, Math.round(art.getWidth() * k)), Math.max(1, Math.round(art.getHeight() * k)), true);
        java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
        small.compress(android.graphics.Bitmap.CompressFormat.JPEG, quality, bytes);
        return android.util.Base64.encodeToString(bytes.toByteArray(), android.util.Base64.NO_WRAP);
    }

    void macQueue(JSONObject m) {
        String op = m.optString("op");
        if (op.equals("queue_get")) { tellMacQueue(m.optBoolean("force")); return; }
        PhoneQueue.handle(op, m, found -> RemoteService.sendMac("phone_search", found), appToMac);
        // L'app met un instant à refaire sa file.
        for (int delay : new int[]{700, 2200}) main.postDelayed(() -> tellMacQueue(false), delay);
    }

    void tellMacQueue(boolean force) {
        try {
            JSONObject queue = PhoneWatch.queueJson();
            org.json.JSONArray all = queue.optJSONArray("items"), items = new org.json.JSONArray();
            for (int i = 0; all != null && i < Math.min(all.length(), 40); i++) {
                JSONObject row = all.getJSONObject(i);
                JSONObject out = new JSONObject().put("key", row.optString("key")).put("title", row.optString("title"))
                        .put("artist", row.optString("artist")).put("manual", row.optBoolean("manual"));
                String art = row.optString("art");
                if (art.startsWith("pq:")) {
                    String known = macQueueArt.get(art);
                    if (known == null) {
                        if (macQueueArt.size() > 300) macQueueArt.clear();
                        macQueueArt.put(art, "");
                        PhoneWatch.queueArt(ctx, art.substring(3), bitmap -> {
                            if (bitmap == null) return;
                            macQueueArt.put(art, jpeg(bitmap, 96, 70));
                            main.post(() -> tellMacQueue(false));
                        });
                    } else if (!known.isEmpty()) out.put("data", known);
                }
                items.put(out);
            }
            JSONObject message = new JSONObject().put("items", items).put("canPlay", queue.optBoolean("canPlay")).put("canMove", queue.optBoolean("canMove"));
            String sig = message.toString();
            if (!force && sig.equals(macQueueSig)) return;
            macQueueSig = sig;
            RemoteService.sendMac("phone_queue_state", message);
        } catch (Exception ignored) {
        }
    }

    /** Un bouton du lecteur, pressé sur le Mac alors que c'est le téléphone qui joue. */
    void macAsks(String action, double value) {
        if (action.equals("volume")) {
            RemoteService.volumeFromMac(ctx, (int) Math.signum(value));
        } else if (action.equals("seek")) {
            android.media.session.MediaController c = PhoneWatch.phoneController();
            if (c != null && (appToMac.isEmpty() || appToMac.equals(c.getPackageName()))) c.getTransportControls().seekTo((long) (value * 1000));
        } else if (action.equals("toggle") || action.equals("next") || action.equals("previous")) {
            Now now = PhoneWatch.phoneNow();
            if (action.equals("toggle") && (now == null || !now.playing)) RemoteService.makeAudible(ctx);
            PhoneWatch.control(ctx, appToMac, action, now != null && now.playing && now.app.equals(appToMac.isEmpty() ? now.app : appToMac));
        }
    }

    void lookChanged(JSONObject look) {
        if (look == null) return;
        barStyle = look.optString("bars", barStyle);
        showFavorite = look.optBoolean("favorite", showFavorite);
        showShuffle = look.optBoolean("shuffle", showShuffle);
        showRepeat = look.optBoolean("repeat", showRepeat);
        showCopy = look.optBoolean("copy", showCopy);
        wave = look.optBoolean("wave", wave);
        ctx.getSharedPreferences("island", Context.MODE_PRIVATE).edit().putString("look.bars", barStyle)
                .putBoolean("look.favorite", showFavorite).putBoolean("look.shuffle", showShuffle)
                .putBoolean("look.repeat", showRepeat).putBoolean("look.copy", showCopy).putBoolean("look.wave", wave).apply();
        refresh();
    }

    /** Une source se met à jour : on note si elle vient de démarrer ou de se mettre en pause. */
    void transition(boolean onMac, Now before, Now after) {
        source.transition(onMac, before != null && before.playing, after != null && after.playing, SystemClock.elapsedRealtime());
    }

    /** Ce qu'on montre (les règles sont dans SourceChooser ; ici seulement le mode calibrage). */
    Now current() {
        if (fileNow != null) return fileNow;
        Now music = currentMusic();
        if (music != null || calibrating || (Live.current() == null && (card == null || !card.on()))) return music;
        // Pas de musique, mais un appel, un minuteur, la torche… : la pilule apparaît pour ça.
        if (liveNow == null) { liveNow = new Now(); liveNow.live = true; }
        return liveNow;
    }

    /** Quelque chose a commencé ou fini sur le téléphone (voir Live). */
    void liveChanged() {
        // Un minuteur qui sonne : l'îlot s'ouvre dessus, avec « Arrêter » (comme la Dynamic Island d'un iPhone).
        Live.Item ring = Live.find(LiveRules.Kind.ALARM);
        if (ring == null) ringing = false;
        else if (!ringing && card != null) {
            ringing = true;
            if (!expanded) {
                card.show(ring);
                setExpanded(true);
                return;
            }
        }
        if (expanded) {
            if (card != null) card.update();
            return;
        }
        refresh();
    }

    Now currentMusic() {
        SourceChooser.Pick p = source.pick(mac != null, mac != null && mac.playing, phone != null, phone != null && phone.playing,
                expanded, pausedSince, SystemClock.elapsedRealtime());
        if (p == SourceChooser.Pick.MAC) return mac;
        if (p == SourceChooser.Pick.PHONE) return phone;
        if (p == SourceChooser.Pick.KEEP) {
            Now kept = last != null && !last.file && !last.live && last.mac == source.focusIsMac() ? last : LastPlayed.load(ctx);
            if (kept != null && kept.mac == source.focusIsMac()) {
                if (!kept.remembered && kept.playing) { LastPlayed.save(ctx, kept); kept = LastPlayed.load(ctx); }
                return kept;
            }
            return mac != null ? mac : phone;
        }
        if (calibrating && mac == null && phone == null) return calibrationNow();
        // Tout est en pause depuis un moment, ou plus rien n'est ouvert : l'îlot garde le dernier morceau.
        if (mac != null || phone != null) return source.focusIsMac() ? (mac != null ? mac : phone) : (phone != null ? phone : mac);
        return LastPlayed.load(ctx);
    }
    /** Ce qui joue, pour la pilule en haut des réglages (voir remote.js) : la même cover et les mêmes couleurs que l'îlot. */
    synchronized String liveJson() {
        Now now = last;
        if (now == null || now.file || now.title.isEmpty()) return "null";
        String key = now.title + "|" + now.artist + "|" + (now.art == null ? 0 : System.identityHashCode(now.art));
        if (!key.equals(liveArtKey)) {
            liveArtKey = key;
            liveArtData = "";
            if (now.art != null && !now.art.isRecycled()) {
                int h = 96, w = Math.max(1, Math.round(h * now.art.getWidth() / (float) now.art.getHeight()));
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                Bitmap.createScaledBitmap(now.art, w, h, true).compress(Bitmap.CompressFormat.JPEG, 80, out);
                liveArtData = "data:image/jpeg;base64," + android.util.Base64.encodeToString(out.toByteArray(), android.util.Base64.NO_WRAP);
            }
        }
        try {
            org.json.JSONArray tints = new org.json.JSONArray();
            for (int c : colors(now)) tints.put(String.format("#%06x", c & 0xFFFFFF));
            return new JSONObject().put("playing", now.playing && !now.remembered).put("art", liveArtData)
                    .put("wide", isWide(now)).put("colors", tints).put("wave", wave).toString();
        } catch (org.json.JSONException e) {
            return "null";
        }
    }
}
