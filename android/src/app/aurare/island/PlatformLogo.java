package app.aurare.island;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;

/**
 * Le logo d'un site ou d'une app, comme son icône officielle, le même sur le Mac (`PlatformLogo.swift`) :
 * « youtube » = carré blanc, bouton rouge, triangle blanc (dessiné) ; « applemusic » = fond blanc, note noire (image).
 */
final class PlatformLogo extends Drawable {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final String kind;
    private final Bitmap image;

    PlatformLogo(Context ctx, String kind) {
        this.kind = kind;
        image = kind.equals("applemusic") ? BitmapFactory.decodeResource(ctx.getResources(), R.drawable.logo_applemusic) : null;
        paint.setFilterBitmap(true);
    }

    @Override public void draw(Canvas c) {
        float full = Math.min(getBounds().width(), getBounds().height());
        if (full <= 0) return;
        float s = full * 0.84f;      // la marge d'une icône d'app : tous les logos paraissent de la même taille
        float x = getBounds().left + (full - s) / 2, y = getBounds().top + (full - s) / 2;
        if (image != null) {
            c.drawBitmap(image, null, new RectF(x, y, x + s, y + s), paint);
            return;
        }
        paint.setColor(kind.equals("deezer") ? 0xFF000000 : 0xFFFFFFFF);
        c.drawRoundRect(new RectF(x, y, x + s, y + s), s * 0.22f, s * 0.22f, paint);
        if (kind.equals("deezer")) {      // le cœur violet de 2023 (même dessin sur le Mac)
            paint.setColor(0xFFA335FF);
            c.drawPath(DeezerLogo.path(new RectF(x + s * 0.19f, y + s * 0.19f, x + s * 0.81f, y + s * 0.81f)), paint);
            return;
        }
        paint.setColor(0xFFFF0000);
        c.drawRoundRect(new RectF(x + s * 0.13f, y + s * 0.24f, x + s * 0.87f, y + s * 0.76f), s * 0.14f, s * 0.14f, paint);
        Path p = new Path();
        p.moveTo(x + s * 0.42f, y + s * 0.34f);
        p.lineTo(x + s * 0.42f, y + s * 0.66f);
        p.lineTo(x + s * 0.68f, y + s * 0.50f);
        p.close();
        paint.setColor(0xFFFFFFFF);
        c.drawPath(p, paint);
    }

    /** Un navigateur du Mac : son logo ne dit rien de ce qui joue. */
    static boolean isBrowser(String bundle) {
        return bundle != null && (bundle.equals("company.thebrowser.dia") || bundle.equals("com.google.Chrome") || bundle.equals("com.apple.Safari")
                || bundle.equals("org.mozilla.firefox") || bundle.equals("com.brave.Browser") || bundle.equals("com.microsoft.edgemac")
                || bundle.equals("company.thebrowser.Browser") || bundle.equals("com.operasoftware.Opera"));
    }

    @Override public int getIntrinsicWidth() { return 64; }
    @Override public int getIntrinsicHeight() { return 64; }
    @Override public void setAlpha(int alpha) { paint.setAlpha(alpha); }
    @Override public void setColorFilter(ColorFilter filter) { paint.setColorFilter(filter); }
    @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
}
