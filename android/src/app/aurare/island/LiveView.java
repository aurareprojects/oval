package app.aurare.island;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffColorFilter;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;
import android.view.View;

/** Ce qui se passe sur le téléphone, dans la pilule repliée : l'icône à gauche de la caméra, le compteur ou le mot à droite. */
final class LiveView extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float d;
    private Live.Item item;
    private Drawable icon;

    LiveView(Context context) {
        super(context);
        d = context.getResources().getDisplayMetrics().density;
        paint.setTypeface(Type.of(context, 600));
        paint.setFontFeatureSettings("tnum");
    }

    private android.animation.ValueAnimator enter;

    /** Ce qui entre dans la pilule arrive en fondu, d'abord flou : le même geste partout (micro, écouteurs, torche, charge…). */
    private void blurIn() {
        if (enter != null) enter.cancel();
        enter = android.animation.ValueAnimator.ofFloat(0, 1);
        enter.setDuration(320);
        enter.setInterpolator(new android.view.animation.DecelerateInterpolator());
        enter.addUpdateListener(a -> {
            float f = (Float) a.getAnimatedValue();
            setAlpha(f);
            if (android.os.Build.VERSION.SDK_INT >= 31)
                setRenderEffect(f >= 1 ? null : android.graphics.RenderEffect.createBlurEffect(Math.max(0.01f, 8 * d * (1 - f)), Math.max(0.01f, 8 * d * (1 - f)), android.graphics.Shader.TileMode.CLAMP));
        });
        enter.addListener(new android.animation.AnimatorListenerAdapter() {
            @Override public void onAnimationEnd(android.animation.Animator animation) {
                setAlpha(1);
                if (android.os.Build.VERSION.SDK_INT >= 31) setRenderEffect(null);
            }
        });
        enter.start();
    }

    void set(Live.Item next) {
        boolean changed = next != null && (item == null || !item.icon.equals(next.icon) || item.kind != next.kind);
        item = next;
        icon = null;
        // Un trajet : la vraie flèche de la manœuvre (tourner à droite…), que Maps dessine dans sa notification.
        android.graphics.drawable.Icon maneuver = next != null && next.kind == LiveRules.Kind.NAVIGATION && next.note != null ? next.note.getLargeIcon() : null;
        Drawable arrow = maneuver == null ? null : maneuver.loadDrawable(getContext());
        if (arrow != null) icon = arrow.mutate();
        else if (next != null && !next.icon.isEmpty()) {
            int id = getResources().getIdentifier(next.icon, "drawable", getContext().getPackageName());
            if (id != 0) {
                icon = getContext().getDrawable(id).mutate();
                icon.setColorFilter(new PorterDuffColorFilter(next.color, PorterDuff.Mode.SRC_IN));
            }
        }
        setVisibility(next == null ? INVISIBLE : VISIBLE);
        if (changed && isShown()) blurIn();
        invalidate();
    }

    @Override protected void onDraw(Canvas c) {
        if (item == null) return;
        float cy = getHeight() / 2f;
        if (item.spin) {
            float r = Math.min(7 * d, getHeight() * 0.26f), cx = getWidth() - 12 * d - r;
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(2 * d);
            paint.setStrokeCap(Paint.Cap.ROUND);
            paint.setColor(item.color);
            float a = (android.os.SystemClock.uptimeMillis() % 900) * 0.4f;
            c.drawArc(cx - r, cy - r, cx + r, cy + r, a, 270, false, paint);
            paint.setStyle(Paint.Style.FILL);
            if (isShown()) postInvalidateOnAnimation();
            return;
        }
        if (icon != null) {
            float h = Math.min(17 * d, getHeight() * 0.58f), w = h * icon.getIntrinsicWidth() / icon.getIntrinsicHeight();
            if (w > 24 * d) { h *= 24 * d / w; w = 24 * d; }
            icon.setBounds(Math.round(10 * d), Math.round(cy - h / 2), Math.round(10 * d + w), Math.round(cy + h / 2));
            icon.draw(c);
            if (item.slash) {          // une barre en biais : « débranché », sans un mot de plus
                float x0 = 10 * d - 1 * d, x1 = 10 * d + w + 1 * d, y0 = cy - h / 2 - 1 * d, y1 = cy + h / 2 + 1 * d;
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeCap(Paint.Cap.ROUND);
                paint.setStrokeWidth(3.4f * d);
                paint.setColor(0xFF000000);
                c.drawLine(x0, y0, x1, y1, paint);
                paint.setStrokeWidth(1.8f * d);
                paint.setColor(item.color);
                c.drawLine(x0, y0, x1, y1, paint);
                paint.setStyle(Paint.Style.FILL);
            }
        }
        paint.setTextAlign(Paint.Align.RIGHT);
        paint.setTextSize(Math.min(12.5f * d, getHeight() * 0.45f));
        paint.setColor(item.color);
        c.drawText(item.label(), getWidth() - 11 * d, cy - (paint.ascent() + paint.descent()) / 2, paint);
        // Un compteur : une image par seconde, au moment où le chiffre change.
        if (item.when != 0 && isShown()) postInvalidateDelayed(item.nextTick());
    }
}
