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
interface Seek { void to(float fraction, boolean done); }

/** L'îlot, dernier étage (la classe qu'on crée) : messages de la file, choix de l'appareil, boutons du lecteur. */
final class Island extends IslandMotion {
    Island(Context context, Context window) { super(context, window); }

    void queueMessage(JSONObject m) { lastQueue = m; if (upNext != null && (last == null || last.mac)) upNext.queue(m); }

    /** La liste suit la source montrée : celle du Mac, ou la file du lecteur du téléphone. */
    void feedQueue(Now now) {
        if (upNext == null) return;
        boolean changed = queueFeed == null || queueFeed != now.mac;
        queueFeed = now.mac;
        if (now.mac) { if (changed && lastQueue != null) upNext.queue(lastQueue); }   // Mac : c'est lui qui envoie
        else feedPhoneQueue(changed);
    }

    /** La file du téléphone : on ne refait la liste que si elle a vraiment changé (sinon un balayage en cours se perdrait). */
    void feedPhoneQueue(boolean force) {
        JSONObject q = PhoneWatch.queueJson();
        String sig = q.toString();
        if (!force && sig.equals(phoneSig)) return;
        phoneSig = sig;
        upNext.queue(q);
    }
    /** Le titre du téléphone continue sur le Mac, à la même seconde ; le téléphone se met en pause. */
    void toMac(Now now) {
        if (!RemoteService.linked()) { toast(Tr.t("Ordinateur injoignable")); return; }     // sinon on se tairait pour rien
        if (SpotifyWeb.PKG.equals(now.app) && SpotifyWeb.connected()) {
            // Spotify Connect : la lecture passe au Mac toute seule (même titre, même seconde).
            handoffStart(false);
            SpotifyWeb.transfer(false, now.playing, ok -> { if (!ok) { handoffDone(); toast(Tr.t("Spotify ne voit pas le Mac : ouvre Spotify dessus")); } });
            return;
        }
        if (now.playing) PhoneWatch.control(ctx, "", "toggle", true);     // se taire d'abord : un seul appareil par compte
        try {
            RemoteService.sendMac("handoff_to_mac", new JSONObject().put("title", now.title).put("artist", now.artist)
                    .put("position", now.now() / 1000.0).put("app", now.app != null && now.app.endsWith(".youtube") ? "youtube" : PhoneQueue.DEEZER.equals(now.app) ? "deezer" : "apple"));
        } catch (org.json.JSONException ignored) {
            return;
        }
        toast(Tr.t("Le Mac cherche le titre…"));
        handoffStart(false);
    }

    /** Spotify Connect : la lecture passe à l'autre appareil, même titre, même seconde. */
    void connectTo(Now now, boolean toPhone) {
        handoffStart(!toPhone);
        SpotifyWeb.transfer(toPhone, now.playing, ok -> {
            main.postDelayed(this::handoffDone, 1500);
            if (!ok) toast(Tr.t(toPhone ? "Spotify ne voit pas ce téléphone : ouvre Spotify dessus" : "Spotify ne voit pas le Mac : ouvre Spotify dessus"));
        });
    }

    /** Le Mac réclame ce que joue ce téléphone. */
    void pullToMac() {
        Now now = PhoneWatch.phoneNow();
        if (now != null) toMac(now);
    }

    // --- Sur quel appareil ça joue -------------------------------------------------------

    void closeDevices() {
        final View menu = deviceMenu;
        deviceMenu = null;
        if (menu == null) return;
        menu.animate().alpha(0).scaleX(.92f).scaleY(.92f).setDuration(140).withEndAction(() -> {
            if (menu.getParent() instanceof ViewGroup) ((ViewGroup) menu.getParent()).removeView(menu);
        }).start();
    }

    void openDevices() {
        final Now now = last;
        if (now == null || island == null) return;
        LinearLayout card = new LinearLayout(ctx);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(6), dp(6), dp(6), dp(6));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(0xFF1C1C1E);
        bg.setCornerRadius(dp(16));
        card.setBackground(bg);
        card.setClickable(true);
        String playing = now.title + " · " + Tr.t("en cours"), here = Tr.t("Continuer ici, à") + " " + format(now.now());
        // Spotify relié : la bascule passe par Spotify Connect, et l'appareil qui joue est celui que Spotify annonce.
        final boolean spotify = SpotifyWeb.connected() && (SpotifyWeb.PKG.equals(now.app) || "com.spotify.client".equals(now.appBundle));
        if (spotify) SpotifyWeb.refresh();
        final boolean known = spotify && !SpotifyWeb.deviceType.isEmpty();
        card.addView(deviceRow("sym_laptopcomputer", "Ce Mac", now.mac ? playing : here, known ? "Computer".equals(SpotifyWeb.deviceType) : now.mac, () -> {
            if (spotify) connectTo(now, false); else if (!now.mac) toMac(now);
        }));
        card.addView(deviceRow("sym_iphone", "Ce téléphone", now.mac ? here : playing, known ? "Smartphone".equals(SpotifyWeb.deviceType) : !now.mac, () -> {
            if (spotify) { connectTo(now, true); return; }
            // C'est le Mac qui mène : il se tait, identifie le titre, puis répond par `handoff_to_phone`.
            if (now.mac) { RemoteService.sendMac("handoff_ask", new JSONObject()); handoffStart(true); }
        }));
        // Au-dessus des commandes, calé à droite.
        android.graphics.Rect at = new android.graphics.Rect(0, 0, deviceB.getWidth(), deviceB.getHeight());
        island.offsetDescendantRectToMyCoords(deviceB, at);
        int w = dp(236), h = dp(2 * 44 + 12);
        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(w, h, Gravity.TOP | Gravity.START);
        lp.leftMargin = Math.max(at.right - w, dp(6));
        lp.topMargin = Math.max(at.top - h - dp(4), dp(6));
        island.addView(card, lp);
        card.setAlpha(0);
        card.setScaleX(.92f);
        card.setScaleY(.92f);
        card.setPivotX(w);
        card.setPivotY(h);
        card.animate().alpha(1).scaleX(1).scaleY(1).setDuration(260).setInterpolator(new android.view.animation.OvershootInterpolator(1.3f)).start();
        deviceMenu = card;
    }

    /** Les écouteurs : une petite carte au-dessus des commandes, calée à gauche, avec leur batterie (comme « Lecture depuis »). */
    void openEars() {
        final Live.Ears ears = Live.earsNow();
        if (ears == null || island == null) return;
        LinearLayout card = new LinearLayout(ctx);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(6), dp(6), dp(6), dp(6));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(0xFF1C1C1E);
        bg.setCornerRadius(dp(16));
        card.setBackground(bg);
        card.setClickable(true);
        card.addView(deviceRow("sym_airpods", ears.name, ears.level >= 0 ? ears.level + " %" : Tr.t("Batterie non communiquée par ces écouteurs"), false, () -> { }));
        android.graphics.Rect at = new android.graphics.Rect(0, 0, earsB.getWidth(), earsB.getHeight());
        island.offsetDescendantRectToMyCoords(earsB, at);
        int w = dp(236), h = dp(56);
        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(w, h, Gravity.TOP | Gravity.START);
        lp.leftMargin = Math.max(at.left, dp(6));
        lp.topMargin = Math.max(at.top - h - dp(4), dp(6));
        island.addView(card, lp);
        card.setAlpha(0);
        card.setScaleX(.92f);
        card.setScaleY(.92f);
        card.setPivotX(0);
        card.setPivotY(h);
        card.animate().alpha(1).scaleX(1).scaleY(1).setDuration(260).setInterpolator(new android.view.animation.OvershootInterpolator(1.3f)).start();
        deviceMenu = card;
    }

    View deviceRow(String symbol, String name, String detail, boolean on, Runnable action) {
        LinearLayout row = new LinearLayout(ctx);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(10), 0, dp(10), 0);
        if (on) {
            GradientDrawable bg = new GradientDrawable();
            bg.setColor(0x12FFFFFF);
            bg.setCornerRadius(dp(11));
            row.setBackground(bg);
        }
        ImageView icon = new ImageView(ctx);
        setIcon(icon, symbol, 14);
        icon.setPadding(0, 0, 0, 0);
        icon.setScaleType(ImageView.ScaleType.FIT_CENTER);
        row.addView(icon, new LinearLayout.LayoutParams(dp(23), dp(16)));
        LinearLayout names = new LinearLayout(ctx);
        names.setOrientation(LinearLayout.VERTICAL);
        TextView a = label(13, Type.of(ctx, 500), Color.WHITE);
        a.setText(Tr.t(name));
        TextView b = label(11, Type.of(ctx, 400), 0x8CFFFFFF);
        b.setText(detail);
        names.addView(a);
        names.addView(b);
        LinearLayout.LayoutParams nl = new LinearLayout.LayoutParams(0, -2, 1);
        nl.leftMargin = dp(10);
        row.addView(names, nl);
        if (on) {
            ImageView check = new ImageView(ctx);
            check.setImageDrawable(new GlyphDrawable(GlyphDrawable.CHECK, Color.WHITE, density));
            row.addView(check, new LinearLayout.LayoutParams(dp(20), dp(20)));
        }
        row.setOnClickListener(v -> { closeDevices(); action.run(); });
        row.setLayoutParams(new LinearLayout.LayoutParams(-1, dp(44)));
        return row;
    }
    void agendaMessage(JSONObject m) {
        calendarOn = m.optBoolean("on", false);
        lastAgenda = m.optJSONArray("events");
        if (agenda != null) main.post(() -> agenda.set(lastAgenda));
    }

    void searchText(String q) { main.post(() -> { if (upNext != null) upNext.typedElsewhere(q); }); }
    void searchMessage(JSONObject m) { if (upNext != null) upNext.found(m); }
    void addedMessage(JSONObject m) { if (upNext != null) upNext.added(m); }

    // --- Actions ------------------------------------------------------------------------

    void command(String action) {
        Now now = last;
        if (now == null) return;
        if (!now.mac && action.equals("toggle") && !now.playing) PhoneVolume.makeAudible(ctx);
        if (now.remembered) {
            if (action.equals("toggle") || action.equals("next") || action.equals("previous")) LastPlayed.play(ctx, now);
            return;
        }
        final boolean wasPlaying = now.playing;
        if (action.equals("toggle")) {
            // Réponse tout de suite : l'icône et la barre changent avant que le lecteur ne réponde.
            now.position = now.now();
            now.at = SystemClock.elapsedRealtime();
            now.playing = !now.playing;
            draw(now);
        }
        if (now.mac) {
            RemoteService.macCommand(action, null);
            return;
        }
        if (action.equals("favorite") && now.favorite != null) { now.favorite = !now.favorite; draw(now); }
        if (action.equals("toggle")) {
            // Comme sur le Mac : lecture et pause en fondu (le volume de la personne est rendu ensuite).
            final String app = now.app;
            PhoneVolume.fade(ctx, wasPlaying, () -> PhoneWatch.control(ctx, app, action, wasPlaying));
        } else PhoneWatch.control(ctx, now.app, action, wasPlaying);
        if (action.equals("shuffle") || action.equals("repeat")) phoneChanged();   // l'état supposé a changé
        // Le shuffle refait l'ordre de « À suivre » : on relit la liste du téléphone un instant après.
        if (action.equals("shuffle")) for (int d : new int[]{1000, 2500}) main.postDelayed(() -> { if (shown && last != null && !last.mac) feedPhoneQueue(true); }, d);
    }

    void toast(String text) {
        android.widget.Toast.makeText(ctx, text, android.widget.Toast.LENGTH_SHORT).show();
    }

    void seek(float fraction, boolean done) {
        Now now = last;
        if (now == null || now.duration <= 0 || now.remembered) return;
        long ms = (long) (now.duration * fraction);
        if (!done) {
            now.position = ms;
            now.at = SystemClock.elapsedRealtime();
            updateTimes(now);
            return;
        }
        now.position = ms;   // la barre reste où on l'a lâchée en attendant la réponse du lecteur
        now.at = SystemClock.elapsedRealtime();
        seekTarget = ms;
        seekAt = now.at;
        seekUntil = now.at + 2500;
        seekOnMac = now.mac;
        if (now.mac) RemoteService.macCommand("seek", ms / 1000.0);
        else {
            MediaController c = PhoneWatch.phoneController();
            if (c != null) c.getTransportControls().seekTo(ms);
        }
    }

    void copy() {
        Now now = last;
        if (now == null) return;
        android.content.ClipboardManager clip = ctx.getSystemService(android.content.ClipboardManager.class);
        clip.setPrimaryClip(android.content.ClipData.newPlainText("titre", now.title + " · " + now.artist));
    }
}
