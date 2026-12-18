package app.aurare.island;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Shader;
import android.os.SystemClock;
import android.view.View;

/** Une ligne fantôme pendant la recherche : pochette et deux traits gris, avec un reflet qui passe. */
final class SearchSkeleton extends View {
    private static final float[] TITLE = {150, 118, 134}, ARTIST = {92, 76, 104};
    private final int index;
    private final float k = getResources().getDisplayMetrics().density;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

    SearchSkeleton(Context ctx, int index) {
        super(ctx);
        this.index = index;
    }

    @Override protected void onDraw(Canvas c) {
        float w = Math.max(getWidth(), 1);
        float phase = (SystemClock.uptimeMillis() % 1300) / 1300f;
        float x = w * (phase * 1.6f - 0.6f);
        paint.setShader(new LinearGradient(x, 0, x + w * 0.6f, 0,
                new int[]{0x17FFFFFF, 0x30FFFFFF, 0x17FFFFFF}, null, Shader.TileMode.CLAMP));
        float pad = 8 * k;       // la même marge noire que les vraies lignes (sinon le fantôme débordait à gauche)
        float cover = Tokens.COVER * k, mid = getHeight() / 2f, r = Tokens.COVER_RADIUS * k;
        c.drawRoundRect(pad, mid - cover / 2, pad + cover, mid + cover / 2, r, r, paint);
        float left = pad + cover + Tokens.ROW_GAP * k;
        c.drawRoundRect(left, mid - 11 * k, left + TITLE[index] * k, mid - 2 * k, 5 * k, 5 * k, paint);
        c.drawRoundRect(left, mid + 4 * k, left + ARTIST[index] * k, mid + 11 * k, 4 * k, 4 * k, paint);
        if (isShown()) postInvalidateOnAnimation();
    }
}
