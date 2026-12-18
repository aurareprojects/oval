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

/** L'îlot, étage 4 : s'effacer, se poser dans l'appli, le volume, se cacher, trouver le trou de la caméra. */
abstract class IslandVolume extends IslandCards {
    IslandVolume(Context context, Context window) { super(context, window); }


    /** Volet des notifications ouvert : l'îlot s'efface (et ne reçoit plus les touchers) puis revient. */
    void setCovered(boolean covered) {
        shadeCovered = covered;
        applyCovered();
    }

    /**
     * Le panneau de volume du système s'affiche. La fenêtre du service d'accessibilité est au-dessus de lui : le temps
     * qu'il soit là, l'îlot passe dans une fenêtre ordinaire, qu'Android range sous le panneau. Rien n'est découpé ni
     * fermé. Sans l'autorisation « par-dessus les autres apps », l'îlot s'efface le temps du panneau.
     */
    void aside(long ms) {
        if (!shown || host == null || !(expanded || notif != null)) return;   // la petite pilule ne le gêne pas
        main.removeCallbacks(asideEnd);
        main.postDelayed(asideEnd, ms);
        panelGone = 0;
        if (asideOn) return;
        asideOn = true;
        if (windowContext != ctx && Settings.canDrawOverlays(ctx)) under = moveWindow(true);
        applyCovered();
    }

    void dock(boolean on) {
        docked = on;
        applyDock();
    }

    void applyDock() {
        if (island == null) return;
        boolean hide = docked && !expanded && open < 0.05f && notif == null;
        if (hide == dockHidden) return;
        dockHidden = hide;
        island.animate().cancel();
        island.animate().alpha(hide ? 0f : 1f).scaleX(1).scaleY(1).setDuration(0).start();
    }

    /** Où est la pilule repliée, en dp depuis le haut gauche de l'écran : centre, largeur, hauteur. */
    String pillSpot() {
        float cx = screenW() / 2f + pillShift();
        return String.format(java.util.Locale.ROOT, "{\"x\":%.1f,\"y\":%.1f,\"w\":%.1f,\"h\":%.1f}",
                cx / density, (collapsedTop() + pillH() / 2f) / density, pillW() / density, pillH() / density);
    }
    /** Ce que l'îlot montre en ce moment : les boutons de volume le suivent. */
    Now showing() { return last; }

    /** L'îlot est fermé, seul et à l'écran : il peut montrer le volume à la place du panneau d'Android. */
    boolean canGauge() {
        if (!shown || host == null || gauge == null || notif != null || shadeCovered || asideOn) return false;
        // La pilule d'un appel ou d'un minuteur : le volume reste à Android. Ouvert sur le lecteur, une activité en cours ne gêne pas.
        if (!expanded && last != null && last.live) return false;
        if (!expanded) return open < 0.05f;
        // Ouvert sur le lecteur : la jauge prend la place de la qualité. Sur les notifs ou l'agenda, celle d'Android.
        return open > 0.9f && inlineGauge != null && !card.away() && !drop.on() && fileNow == null;
    }

    void gauge(float level, boolean paused) {
        if (expanded) {
            if (inlineGauge == null) return;
            inlineGauge.set(level, paused);
            inlineGauge.animate().cancel();
            if (inlineGauge.getVisibility() != View.VISIBLE) { inlineGauge.setAlpha(0); inlineGauge.setVisibility(View.VISIBLE); }
            inlineGauge.animate().alpha(1).withEndAction(null).setDuration(140).start();
            tagLine.animate().cancel();
            tagLine.animate().alpha(0).setDuration(140).start();
            main.removeCallbacks(gaugeEnd);
            main.postDelayed(gaugeEnd, 1500);
            return;
        }
        if (liveView != null) liveView.setAlpha(0f);
        gauge.set(level, paused);
        gauge.animate().cancel();
        if (gauge.getVisibility() != View.VISIBLE) { gauge.setAlpha(0); gauge.setVisibility(View.VISIBLE); }
        gauge.animate().alpha(1).withEndAction(null).setDuration(140).start();
        pillArt.animate().cancel();
        pillBars.animate().cancel();
        pillArt.setAlpha(0f);
        pillBars.setAlpha(0f);
        main.removeCallbacks(gaugeEnd);
        main.postDelayed(gaugeEnd, 1500);
    }

    /**
     * Refait la fenêtre de l'îlot sous (ou de nouveau au-dessus) des fenêtres du système, avec les mêmes vues. Android
     * oblige à la retirer puis à la reposer, et entre les deux il n'y a rien à l'écran (l'îlot clignotait) : une photo
     * de l'îlot est posée par-dessus le temps de l'échange, et retirée une fois la nouvelle fenêtre dessinée.
     */
    boolean moveWindow(boolean below) {
        finishMove();
        if (below && !Settings.canDrawOverlays(ctx)) return false;
        moveTo = () -> {
            int before = params.type;
            try {
                wm.removeViewImmediate(host);
            } catch (RuntimeException e) {
                return;
            }
            params.type = below ? WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY : WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY;
            params.token = null;      // chaque sorte de fenêtre reçoit le sien
            try {
                (below ? ctx.getSystemService(WindowManager.class) : wm).addView(host, params);
            } catch (RuntimeException e) {
                params.type = before;
                params.token = null;
                try { (below ? wm : ctx.getSystemService(WindowManager.class)).addView(host, params); } catch (RuntimeException ignored) { }
                under = false;
                applyCovered();
            }
        };
        ghost = photograph();
        if (ghost == null) finishMove();
        else main.postDelayed(moveRun, 80);      // le temps que la photo soit à l'écran
        return true;
    }

    /** Fait l'échange en attente, s'il y en a un. */
    void finishMove() {
        main.removeCallbacks(moveRun);
        Runnable move = moveTo;
        moveTo = null;
        if (move == null) return;
        move.run();
        main.removeCallbacks(ghostRun);
        main.postDelayed(ghostRun, 220);         // le temps que la nouvelle fenêtre soit dessinée
    }

    void dropGhost() {
        main.removeCallbacks(ghostRun);
        if (ghost == null) return;
        try { wm.removeViewImmediate(ghost); } catch (RuntimeException ignored) { }
        ghost = null;
    }

    /** Une image faite à la main ne découpe pas les coins arrondis : on remet le noir de l'îlot aux coins de la pochette. */
    void squareOff(android.graphics.Canvas c, View v, float radiusDp) {
        if (v == null || !v.isShown() || !expanded) return;
        int[] at = new int[2], from = new int[2];
        v.getLocationInWindow(at);
        host.getLocationInWindow(from);
        float x = at[0] - from[0], y = at[1] - from[1], w = v.getWidth() * v.getScaleX(), h = v.getHeight() * v.getScaleY();
        float r = dp(radiusDp) * v.getScaleX();
        android.graphics.Path corners = new android.graphics.Path();
        corners.setFillType(android.graphics.Path.FillType.EVEN_ODD);
        corners.addRect(x - 1, y - 1, x + w + 1, y + h + 1, android.graphics.Path.Direction.CW);
        corners.addRoundRect(x, y, x + w, y + h, r, r, android.graphics.Path.Direction.CW);
        android.graphics.Paint black = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
        black.setColor(0xFF000000);
        c.drawPath(corners, black);
    }

    /** L'îlot tel qu'il est, en image, dans une fenêtre à lui, exactement par-dessus. `null` : pas possible. */
    View photograph() {
        dropGhost();
        int w = host.getWidth(), h = host.getHeight();
        if (w <= 0 || h <= 0) return null;
        try {
            Bitmap shot = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
            android.graphics.Canvas canvas = new android.graphics.Canvas(shot);
            host.draw(canvas);
            squareOff(canvas, art, 14);
            ImageView view = new ImageView(ctx);
            view.setImageBitmap(shot);
            WindowManager.LayoutParams p = new WindowManager.LayoutParams();
            p.copyFrom(params);
            p.type = windowContext != ctx ? WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY : params.type;
            p.token = null;
            p.width = w;
            p.height = h;
            p.flags |= WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE;
            p.flags &= ~WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM;
            p.windowAnimations = 0;
            p.setTitle("Mirror photo");
            noMoveAnimation(p);
            wm.addView(view, p);
            return view;
        } catch (RuntimeException e) {
            return null;
        }
    }

    void back() {
        asideOn = false;
        if (under && shown && host != null) moveWindow(false);
        under = false;
        applyCovered();
    };

    void applyCovered() {
        boolean covered = asideOn ? !under : shadeCovered;
        if (!shown || host == null || params == null) return;
        params.flags = touchFlag(params.flags, covered);
        try {
            wm.updateViewLayout(host, params);
        } catch (RuntimeException ignored) {
        }
        host.animate().cancel();
        host.animate().alpha(covered ? 0f : 1f).setDuration(160).start();
    }

    /**
     * La fenêtre ne prend pas les touchers quand l'îlot est couvert, ni pendant qu'il se referme : elle est encore grande,
     * et un toucher dans l'app en dessous était pris pour un toucher sur la pilule, ce qui le rouvrait en plein morphing.
     * Jamais « non touchable » sous le panneau de volume : Android rend alors la fenêtre transparente (80 %).
     */
    int touchFlag(int flags, boolean covered) {
        boolean off = covered || (closing && System.currentTimeMillis() - closingAt < 1000 && !expanded && notif == null && !under);
        return off ? flags | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE : flags & ~WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE;
    }

    void hide() { hide(true); }

    void hide(boolean animate) {
        if (!shown) return;
        if (shake != null) shake.watch(false);
        watchHome(false);
        shown = false;
        expanded = false;
        closing = false;
        asideOn = under = false;
        main.removeCallbacks(asideEnd);
        main.removeCallbacks(moveRun);
        moveTo = null;
        dropGhost();
        tight = false;
        winY = 0;
        main.removeCallbacks(tightenRun);
        openSpring.stop();
        queueSpring.stop();
        notifSpring.stop();
        notifSpring.x = notifSpring.v = 0;
        notifT = 0;
        notif = null;
        // La prochaine fenêtre repart de zéro : rien ne doit rester de celle-ci.
        openSpring.x = openSpring.v = 0;
        queueSpring.x = queueSpring.v = 0;
        open = 0;
        page = 0;
        pageT = 0;
        typing = false;
        // Disparition : la pilule rentre dans la caméra avant que la fenêtre ne soit retirée.
        final View gone = host;
        final View pillGone = island;
        final Runnable remove = () -> {
            try {
                wm.removeView(gone);
            } catch (RuntimeException ignored) {   // déjà retirée
            }
        };
        pillGone.animate().cancel();
        if (!animate) {
            remove.run();   // on refait l'îlot : l'ancienne fenêtre part tout de suite, jamais de fantôme
        } else {
            // Filet de sécurité : si l'animation ne finit pas (fenêtre cachée, volet des notifications), la fenêtre part quand même.
            new android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(remove, 500);
        }
        pillGone.setPivotX(pillGone.getWidth() / 2f);
        pillGone.setPivotY(pillGone.getHeight() / 2f);
        pillGone.animate().alpha(0).scaleX(.55f).scaleY(.55f).setDuration(240)
                .setInterpolator(new android.view.animation.AccelerateInterpolator())
                .withEndAction(remove).start();
        pillBars.run(false);
        bars.run(false);
        main.removeCallbacks(tick);
    }

    void destroy() {
        main.removeCallbacksAndMessages(null);
        hide(false);
    }

    /** Premier essai avant que la fenêtre existe : l'écran sait où est le trou (sinon, on devine). */
    void place() {
        Rect hole = null;
        try {
            DisplayCutout cut = ctx.getSystemService(android.hardware.display.DisplayManager.class)
                    .getDisplay(Display.DEFAULT_DISPLAY).getCutout();
            if (cut != null && !cut.getBoundingRects().isEmpty()) hole = cut.getBoundingRects().get(0);
        } catch (RuntimeException ignored) {
        }
        useHole(hole, 0);
    }

    /** Une fois la fenêtre posée : les marges de la fenêtre disent mieux où est la caméra (ou la barre d'état). */
    void measureHole() {
        if (!shown) return;
        Rect hole = null;
        // Les coordonnées de l'écran (pas celles de la fenêtre, qui est plus étroite et décalée).
        try {
            DisplayCutout cut = ctx.getSystemService(android.hardware.display.DisplayManager.class)
                    .getDisplay(Display.DEFAULT_DISPLAY).getCutout();
            hole = nearestHole(cut);
        } catch (RuntimeException ignored) {
        }
        WindowInsets insets = host.getRootWindowInsets();
        int bar = insets == null ? 0 : insets.getInsets(WindowInsets.Type.statusBars()).top;
        if (hole == null && insets != null) {
            hole = nearestHole(insets.getDisplayCutout());
            if (hole != null) {
                int[] at = new int[2];
                host.getLocationOnScreen(at);
                hole.offset(at[0], at[1]);   // ces marges-là sont relatives à la fenêtre
            }
        }
        useHole(hole, bar);
        if (!expanded) fixWindow(false);
        setOpen(open);
    }

    /** Le trou le plus proche du haut et du milieu de l'écran. */
    Rect nearestHole(DisplayCutout cut) {
        if (cut == null || cut.getBoundingRects().isEmpty()) return null;
        int screen = screenW();
        Rect best = null;
        for (Rect r : cut.getBoundingRects())
            if (r.top <= dp(12) && (best == null || Math.abs(r.centerX() - screen / 2) < Math.abs(best.centerX() - screen / 2))) best = new Rect(r);
        return best;
    }

    void useHole(Rect hole, int statusBar) {
        int screen = screenW();
        if (hole != null) {
            cutoutTop = hole.top;
            cutoutBottom = hole.bottom;
            holeW = hole.width();
            holeDx = hole.centerX() - screen / 2;
        } else {
            // Pas de trou connu : au milieu de la barre d'état.
            int bar = statusBar > 0 ? statusBar : dp(24);
            cutoutTop = bar / 4;
            cutoutBottom = bar - bar / 4;
            holeW = 0;
            holeDx = 0;
        }
    }
}
