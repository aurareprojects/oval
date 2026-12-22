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

/** L'îlot, étage 7 : ouvrir, fermer, la taille de la fenêtre, la liste qui sort, le clavier. */
abstract class IslandMotion extends IslandDraw {
    IslandMotion(Context context, Context window) { super(context, window); }


    /** Secoué, îlot ouvert : le lecteur laisse sa place à « Envoyer au Mac ». */
    void showDrop() {
        if (!expanded || notif != null || card.on()) return;
        if (drop.on()) { drop.hide(); return; }
        if (typing) upNext.hideKeyboard();
        closeDevices();
        if (page == 1) setPage(0);
        card.reset();
        drop.show(openW(), boxHeight(), topPad(), dp(SIDE), () -> setExpanded(false));
    }

    /**
     * Pendant la fermeture la fenêtre ne prend pas les touchers. Si la fin de l'animation ne vient jamais (ressort remplacé,
     * écran éteint en route), elle restait intouchable : la pilule était là mais un toucher passait à l'app derrière.
     */
    final Runnable closeSafety = () -> {
        if (expanded || !closing) return;
        closing = false;
        if (box != null) box.setVisibility(View.INVISIBLE);
        fixWindow(false);
        setOpen(open);
    };

    void setExpanded(boolean value) {
        if (expanded == value || !shown) return;
        loosen();
        expanded = value;
        closing = !value;
        closingAt = System.currentTimeMillis();
        main.removeCallbacks(closeSafety);
        if (!value) main.postDelayed(closeSafety, 1000);
        // Déplié, l'écran reste allumé (sinon il s'éteint au bout de quelques secondes, même sur l'écran verrouillé).
        host.setKeepScreenOn(value);
        focus();
        watchHome(value);
        if (shake == null) shake = new Shake(ctx, host, this::showDrop);
        shake.watch(value);
        if (value) card.open();
        if (value && !bigCover) placeBigCover();         // la pochette agrandie est rendue à l'ouverture suivante, pas pendant qu'elle se ferme
        if (!value) bigCover = false;
        if (!value) {
            main.removeCallbacks(gaugeEnd);
            gaugeEnd.run();
        }
        if (!value) {
            page = 0;
            closeDevices();
            upNext.reset();
            setTyping(false);
            queueSpring.to(0, .36f, .9f, null);
        } else if (!card.on() && upNext.resumeSearch() && pagesOn()) {
            host.post(() -> setPage(1));
        }
        if (value && last != null && last.mac) {
            RemoteService.sendMac("queue_get", new JSONObject());
        }
        if (value && last != null && !last.mac && SpotifyWeb.PKG.equals(last.app)) SpotifyWeb.refresh();
        queueWatch(value);
        if (value) RemoteService.nudge();      // on va s'en servir : la liaison est-elle bien vivante ?
        Now now = current();
        if (value) {
            box.setVisibility(View.VISIBLE);
            // La fenêtre prend sa taille pleine UNE fois, avant l'animation : redimensionner une fenêtre
            // à chaque image est ce qui rendait l'ouverture saccadée.
            fixWindow(true);
        }
        if (now != null) draw(now);
        openSpring.to(value ? 1 : 0, value ? .42f : .36f, value ? .76f : .9f, () -> {
            if (!expanded) {
                closing = false;
                box.setVisibility(View.INVISIBLE);
                drop.reset();
                card.hide();
                fixWindow(false);
                setOpen(open);          // replié : la marge invisible sous la pilule est posée maintenant que la fermeture est finie
            } else {
                settle();
            }
            Now n = current();
            if (n != null) draw(n);
            refresh();
        });
    }

    void loosen() {
        main.removeCallbacks(tightenRun);
        if (!tight) return;
        tight = false;
        winY = 0;
        fixWindow(true);
        setOpen(open);
    }

    /** À appeler après un changement : resserre la fenêtre quand tout s'est calmé. */
    void settle() {
        main.removeCallbacks(tightenRun);
        main.postDelayed(tightenRun, 500);
    }

    void tighten() {
        if (!expanded || tight || params == null || !shown || blocking()) return;
        tight = true;
        winY = Math.max(expandedTop() - dp(6), 0);
        fixWindow(true);
        setOpen(open);
    }

    /**
     * Ouvert, la fenêtre couvre tout l'écran, transparente : le geste qui referme l'îlot est avalé en entier, l'app
     * derrière ne défile pas. Sauf pendant qu'on écrit (elle recouvrirait le clavier) et pour les cartes qui s'ouvrent seules.
     */
    boolean blocking() {
        return expanded && !typing && notif == null && fileNow == null;
    }

    /** Ouvert, on écoute « retour à l'accueil » (bouton ou geste) : l'îlot se referme. */
    void watchHome(boolean on) {
        if (on == (homeWatch != null)) return;
        if (!on) {
            try { ctx.unregisterReceiver(homeWatch); } catch (RuntimeException ignored) { }
            homeWatch = null;
            return;
        }
        homeWatch = new android.content.BroadcastReceiver() {
            @Override public void onReceive(Context c, android.content.Intent intent) {
                String reason = String.valueOf(intent.getStringExtra("reason"));
                if (reason.equals("homekey") || reason.equals("recentapps")) setExpanded(false);
            }
        };
        android.content.IntentFilter f = new android.content.IntentFilter(android.content.Intent.ACTION_CLOSE_SYSTEM_DIALOGS);
        if (Build.VERSION.SDK_INT >= 33) ctx.registerReceiver(homeWatch, f, Context.RECEIVER_EXPORTED);
        else ctx.registerReceiver(homeWatch, f);
    }

    /** Pleine taille (ouvert ou en cours d'ouverture) ou juste la pilule. */
    void fixWindow(boolean full) {
        if (params == null || !shown) return;
        if (notif != null) { full = true; tight = false; winY = 0; }
        if (!full) { tight = false; winY = 0; }
        params.y = winY;
        params.flags = touchFlag(params.flags, asideOn ? !under : shadeCovered);
        int edge = dp(14);
        // Fenêtre toujours centrée sur l'écran ; fermée, juste assez large pour la pilule décalée vers la caméra.
        int shift = Math.abs(pillShift());
        params.width = full ? openW() + 2 * edge
                : Math.min(pillW() + 2 * shift + 2 * edge, screenW());
        if (full && tight) {
            // Serrée : de juste au-dessus de l'îlot à juste sous lui (la liste seulement si elle est sortie).
            int content = boxHeight() + (page == 1 ? listHeight() + dp(14) : 0);
            params.height = (expandedTop() - winY) + content + dp(10);
        } else {
            params.height = full ? expandedTop() + boxHeight() + listHeight() + dp(40) + edge : WindowManager.LayoutParams.WRAP_CONTENT;
        }
        if (full && blocking()) {
            tight = false;
            winY = 0;
            params.y = 0;
            params.width = screenW();
            params.height = wm.getMaximumWindowMetrics().getBounds().height();
        }
        if (notif != null) {
            params.width = screenW();
            params.height = Math.max(collapsedTop() + notifH, expanded ? params.height : 0) + dp(48);
        }
        try {
            wm.updateViewLayout(host, params);
        } catch (RuntimeException ignored) {
        }
    }

    /** Hauteur de la pilule repliée. */
    int pillH() {
        return dp(PILL_H + Math.max(-10, Math.min(14, nudgeH)));   // 30 dp, plus le réglage, centrée sur la caméra
    }

    /**
     * Décalage horizontal de la pilule repliée : jamais vers la caméra. Elle est toujours centrée sur l'écran, comme sur le Mac et sur
     * un téléphone à caméra centrée, même quand la caméra est ailleurs (Oppo : en haut à gauche). Seul le réglage manuel la décale.
     */
    int pillShift() {
        int room = Math.max((screenW() - pillW()) / 2, 0);
        return Math.max(-room, Math.min(room, dp(nudgeX)));
    }

    /** Où commence la pilule (et l'îlot ouvert) : centrée sur la caméra, plus le réglage. */
    int collapsedTop() {
        return Math.max(Math.round((cutoutTop + cutoutBottom) / 2f - pillH() / 2f + dp(nudgeY)), 0);
    }

    /** La liste a changé de hauteur : on la redimensionne et on replace l'îlot. */
    /** La hauteur sous le lecteur : celle de la liste, et de la place pour quelques notifications quand on les lit. */
    int listHeight() { return upNext.heightPx(); }

    void queueResized() {
        if (upNext == null || queueBox == null) return;
        ViewGroup.LayoutParams lp = upNext.view.getLayoutParams();
        lp.height = listHeight();
        upNext.view.setLayoutParams(lp);
        if (expanded) { loosen(); fixWindow(true); settle(); }
        setOpen(open);
    }

    /** Où commence l'îlot ouvert : juste sous la caméra, pour ne pas laisser un grand vide au-dessus du titre. */
    int expandedTop() {
        return Math.max(collapsedTop(), cutoutBottom + dp(6));
    }

    int topPad() { return dp(SIDE); }   // en haut, la même marge que sur les côtés

    int boxHeight() {
        box.setPadding(dp(SIDE), topPad(), dp(SIDE), card != null ? card.bottomPad() : dp(SIDE));
        box.measure(View.MeasureSpec.makeMeasureSpec(openW(), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
        int own = box.getMeasuredHeight() + (morphing ? Math.round(morphDelta * morphT) : 0);      // la hauteur du morphing de la pochette
        // Un aperçu ouvert : la bulle a la hauteur de la page, ou entre deux pages pendant qu'on glisse.
        return card != null && card.active() ? card.height(own) : own;
    }

    /** Une image de l'animation : taille, coins, fondu. `t` dépasse 1 un instant (le rebond du ressort). */
    void setOpen(float t) {
        open = t;
        applyDock();
        float tc = Math.min(Math.max(t, 0), 1);
        int boxH = boxHeight(), queueH = listHeight() + dp(14);
        float q = Math.min(Math.max(pageT, 0), 1.05f);
        float content = boxH + queueH * q;
        int pillW = pillW(), openW = openW();
        float w = pillW + (openW - pillW) * Math.max(t, 0);
        float h = pillH() + (content - pillH()) * Math.max(t, 0);
        float radius = pillH() / 2f + (Math.min(dp(44), h / 2f) - pillH() / 2f) * tc;   // coins du Mac (42)
        // Replié : à la hauteur de la caméra ; déplié : en haut de l'écran.
        int collapsedTop = collapsedTop();
        float nt = notif == null ? 0 : Math.max(notifT, 0), ntc = Math.min(nt, 1);
        float top = collapsedTop + (expandedTop() - collapsedTop) * Math.min(Math.max(tc, 0), 1);
        if (nt > 0) {                                   // de ce qu'il est maintenant vers la carte
            w += (notifW() - w) * nt;
            h += (notifH - h) * nt;
            radius += (dp(32) - radius) * ntc;
            top += (collapsedTop - top) * ntc;
        }
        if (notif != null) notif.setAlpha(Math.max((ntc - 0.4f) / 0.6f, 0));
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) island.getLayoutParams();
        lp.width = Math.round(w);
        lp.height = Math.round(h);
        lp.topMargin = Math.max(Math.round(top) - winY, 0);   // déplié : juste sous la caméra
        island.setLayoutParams(lp);
        // Replié : décalé vers le trou de la caméra (et le calibrage) ; déplié ou en carte : au milieu de l'écran.
        int shift = Math.round(pillShift() * (1 - tc) * (1 - ntc));
        // Replié, la fenêtre dépasse un peu sous la pilule (invisible) : une pilule de 30 dp au bord de l'écran était dure à viser.
        host.setPadding(0, 0, 0, notif == null && !expanded && !closing ? dp(12) : 0);
        island.setTranslationX(shift);
        ((GradientDrawable) island.getBackground()).setCornerRadius(radius);
        island.invalidateOutline();
        int artSide = Math.min(dp(20), pillH() - dp(7));
        if (pillArt.getLayoutParams().height != artSide) {
            pillArt.getLayoutParams().width = pillArt.getLayoutParams().height = artSide;
            pillArt.requestLayout();
        }
        pill.setAlpha((1 - Math.min(tc * 2.2f, 1)) * (1 - Math.min(ntc * 2.5f, 1)));
        pill.setVisibility(tc > 0.45f || ntc > 0.35f ? View.INVISIBLE : View.VISIBLE);
        // Le contenu arrive en grandissant un peu, comme sur le Mac.
        float shownAlpha = Math.max((tc - 0.3f) / 0.7f, 0) * (1 - Math.min(ntc * 2.5f, 1));
        box.setAlpha(shownAlpha * (1 - drop.amount()));
        drop.alpha(shownAlpha);
        if (nt > 0 && card.away()) card.reset();
        box.setPivotX(openW / 2f);
        box.setPivotY(0);
        float grow = (0.92f + 0.08f * tc) * (1 - 0.1f * drop.amount());
        box.setScaleX(grow);
        box.setScaleY(grow);
        if (card != null) card.place();
        if (card != null) card.layout(openW, Math.round(pillH() + (boxH - pillH()) * Math.max(t, 0)), topPad(), shownAlpha * (1 - drop.amount()) * (1 - Math.min(q, 1)), grow);
        FrameLayout.LayoutParams ql = (FrameLayout.LayoutParams) queueBox.getLayoutParams();
        if (ql.topMargin != boxH) { ql.topMargin = boxH; queueBox.setLayoutParams(ql); }
        queueBox.setPadding(dp(SIDE), 0, dp(SIDE), dp(14));
        queueBox.setAlpha(shownAlpha * Math.min(q, 1));
        queueBox.setVisibility(q > 0.02f && tc > 0.4f ? View.VISIBLE : View.INVISIBLE);
    }

    // --- « À suivre » : un glissé vers le bas sous le lecteur -------------------------------------

    /** La liste « À suivre » n'existe que pour le Mac. */
    boolean pagesOn() {
        return last != null && (!last.mac || RemoteService.linked());
    }

    /** 1 : la liste sort sous le lecteur ; 0 : elle rentre. */
    void setPage(int value) {
        if (value == page || !expanded) return;
        loosen();
        page = value;
        if (value == 1 && bigCover) { bigCover = false; applyBigCover(); }      // la fenêtre ne tient pas avec la liste en plus
        if (value == 0) upNext.hideKeyboard();
        queueSpring.to(value, value == 1 ? .42f : .36f, value == 1 ? .76f : .9f, this::settle);
        if (value == 1 && last != null && last.mac) RemoteService.sendMac("queue_get", new JSONObject());
        if (value == 1 && last != null && !last.mac && SpotifyWeb.PKG.equals(last.app)) SpotifyWeb.refresh();
    }

    private boolean queueWatching;
    private final Runnable queueTick = new Runnable() {
        @Override public void run() {
            Now n = last;
            if (!queueWatching || n == null) return;
            // Spotify : la file change ailleurs (Mac, app Spotify) ; relue toutes les 8 s tant que l'îlot est ouvert, jamais fermé (quota).
            if (n.mac && "com.spotify.client".equals(n.appBundle)) RemoteService.sendMac("queue_get", new JSONObject());
            else if (!n.mac && SpotifyWeb.PKG.equals(n.app)) SpotifyWeb.refresh();
            host.postDelayed(this, 8000);
        }
    };

    void queueWatch(boolean on) {
        host.removeCallbacks(queueTick);
        queueWatching = on;
        if (on) host.postDelayed(queueTick, 8000);
    }

    /** Le clavier : la fenêtre prend le focus le temps de taper, puis le rend. */
    void setTyping(boolean on) {
        if (typing == on || params == null) return;
        typing = on;
        focus();
        if (expanded) { loosen(); fixWindow(true); settle(); setOpen(open); }
    }

    /**
     * Déplié, la fenêtre prend le focus : c'est à elle qu'Android donne alors le geste retour (qui ferme l'îlot).
     * Sans clavier tant qu'on n'écrit pas, pour ne pas fermer celui de l'app en dessous.
     */
    void focus() {
        if (params == null) return;
        int flags = params.flags & ~(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM);
        if (!expanded && !typing) flags |= WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE;
        else if (!typing) flags |= WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM;
        flags = touchFlag(flags, asideOn ? !under : shadeCovered);
        if (flags == params.flags) return;
        params.flags = flags;
        try {
            wm.updateViewLayout(host, params);
        } catch (RuntimeException ignored) {
        }
        listenBack();
    }

    void listenBack() {
        if (android.os.Build.VERSION.SDK_INT < 33 || backCallback != null) return;
        android.window.OnBackInvokedDispatcher back = host.findOnBackInvokedDispatcher();
        if (back == null) return;
        android.window.OnBackInvokedCallback callback = () -> setExpanded(false);
        back.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback);
        backCallback = callback;
    }
}
