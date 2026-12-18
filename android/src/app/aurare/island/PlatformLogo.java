package app.aurare.island;

import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;

/** Le logo d'un site connu, dessiné (rien à télécharger) : un carré arrondi à ses couleurs. Le même dessin sur le Mac (`PlatformLogo.swift`). */
final class PlatformLogo extends Drawable {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

    PlatformLogo(String kind) { }     // un seul site pour l'instant : « youtube »

    @Override public void draw(Canvas c) {
        float full = Math.min(getBounds().width(), getBounds().height());
        if (full <= 0) return;
        float s = full * 0.84f;      // la marge d'une icône d'app : tous les logos paraissent de la même taille
        float x = getBounds().left + (full - s) / 2, y = getBounds().top + (full - s) / 2;
        paint.setColor(0xFFFF0033);
        c.drawRoundRect(new RectF(x, y, x + s, y + s), s * 0.28f, s * 0.28f, paint);
        Path p = new Path();
        p.moveTo(x + s * 0.40f, y + s * 0.30f);
        p.lineTo(x + s * 0.40f, y + s * 0.70f);
        p.lineTo(x + s * 0.72f, y + s * 0.50f);
        p.close();
        paint.setColor(0xFFFFFFFF);
        c.drawPath(p, paint);
    }

    @Override public int getIntrinsicWidth() { return 64; }
    @Override public int getIntrinsicHeight() { return 64; }
    @Override public void setAlpha(int alpha) { paint.setAlpha(alpha); }
    @Override public void setColorFilter(ColorFilter filter) { paint.setColorFilter(filter); }
    @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
}
