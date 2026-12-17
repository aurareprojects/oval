package app.aurare.island;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Shader;
import android.os.SystemClock;
import android.view.View;

/** Un mix ou un album se prépare : à la place du titre et de l'artiste, deux barres où coule une lumière irisée (comme sur le Mac). */
final class LaunchShimmer extends View {
    private static final int[] COLORS = {0xFFDCC3F6, 0xFFC7CDF8, 0xFFC2E9F0, 0xFFD3F1C8, 0xFFF1EDBF, 0xFFF7D9BD, 0xFFDCC3F6};
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG), light = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float density = getResources().getDisplayMetrics().density;

    LaunchShimmer(Context context) {
        super(context);
        setAlpha(0);
        setVisibility(INVISIBLE);
    }

    @Override protected void onDraw(Canvas c) {
        float w = getWidth(), h = getHeight();
        if (w <= 0 || h <= 0) return;
        long t = SystemClock.uptimeMillis();
        float phase = t % 2400 / 2400f, glint = t % 1500 / 1500f;
        paint.setShader(new LinearGradient(-w * phase, 0, w - w * phase, 0, COLORS, null, Shader.TileMode.REPEAT));
        paint.setAlpha((int) (255 * (0.55 + 0.15 * Math.sin(t / 385.0))));
        float x = w * (glint * 1.8f - 0.5f);
        light.setShader(new LinearGradient(x, 0, x + w * 0.4f, 0, new int[]{0x00FFFFFF, 0xD9FFFFFF, 0x00FFFFFF}, null, Shader.TileMode.CLAMP));
        float a = 12 * density, b = 10 * density, gap = 8 * density, top = (h - a - b - gap) / 2;
        for (Paint p : new Paint[]{paint, light}) {
            c.drawRoundRect(0, top, w * 0.78f, top + a, a / 2, a / 2, p);
            c.drawRoundRect(0, top + a + gap, w * 0.5f, top + a + gap + b, b / 2, b / 2, p);
        }
        if (getVisibility() == VISIBLE) postInvalidateOnAnimation();
    }
}
