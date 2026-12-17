package app.aurare.island;

import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.SweepGradient;
import android.graphics.drawable.Drawable;
import android.os.SystemClock;

/**
 * Le contour de la drop zone : un trait clair avec deux reflets qui en font le tour, et leur halo. Il ne se redessine
 * que tant que la zone est à l'écran (Android ne dessine pas une vue cachée).
 */
final class Shine extends Drawable {
    private final float d;
    private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG), line = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Matrix turn = new Matrix();
    private final RectF box = new RectF();
    private SweepGradient light;

    Shine(float density) {
        d = density;
        line.setStyle(Paint.Style.STROKE);
        fill.setColor(0x12FFFFFF);
    }

    @Override protected void onBoundsChange(android.graphics.Rect b) {
        int lo = 0x2EFFFFFF, hi = 0xFFFFFFFF, soft = 0xFFCFC4FF;
        light = new SweepGradient(b.exactCenterX(), b.exactCenterY(),
                new int[]{lo, lo, hi, lo, lo, soft, lo}, new float[]{0, .1f, .25f, .42f, .6f, .75f, .92f});
    }

    @Override public void draw(Canvas c) {
        if (light == null) return;
        float r = 30 * d;
        box.set(getBounds());
        box.inset(d, d);
        c.drawRoundRect(box, r, r, fill);
        turn.setRotate(SystemClock.uptimeMillis() % 3600 / 10f, box.centerX(), box.centerY());
        light.setLocalMatrix(turn);
        line.setShader(light);
        // Le halo : le même trait, de plus en plus large et léger.
        float[] widths = {13, 9, 6, 3.5f, 1.5f};
        int[] alphas = {10, 16, 26, 50, 255};
        for (int i = 0; i < widths.length; i++) {
            line.setStrokeWidth(widths[i] * d);
            line.setAlpha(alphas[i]);
            c.drawRoundRect(box, r, r, line);
        }
        invalidateSelf();
    }

    @Override public void setAlpha(int alpha) { }
    @Override public void setColorFilter(ColorFilter filter) { }
    @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
}
