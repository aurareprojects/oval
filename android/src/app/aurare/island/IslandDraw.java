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

/** L'îlot, étage 6 : dessiner ce qui joue (titre, pochette, temps) et la carte de notification. */
abstract class IslandDraw extends IslandViews {
    IslandDraw(Context context, Context window) { super(context, window); }


    /** La pilule montre ce qui se passe sur le téléphone à la place de la pochette et des barres, s'il y a quelque chose. */
    void applyLive(Now now) {
        Live.Item item = now.file ? null : Live.current();
        if (item != liveItem) {
            liveItem = item;
            liveView.set(item);
            if (!expanded && open < 0.05f && notif == null) { fixWindow(false); setOpen(open); }
        } else if (item != null) liveView.invalidate();
        boolean gaugeOn = gauge.getVisibility() == View.VISIBLE;
        liveView.setAlpha(gaugeOn ? 0f : 1f);
        int rest = item == null && !now.live ? View.VISIBLE : View.INVISIBLE;
        pillArt.setVisibility(rest);
        if (rest == View.INVISIBLE) { pillBars.setVisibility(View.INVISIBLE); pillBars.run(false); }
    }

    private boolean handoffWaiting, handoffFromMac;
    private final Runnable handoffTimeout = () -> handoffDone();

    /** On a demandé de passer la lecture d'un appareil à l'autre : la même lumière que pour un mix qui se prépare, jusqu'à ce que ça arrive. */
    void handoffStart(boolean fromMac) {
        handoffWaiting = true;
        handoffFromMac = fromMac;
        showLaunching(true);
        main.removeCallbacks(handoffTimeout);
        main.postDelayed(handoffTimeout, 10000);
    }

    void handoffDone() {
        if (!handoffWaiting) return;
        handoffWaiting = false;
        main.removeCallbacks(handoffTimeout);
        showLaunching(false);
    }

    void draw(Now now) {
        if (handoffWaiting && now != null && now.mac != handoffFromMac) handoffDone();      // le morceau est arrivé de l'autre côté
        if (now.live) { applyLive(now); return; }
        if (!now.file && !now.remembered) upNext.heard(now.title, now.artist, now.app);
        if (swap == null) swap = new CoverSwap(new View[]{art, pillArt}, new View[]{bars, pillBars});
        swap.update(now.mac + "|" + (now.coverOf.isEmpty() ? now.title : now.coverOf), () -> { if (shown && last != null) draw(last); });
        boolean hold = swap.holding;
        int[] colors = colors(now);
        if (!hold) {
            pillArt.setImageBitmap(now.art);
            art.setImageBitmap(now.art);
            shapeArt(isWide(now));
        }
        float rest = now.playing || now.file ? 1f : .92f;      // en pause, la pochette se retire un peu (comme sur le Mac)
        if (!morphing && art.getScaleX() != rest) art.animate().scaleX(rest).scaleY(rest).setDuration(300).start();
        if (now.art == null) {
            pillArt.setBackgroundColor(0x1FFFFFFF);
            art.setBackgroundColor(0x1FFFFFFF);
        }
        upNext.look(colors);
        if (!hold) {
            pillBars.setLook(colors);
            bars.setLook(colors);
        }
        pillBars.setVisibility(wave ? View.VISIBLE : View.INVISIBLE);
        pillBars.run(now.playing && wave && !expanded);
        bars.run(now.playing && expanded);
        applyLive(now);
        title.setText(now.title);
        artist.setText(now.artist);
        // Qualité et sortie du son (Lossless · MacBook Pro) ; sans l'info, on dit seulement où ça joue.
        String where = "";      // la sortie du son n'est plus montrée (comme sur le Mac)
        String grade = now.badge.equals("hires") ? "Hi-Res Lossless" : now.badge.equals("lossless") ? "Lossless" : now.badge.equals("atmos") ? "Dolby Atmos" : now.badge.equals("hifi") ? "HiFi" : now.badge.startsWith("kbps:") ? now.badge.substring(5) : "";
        String line = !grade.isEmpty() ? grade : where;      // comme sur le Mac : la qualité seule ; sinon, où ça sort
        tag.setText(line.isEmpty() && now.mac ? Tr.t("Sur le Mac") : line);
        handoffB.setVisibility(View.GONE);
        // D'où sort le son : la sortie du Mac, ou celle de ce téléphone. La qualité garde sa place, la mention suit.
        String out = now.file || now.remembered ? "" : now.mac ? now.output : SpotifyWeb.PKG.equals(now.app) && SpotifyWeb.connected() && !SpotifyWeb.device.isEmpty() ? SpotifyWeb.device : Output.device(ctx);      // le nom de l'appareil, pas la sortie audio
        outTag.setText(out);
        outTag.setVisibility(out.isEmpty() ? View.GONE : View.VISIBLE);
        // Le même écart de chaque côté du point (6 dp), seulement quand une qualité le précède.
        GradientDrawable dot = new GradientDrawable();
        dot.setShape(GradientDrawable.OVAL);
        dot.setColor(0x66FFFFFF);
        dot.setSize(dp(3), dp(3));
        outTag.setCompoundDrawablesRelativeWithIntrinsicBounds(grade.isEmpty() ? null : dot, null, null, null);      // sans « IntrinsicBounds », le point n'avait aucune taille et ne se voyait pas
        outTag.setCompoundDrawablePadding(dp(6));
        // L'étiquette de qualité garde sa marge à droite (8 dp, invisible ; celle du cadre « HiFi » est dedans) : on la retire de l'écart voulu.
        outTag.post(() -> {
            LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) outTag.getLayoutParams();
            int want = grade.isEmpty() ? 0 : dp(6) - (now.badge.equals("hifi") ? 0 : tag.getPaddingRight());      // le cadre « HiFi » enferme sa marge : l'écart se compte depuis son trait
            if (lp.leftMargin != want) { lp.leftMargin = want; outTag.setLayoutParams(lp); }
        });
        if (!out.isEmpty() && grade.isEmpty()) tag.setText("");
        tag.setVisibility(tag.getText().length() == 0 ? View.GONE : View.VISIBLE);      // pas de trou entre l'icône et la mention
        // Le bouton « sur quel appareil » : quand il y a les deux, le Mac et ce téléphone.
        deviceB.setVisibility(!now.file && !now.remembered && RemoteService.linked() ? View.VISIBLE : View.GONE);
        earsB.setVisibility(!now.file && !now.remembered && Live.earsNow() != null ? View.VISIBLE : View.GONE);
        earsB.setAlpha(now.mac ? .4f : 1f);      // grisé quand le son qu'on voit joue sur le Mac : ces écouteurs sont ceux du téléphone
        showSourceIcon(now);
        // Deezer : « HiFi » dans un petit cadre, sans l'icône de l'app ; « 320 kbit/s » en texte seul (comme sur le Mac).
        if (now.badge.equals("hifi")) {
            tag.setCompoundDrawablesRelative(null, null, null, null);
            GradientDrawable frame = new GradientDrawable();
            frame.setCornerRadius(dp(3.5f));
            frame.setStroke(dp(1), 0x8CFFFFFF);
            tag.setBackground(frame);
            tag.setTextSize(TypedValue.COMPLEX_UNIT_SP, 9);
            tag.setTextColor(0x8CFFFFFF);
            tag.setPadding(dp(4), dp(1.5f), dp(4), dp(1.5f));
        } else {
            tag.setBackground(null);
            tag.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
            tag.setTextColor(0xB0FFFFFF);
            if (now.badge.startsWith("kbps:")) tag.setCompoundDrawablesRelative(null, null, null, null);
        }
        // Qualité connue : la vague Apple Lossless remplace l'icône de l'app, à gauche du texte (comme sur le Mac).
        boolean spotify = now.mac ? "com.spotify.client".equals(now.appBundle) : SpotifyWeb.PKG.equals(now.app);      // le logo est celui d'Apple : Spotify n'a que le mot
        if (!grade.isEmpty() && !now.badge.equals("hifi") && !now.badge.startsWith("kbps:") && !spotify) {
            Drawable wave = ctx.getDrawable(R.drawable.lossless_wave);
            wave.setBounds(0, 0, dp(15), dp(9));
            tag.setCompoundDrawablesRelative(wave, null, null, null);
            tag.setCompoundDrawablePadding(dp(5));
            tag.setPadding(0, dp(1), dp(8), dp(2));
        }
        title.setEllipsize(now.file ? android.text.TextUtils.TruncateAt.MIDDLE : android.text.TextUtils.TruncateAt.END);
        if (now.file) {          // un fichier : ni commandes, ni liste ; son icône ; « Ouvrir » s'il est arrivé
            art.setImageResource(R.drawable.file_glyph);
            pillArt.setImageResource(R.drawable.file_glyph);
            art.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
            tag.setText(Tr.t("Fichier"));
            boolean running = fileCancel != null;
            handoffB.setText(Tr.t(fileUri != null ? "Ouvrir" : running ? "Annuler" : "Fermer"));
            handoffB.setVisibility(View.VISIBLE);
            controls.setVisibility(View.INVISIBLE);
            star.setVisibility(View.GONE);
            copyB.setVisibility(View.GONE);
            progress.setLook(colors);
            updateTimes(now);
            return;
        }
        controls.setVisibility(View.VISIBLE);
        art.setScaleType(ImageView.ScaleType.CENTER_CROP);
        feedQueue(now);
        star.setVisibility(showFavorite && now.favorite != null ? View.VISIBLE : View.GONE);
        if (now.favorite != null) {
            boolean deezer = now.mac ? "com.deezer.deezer-desktop".equals(now.appBundle) : "deezer.android.app".equals(now.app);
            if (deezer) {                       // le coeur de Deezer, comme sur le Mac
                star.setImageResource(now.favorite ? R.drawable.heart_fill : R.drawable.heart_line);
                star.setPadding(dp(8.5f), dp(6.5f), dp(8.5f), dp(6.5f));
                star.setColorFilter(now.favorite ? 0xFFA238FF : Color.WHITE);
            } else {
                setIcon(star, now.favorite ? "sym_star_fill" : "sym_star", 14);
                star.setColorFilter(Color.WHITE);
            }
        }
        copyB.setVisibility(showCopy ? View.VISIBLE : View.GONE);
        shuffleB.setVisibility(showShuffle && now.shuffle != null ? View.VISIBLE : View.INVISIBLE);
        shuffleB.setAlpha(Boolean.TRUE.equals(now.shuffle) ? 1f : 0.4f);
        repeatB.setVisibility(showRepeat && now.repeat >= 0 ? View.VISIBLE : View.INVISIBLE);
        repeatB.setAlpha(now.repeat > 0 ? 1f : 0.4f);
        setIcon(repeatB, now.repeat == 2 ? "sym_repeat_1" : "sym_repeat", 14);
        setIcon(playB, now.playing ? "sym_pause_fill" : "sym_play_fill", 26);
        progress.setLook(colors);
        updateTimes(now);
        main.removeCallbacks(tick);
        if (expanded && now.playing) main.postDelayed(tick, 250);
    }

    void updateTimes(Now now) {
        if (now.file) {          // octets reçus / total, en Mo
            left.setText(String.format(java.util.Locale.US, "%.1f", now.position / 1e6));
            right.setText(now.duration > 0 ? String.format(java.util.Locale.US, "%.1f Mo", now.duration / 1e6) : "");
            progress.setFraction(now.duration > 0 ? now.position / (float) now.duration : 0);
            return;
        }
        long p = now.now();
        left.setText(format(p));
        right.setText(now.duration > 0 ? format(now.duration) : "");      // la durée du morceau, pas ce qui reste
        progress.setFraction(now.duration > 0 ? p / (float) now.duration : 0);
    }
    Runnable tickRef() { return tick; }

    int notifW() { return screenW() - dp(16); }

    /** Faux : l'îlot n'est pas à l'écran (la carte s'affichera dans sa propre fenêtre). */
    boolean showNotif(View content) {
        if (!shown || island == null || shadeCovered || asideOn || fileNow != null) return false;
        if (notif != null) island.removeView(notif);
        if (expanded) setExpanded(false);
        notif = content;
        content.setAlpha(0);
        island.addView(content, new FrameLayout.LayoutParams(notifW(), ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        notifResized();
        notifSpring.to(1, .46f, .78f, null);
        return true;
    }

    /** La carte a changé de hauteur (champ de réponse). */
    void notifResized() {
        if (notif == null) return;
        notif.measure(View.MeasureSpec.makeMeasureSpec(notifW(), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
        notifH = notif.getMeasuredHeight();
        fixWindow(true);
        setOpen(open);
    }

    void notifTyping(boolean on) { setTyping(on); }

    /** La personne vient d'ouvrir Deezer ou Apple Music : si rien ne joue, l'îlot passe sur cette app. */
    void appOpened(String pkg) {
        if ((mac != null && mac.playing) || (phone != null && phone.playing)) return;
        if (!PhoneWatch.prefer(pkg)) return;
        source.focus(false, SystemClock.elapsedRealtime());
        pausedSince = SystemClock.elapsedRealtime();
        phoneChanged();
    }

    /** L'îlot est ouvert : on s'en sert, une notification attendra qu'il se referme. */
    boolean inUse() { return shown && expanded; }

    /** Haut de la carte : ce qu'il faut laisser à la caméra. */
    int notifTopPad() { return Math.max(cutoutBottom - collapsedTop() + dp(4), dp(14)); }

    void endNotif(View content) {
        if (notif != content || notif == null) return;
        setTyping(false);
        notifSpring.to(0, .38f, .92f, () -> {
            if (notif != content) return;
            if (island != null) island.removeView(content);
            notif = null;
            if (!shown) return;
            fixWindow(expanded);
            setOpen(open);
            if (expanded) settle();
            refresh();
        });
    }
}
