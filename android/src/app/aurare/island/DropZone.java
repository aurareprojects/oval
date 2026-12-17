package app.aurare.island;

import android.animation.ValueAnimator;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.RenderEffect;
import android.graphics.Shader;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.animation.DecelerateInterpolator;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * « Envoyer au Mac », à la place exacte du lecteur : secoué, le lecteur se défait en fondu (flou, un peu plus petit)
 * et la zone se pose là où il était. Un « + », puis Galerie ou Fichiers.
 */
final class DropZone {
    private final Context ctx;
    private final View player;
    private final float density;
    private final FrameLayout view;
    private final LinearLayout choices;
    private final TextView plus;
    private float t, shown = 1;
    private boolean on;
    private ValueAnimator anim;
    private Runnable close = () -> { };

    DropZone(Context context, FrameLayout island, View player) {
        ctx = context;
        this.player = player;
        density = context.getResources().getDisplayMetrics().density;
        view = new FrameLayout(context);
        view.setVisibility(View.INVISIBLE);
        LinearLayout zone = new LinearLayout(context);
        zone.setOrientation(LinearLayout.VERTICAL);
        zone.setGravity(Gravity.CENTER);
        zone.setBackground(new Shine(density));
        plus = text(38, Color.WHITE, "+", 300);
        plus.setIncludeFontPadding(false);
        zone.addView(plus);
        zone.addView(text(13, 0x99FFFFFF, Tr.t("Envoyer au Mac"), 500));
        choices = new LinearLayout(context);
        choices.setVisibility(View.GONE);
        choices.addView(choice(Tr.t("Galerie"), true), new LinearLayout.LayoutParams(0, dp(40), 1));
        LinearLayout.LayoutParams second = new LinearLayout.LayoutParams(0, dp(40), 1);
        second.leftMargin = dp(8);
        choices.addView(choice(Tr.t("Fichiers"), false), second);
        LinearLayout.LayoutParams cl = new LinearLayout.LayoutParams(-1, -2);
        cl.topMargin = dp(10);
        cl.leftMargin = cl.rightMargin = dp(14);
        zone.addView(choices, cl);
        zone.setOnClickListener(v -> {
            boolean open = choices.getVisibility() != View.VISIBLE;
            choices.setVisibility(open ? View.VISIBLE : View.GONE);
            plus.animate().rotation(open ? 45 : 0).setDuration(300).start();
        });
        view.addView(zone, new FrameLayout.LayoutParams(-1, -1));
        island.addView(view, new FrameLayout.LayoutParams(0, 0, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
    }

    private int dp(float v) { return Math.round(v * density); }

    private GradientDrawable round(int color, float radius) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(color);
        d.setCornerRadius(dp(radius));
        return d;
    }

    private TextView text(float sp, int color, String value, int weight) {
        TextView label = new TextView(ctx);
        label.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        label.setTextColor(color);
        label.setTypeface(Type.of(ctx, weight));
        label.setGravity(Gravity.CENTER);
        label.setText(value);
        return label;
    }

    private TextView choice(String label, boolean gallery) {
        TextView b = text(14, Color.WHITE, label, 500);
        b.setBackground(round(0x26FFFFFF, 99));
        b.setOnClickListener(v -> {
            try {
                ctx.startActivity(new Intent(ctx, SendActivity.class).putExtra("gallery", gallery).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            } catch (RuntimeException ignored) {
            }
            close.run();
        });
        return b;
    }

    boolean on() { return on && !leaving; }

    private boolean leaving;

    /** Secoué une seconde fois : le même chemin à l'envers, le lecteur revient. */
    void hide() {
        if (!on || leaving) return;
        leaving = true;
        if (anim != null) anim.cancel();
        anim = ValueAnimator.ofFloat(t, 0);
        anim.setDuration(380);
        anim.setInterpolator(new DecelerateInterpolator(1.6f));
        anim.addUpdateListener(a -> {
            set((Float) a.getAnimatedValue());
            if ((Float) a.getAnimatedValue() <= 0) reset();
        });
        anim.start();
    }

    /** 0 : le lecteur est là ; 1 : la zone a pris sa place. */
    float amount() { return t; }

    void show(int width, int height, int top, int side, Runnable whenDone) {
        close = whenDone;
        if (on && !leaving) return;
        if (anim != null) anim.cancel();
        on = true;
        leaving = false;
        view.setPadding(side - dp(4), top - dp(4), side - dp(4), side - dp(4));
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) view.getLayoutParams();
        lp.width = width;
        lp.height = height;
        view.setLayoutParams(lp);
        view.setVisibility(View.VISIBLE);
        player.setPivotY(height / 2f);
        anim = ValueAnimator.ofFloat(t, 1);
        anim.setDuration(460);
        anim.setInterpolator(new DecelerateInterpolator(1.6f));
        anim.addUpdateListener(a -> set((Float) a.getAnimatedValue()));
        anim.start();
    }

    void alpha(float island) {
        shown = island;
        view.setAlpha(shown * arrived());
    }

    // La zone arrive une fois le lecteur à moitié défait, pour qu'on ne lise pas les deux l'un sur l'autre.
    private float arrived() { return Math.max((t - .35f) / .65f, 0); }

    private void set(float value) {
        t = value;
        float gone = Math.min(t / .6f, 1), s = 1 - .1f * t;
        player.setAlpha(shown * (1 - gone));
        player.setScaleX(s);
        player.setScaleY(s);
        if (Build.VERSION.SDK_INT >= 31)
            player.setRenderEffect(t <= 0 || gone >= 1 ? null : RenderEffect.createBlurEffect(dp(14) * gone, dp(14) * gone, Shader.TileMode.DECAL));
        player.setVisibility(gone >= 1 ? View.INVISIBLE : View.VISIBLE);
        float in = arrived();
        view.setAlpha(shown * in);
        view.setScaleX(1.08f - .08f * in);
        view.setScaleY(1.08f - .08f * in);
    }

    /** L'îlot s'est refermé : tout revient à sa place. */
    void reset() {
        if (!on) return;
        on = false;
        leaving = false;
        if (anim != null) anim.cancel();
        t = 0;
        view.setVisibility(View.INVISIBLE);
        choices.setVisibility(View.GONE);
        plus.setRotation(0);
        if (Build.VERSION.SDK_INT >= 31) player.setRenderEffect(null);
        player.setPivotY(0);
    }
}
