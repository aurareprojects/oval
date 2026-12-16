package app.aurare.island;

import android.animation.ValueAnimator;
import android.graphics.RenderEffect;
import android.graphics.Shader;
import android.os.Build;
import android.view.View;
import android.view.animation.AccelerateInterpolator;
import android.view.animation.OvershootInterpolator;

/**
 * Le changement de titre : la pochette bascule sur elle-même avec un coup de flou, les barres
 * s'écrasent puis se rouvrent dans la nouvelle couleur. Même dessin que sur le Mac (TrackSwap.swift).
 */
final class CoverSwap {
    private final View[] covers, waves;
    private ValueAnimator running;
    private String key;
    /** Vrai pendant la première moitié : l'ancienne pochette et l'ancienne couleur restent à l'écran. */
    boolean holding;

    CoverSwap(View[] covers, View[] waves) {
        this.covers = covers;
        this.waves = waves;
    }

    /** À appeler à chaque dessin ; `redraw` pose la nouvelle pochette, au milieu du mouvement. */
    void update(String next, Runnable redraw) {
        if (next.equals(key)) return;
        boolean first = key == null;
        key = next;
        if (first) return;
        if (running != null) { running.removeAllListeners(); running.cancel(); }
        holding = true;
        running = ValueAnimator.ofFloat(0, 1);
        running.setDuration(170);
        running.setInterpolator(new AccelerateInterpolator());
        running.addUpdateListener(a -> {
            float t = (float) a.getAnimatedValue();
            for (View v : covers) { v.setRotationY(90 * t); blur(v, 6 * t); }
            for (View v : waves) v.setScaleY(1 - .88f * t);
        });
        running.addListener(new android.animation.AnimatorListenerAdapter() {
            @Override public void onAnimationEnd(android.animation.Animator animation) {
                holding = false;
                redraw.run();
                open();
            }
        });
        running.start();
        // Filet : si Android ne joue pas l'animation (écran éteint…), la nouvelle pochette se pose quand même.
        View any = covers[0];
        ValueAnimator mine = running;
        any.postDelayed(() -> {
            if (running != mine || !holding) return;
            running.removeAllListeners();
            running.cancel();
            holding = false;
            for (View v : covers) { v.setRotationY(0); blur(v, 0); }
            for (View v : waves) v.setScaleY(1);
            redraw.run();
        }, 600);
    }

    private void open() {
        running = ValueAnimator.ofFloat(0, 1);
        running.setDuration(420);
        running.setInterpolator(new OvershootInterpolator(1.4f));
        running.addUpdateListener(a -> {
            float t = (float) a.getAnimatedValue();
            for (View v : covers) { v.setRotationY(-90 * (1 - t)); blur(v, 6 * Math.max(1 - t, 0)); }
            for (View v : waves) v.setScaleY(.12f + .88f * t);
        });
        running.start();
    }

    private static void blur(View v, float dp) {
        if (Build.VERSION.SDK_INT < 31) return;
        float px = dp * v.getResources().getDisplayMetrics().density;
        v.setRenderEffect(px < .5f ? null : RenderEffect.createBlurEffect(px, px, Shader.TileMode.CLAMP));
    }
}
