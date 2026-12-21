package app.aurare.island;

import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.view.View;
import android.widget.FrameLayout;

/**
 * Les barres qui dansent (décoratif) : 5 barres de 2,5 dp, comme sur le Mac. Chaque barre est une vue
 * dont l'échelle est animée par le système (sur le processeur graphique, sans que l'appli ne redessine
 * rien) : c'est le « Core Animation » d'Android, et ça reste fluide.
 */
final class BarsView extends FrameLayout {
    private final float density;
    private int dp(float v) { return Math.round(v * density); }

    private final View[] bars = new View[5];
    private final float[] from = new float[5];
    private android.animation.ValueAnimator frames;
    private long since;
    private boolean running;

    BarsView(Context c) {
        super(c);
        density = c.getResources().getDisplayMetrics().density;
        setClipChildren(false);
        for (int i = 0; i < 5; i++) {
            View b = new View(c);
            GradientDrawable d = new GradientDrawable();
            d.setCornerRadius(dp(1.25f));
            d.setColor(Color.WHITE);
            b.setBackground(d);
            b.setPivotY(dp(7));
            b.setScaleY(0.2f);
            b.setLayerType(View.LAYER_TYPE_HARDWARE, null);
            FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(dp(2.5f), dp(14));
            lp.leftMargin = Math.round(dp(1.25f) + i * dp(4.5f));
            addView(b, lp);
            bars[i] = b;
        }
    }

    void setLook(int[] colors) {
        for (int i = 0; i < 5; i++)
            ((GradientDrawable) bars[i].getBackground()).setColor(mix(colors[0], colors[colors.length - 1], i / 4f));
    }

    /**
     * Play ou pause : on part de la hauteur qu'on voit, et on rejoint la danse (ou le repos) en fondu.
     * Le même mouvement que sur le Mac (IslandView.swift) et dans la pilule de l'appli (remote.js).
     */
    void run(boolean on) {
        if (on == running) return;
        running = on;
        for (int i = 0; i < 5; i++) from[i] = bars[i].getScaleY();
        since = android.os.SystemClock.uptimeMillis();
        if (frames == null) {
            frames = android.animation.ValueAnimator.ofFloat(0, 1);
            frames.setDuration(1000);
            frames.setRepeatCount(android.animation.ValueAnimator.INFINITE);
            frames.addUpdateListener(a -> frame());
            frames.start();
        }
    }

    private long drawn;

    private void frame() {
        long tick = android.os.SystemClock.uptimeMillis();
        if (tick - drawn < 30) return;      // 30 images par seconde suffisent pour cinq barres : moitié moins de travail pour l'écran
        drawn = tick;
        float p = Math.min(1f, (android.os.SystemClock.uptimeMillis() - since) / (Tokens.BARS_FADE * 1000));
        float mix = smooth(p);
        long clock = System.currentTimeMillis();      // calée sur l'heure : les deux appareils dansent ensemble
        for (int i = 0; i < 5; i++) {
            float to = .2f;
            if (running) {
                long d = 320 + ((i * 3) % 5) * 70;
                float x = (clock % (2 * d)) / (float) d;
                to = .25f + .75f * smooth(x < 1 ? x : 2 - x);
            }
            bars[i].setScaleY(from[i] + (to - from[i]) * mix);
        }
        if (!running && p >= 1) stopFrames();         // au repos, plus rien ne tourne
    }

    private static float smooth(float x) { return x * x * (3 - 2 * x); }

    private void stopFrames() {
        if (frames != null) frames.cancel();
        frames = null;
    }

    @Override protected void onDetachedFromWindow() {
        stopFrames();
        running = false;
        for (View b : bars) b.setScaleY(.2f);
        super.onDetachedFromWindow();
    }

    static int mix(int a, int b, float f) {
        return Color.rgb((int) (Color.red(a) + (Color.red(b) - Color.red(a)) * f),
                (int) (Color.green(a) + (Color.green(b) - Color.green(a)) * f),
                (int) (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * f));
    }
}
