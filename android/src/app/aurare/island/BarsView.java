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
    private final android.animation.ObjectAnimator[] waves = new android.animation.ObjectAnimator[5];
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

    void run(boolean on) {
        if (on == running) return;
        running = on;
        for (int i = 0; i < 5; i++) {
            if (waves[i] != null) { waves[i].cancel(); waves[i] = null; }
            if (!on) { bars[i].setScaleY(0.2f); continue; }
            android.animation.ObjectAnimator a = android.animation.ObjectAnimator.ofFloat(bars[i], View.SCALE_Y, 0.25f, 1f);
            a.setDuration(320 + ((i * 3) % 5) * 70);
            a.setRepeatCount(android.animation.ValueAnimator.INFINITE);
            a.setRepeatMode(android.animation.ValueAnimator.REVERSE);
            a.setInterpolator(new android.view.animation.AccelerateDecelerateInterpolator());
            a.start();
            // Calée sur l'heure, comme sur le Mac : les deux dansent au même moment sans rien s'envoyer.
            a.setCurrentPlayTime(System.currentTimeMillis() % (2 * a.getDuration()));
            waves[i] = a;
        }
    }

    @Override protected void onDetachedFromWindow() { run(false); super.onDetachedFromWindow(); }

    static int mix(int a, int b, float f) {
        return Color.rgb((int) (Color.red(a) + (Color.red(b) - Color.red(a)) * f),
                (int) (Color.green(a) + (Color.green(b) - Color.green(a)) * f),
                (int) (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * f));
    }
}
