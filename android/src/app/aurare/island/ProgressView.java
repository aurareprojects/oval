package app.aurare.island;

import android.content.Context;
import android.graphics.*;
import android.view.MotionEvent;
import android.view.View;

/** La barre de progression : 6 dp, fond blanc à 18 %, remplissage de la couleur choisie. */
final class ProgressView extends View {
    private final float density;
    private int dp(float v) { return Math.round(v * density); }

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float fraction;
    private int[] colors = {Color.WHITE};
    boolean dragging;
    Seek onSeek = (f, d) -> { };

    ProgressView(Context c) { super(c); density = c.getResources().getDisplayMetrics().density; }

    void setLook(int[] c) { colors = c; invalidate(); }
    void setFraction(float f) { fraction = Math.min(Math.max(f, 0), 1); invalidate(); }

    @Override protected void onDraw(Canvas canvas) {
        float top = (getHeight() - dp(6)) / 2f, r = dp(3);
        paint.setShader(null);
        paint.setColor(0x2EFFFFFF);
        canvas.drawRoundRect(0, top, getWidth(), top + dp(6), r, r, paint);
        float w = getWidth() * fraction;
        if (w <= 0) return;
        paint.setShader(colors.length > 1 ? new LinearGradient(0, 0, w, 0, colors[0], colors[colors.length - 1], Shader.TileMode.CLAMP) : null);
        paint.setColor(colors[0]);
        canvas.drawRoundRect(0, top, w, top + dp(6), r, r, paint);
    }

    @Override public boolean onTouchEvent(MotionEvent e) {
        float f = Math.min(Math.max(e.getX() / getWidth(), 0), 1);
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
            case MotionEvent.ACTION_MOVE:
                dragging = true;
                getParent().requestDisallowInterceptTouchEvent(true);
                setFraction(f);
                onSeek.to(f, false);
                return true;
            case MotionEvent.ACTION_UP:
                dragging = false;
                onSeek.to(f, true);
                return true;
            case MotionEvent.ACTION_CANCEL:
                dragging = false;
                return true;
            default:
                return super.onTouchEvent(e);
        }
    }
}
