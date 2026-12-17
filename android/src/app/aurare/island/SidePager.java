package app.aurare.island;

import android.animation.ValueAnimator;
import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.animation.DecelerateInterpolator;
import android.widget.FrameLayout;

/**
 * Les deux côtés du lecteur, dans la même bulle : le lecteur glisse sous le doigt, les notifications arrivent de la
 * gauche (comme sur le Mac) et l'agenda de la droite, à sa place. L'îlot ne change pas de taille.
 */
final class SidePager {
    private final View player;
    private final FrameLayout left, right;
    private final float density;
    private int width, at;                 // at : -1 agenda, 0 lecteur, 1 notifications (le sens du décalage)
    private float x, base, alpha;
    private ValueAnimator anim;

    SidePager(Context ctx, FrameLayout island, View player, View notifs, View agenda) {
        this.player = player;
        density = ctx.getResources().getDisplayMetrics().density;
        left = page(ctx, island, notifs, Tokens.FIELD_GAP + 16);
        right = page(ctx, island, agenda, 0);
    }

    private FrameLayout page(Context ctx, FrameLayout island, View content, float side) {
        FrameLayout page = new FrameLayout(ctx);
        page.addView(content, new FrameLayout.LayoutParams(-1, -1));
        content.setVisibility(View.VISIBLE);
        page.setTag(Math.round(side * density));
        page.setVisibility(View.INVISIBLE);
        island.addView(page, new FrameLayout.LayoutParams(0, 0, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        return page;
    }

    boolean away() { return at != 0 || x != 0; }

    void begin(int w, int h, int top) {
        if (anim != null) anim.cancel();
        width = w;
        base = x;
        for (FrameLayout page : new FrameLayout[]{left, right}) {
            int side = (Integer) page.getTag();
            page.setPadding(side, top, side, Math.round(14 * density));
            ViewGroup.LayoutParams lp = page.getLayoutParams();
            lp.width = w;
            lp.height = h;
            page.setLayoutParams(lp);
        }
    }

    void drag(float dx) {
        float lo = at == 1 ? 0 : -width, hi = at == -1 ? 0 : width;
        set(Math.max(lo, Math.min(hi, base + dx)));
    }

    void release(float dx) {
        if (Math.abs(dx) > Math.min(width * .25f, 56 * density)) at = Math.max(-1, Math.min(1, at + (dx > 0 ? 1 : -1)));
        if (anim != null) anim.cancel();
        anim = ValueAnimator.ofFloat(x, at * width);
        anim.setDuration(340);
        anim.setInterpolator(new DecelerateInterpolator(1.8f));
        anim.addUpdateListener(a -> set((Float) a.getAnimatedValue()));
        anim.start();
    }

    /** Retour au lecteur, sans animation : l'îlot s'est refermé, ou une notification arrive. */
    void reset() {
        if (anim != null) anim.cancel();
        at = 0;
        set(0);
    }

    void alpha(float a) {
        alpha = a;
        left.setAlpha(a);
        right.setAlpha(a);
    }

    private void set(float value) {
        x = value;
        player.setTranslationX(x);
        left.setTranslationX(x - width);
        right.setTranslationX(x + width);
        left.setVisibility(x > .5f ? View.VISIBLE : View.INVISIBLE);
        right.setVisibility(x < -.5f ? View.VISIBLE : View.INVISIBLE);
        left.setAlpha(alpha);
        right.setAlpha(alpha);
    }
}
