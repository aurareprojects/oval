package app.aurare.island;

import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.drawable.Drawable;

/** Les trois dessins du choix d'appareil, au trait, sur une grille de 24 : ordinateur et téléphone, ordinateur, téléphone. */
final class DeviceGlyph extends Drawable {
    static final int BOTH = 0, MAC = 1, PHONE = 2;
    private final int kind;
    private final float density;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

    DeviceGlyph(int kind, float density) {
        this.kind = kind;
        this.density = density;
        paint.setColor(0xFFFFFFFF);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeCap(Paint.Cap.ROUND);
        paint.setStrokeJoin(Paint.Join.ROUND);
    }

    @Override public void draw(Canvas c) {
        Rect b = getBounds();
        float size = (kind == BOTH ? 20 : 18) * density, k = size / 24f;
        c.save();
        c.translate(b.exactCenterX() - size / 2, b.exactCenterY() - size / 2);
        c.scale(k, k);
        paint.setStrokeWidth(1.8f);
        Path p = new Path();
        if (kind == BOTH) {
            p.moveTo(12, 17); p.lineTo(4, 17); p.lineTo(4, 5); p.lineTo(18, 5); p.lineTo(18, 8);
            p.moveTo(2, 20); p.lineTo(12, 20);
            p.addRoundRect(15, 10, 21.5f, 21, 1.8f, 1.8f, Path.Direction.CW);
        } else if (kind == MAC) {
            p.addRoundRect(4, 5, 20, 16, 2, 2, Path.Direction.CW);
            p.moveTo(2, 19.5f); p.lineTo(22, 19.5f);
        } else {
            p.addRoundRect(6.5f, 2.5f, 17.5f, 21.5f, 2.8f, 2.8f, Path.Direction.CW);
            p.moveTo(10.5f, 18.5f); p.lineTo(13.5f, 18.5f);
        }
        c.drawPath(p, paint);
        c.restore();
    }

    @Override public void setAlpha(int alpha) { paint.setAlpha(alpha); }
    @Override public void setColorFilter(ColorFilter filter) { paint.setColorFilter(filter); }
    @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
}
