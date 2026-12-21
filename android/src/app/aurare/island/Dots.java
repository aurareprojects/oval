package app.aurare.island;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.View;


/** Les petites pilules : la page où on est est allongée, et s'étire avec le doigt. Les notifications : une cloche. */
final class Dots extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final android.graphics.Path path = new android.graphics.Path();
    private final float d;
    private boolean[] bell = new boolean[0];
    private float pos;

    Dots(Context c) {
        super(c);
        d = c.getResources().getDisplayMetrics().density;
    }

    void set(boolean[] b, float p) { bell = b; pos = p; invalidate(); }

    private float widthOf(int i, float near) { return bell[i] ? (9 + 3 * near) * d : (6 + 12 * near) * d; }

    @Override protected void onDraw(Canvas c) {
        float gap = 6 * d, total = (bell.length - 1) * gap;
        for (int i = 0; i < bell.length; i++) total += widthOf(i, Math.max(0, 1 - Math.abs(i - pos)));
        float x = (getWidth() - total) / 2f, mid = getHeight() / 2f;
        for (int i = 0; i < bell.length; i++) {
            float near = Math.max(0, 1 - Math.abs(i - pos)), w = widthOf(i, near);
            paint.setColor(Color.argb(Math.round(64 + 166 * near), 255, 255, 255));
            if (bell[i]) {
                float s = w, top = mid - s / 2f;
                path.reset();
                path.moveTo(x + .08f * s, top + .78f * s);
                path.quadTo(x + .22f * s, top + .70f * s, x + .22f * s, top + .42f * s);
                path.cubicTo(x + .22f * s, top + .10f * s, x + .78f * s, top + .10f * s, x + .78f * s, top + .42f * s);
                path.quadTo(x + .78f * s, top + .70f * s, x + .92f * s, top + .78f * s);
                path.close();
                c.drawPath(path, paint);
                c.drawCircle(x + .5f * s, top + .9f * s, .09f * s, paint);
            } else c.drawRoundRect(new RectF(x, mid - 3 * d, x + w, mid + 3 * d), 3 * d, 3 * d, paint);
            x += w + gap;
        }
    }
}
