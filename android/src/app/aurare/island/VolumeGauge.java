package app.aurare.island;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.view.View;

/** Le volume dans la pilule repliée, comme sur le Mac : le haut-parleur à gauche de la caméra, la jauge à droite (à zéro : « En pause »). */
final class VolumeGauge extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path path = new Path();
    private final float d;
    private float level, drawn, words;      // words : 0 la jauge, 1 « En pause », entre les deux le fondu
    private boolean paused;

    VolumeGauge(Context context) {
        super(context);
        d = context.getResources().getDisplayMetrics().density;
    }

    void set(float level, boolean paused) {
        if (getVisibility() != VISIBLE) { drawn = level; words = paused && level <= 0 ? 1 : 0; }
        this.level = level;
        this.paused = paused;
        invalidate();
    }

    @Override protected void onDraw(Canvas c) {
        float cy = getHeight() / 2f, x = 13 * d;
        paint.setColor(0xFFFFFFFF);
        paint.setStyle(Paint.Style.FILL);
        path.reset();
        path.moveTo(x - 4 * d, cy - 2.5f * d);
        path.lineTo(x - 1.5f * d, cy - 2.5f * d);
        path.lineTo(x + 2.5f * d, cy - 6 * d);
        path.lineTo(x + 2.5f * d, cy + 6 * d);
        path.lineTo(x - 1.5f * d, cy + 2.5f * d);
        path.lineTo(x - 4 * d, cy + 2.5f * d);
        path.close();
        c.drawPath(path, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1.5f * d);
        paint.setStrokeCap(Paint.Cap.ROUND);
        if (level <= 0) {
            c.drawLine(x + 5 * d, cy - 2.5f * d, x + 10 * d, cy + 2.5f * d, paint);
            c.drawLine(x + 5 * d, cy + 2.5f * d, x + 10 * d, cy - 2.5f * d, paint);
        } else {
            int waves = level < 0.34f ? 1 : level < 0.67f ? 2 : 3;
            for (int i = 1; i <= waves; i++) {
                float r = (1 + i * 3) * d, at = x + 1.5f * d;
                c.drawArc(at - r, cy - r, at + r, cy + r, -48, 96, false, paint);
            }
        }
        paint.setStyle(Paint.Style.FILL);
        float right = getWidth() - 8 * d;
        float goal = paused && level <= 0 ? 1 : 0;
        words += (goal - words) * 0.22f;
        if (Math.abs(goal - words) < 0.01f) words = goal; else postInvalidateOnAnimation();
        float eased = words * words * (3 - 2 * words);
        if (eased > 0) {
            paint.setTextAlign(Paint.Align.RIGHT);
            paint.setTextSize(10 * d);
            paint.setTypeface(android.graphics.Typeface.create("sans-serif-medium", android.graphics.Typeface.NORMAL));
            paint.setLetterSpacing(0.02f);
            paint.setColor(0xFFFFFFFF);
            paint.setAlpha(Math.round(190 * eased));
            c.drawText(Tr.t("En pause"), right, cy + 3.5f * d + (1 - eased) * 4 * d, paint);
        }
        if (eased >= 1) return;
        float w = 32 * d, h = 5 * d, left = right - w;
        paint.setColor(0xFFFFFFFF);
        paint.setAlpha(Math.round(56 * (1 - eased)));
        c.drawRoundRect(left, cy - h / 2, right, cy + h / 2, h / 2, h / 2, paint);
        drawn += (level - drawn) * 0.35f;
        if (Math.abs(level - drawn) < 0.004f) drawn = level; else postInvalidateOnAnimation();
        paint.setColor(0xFFFFFFFF);
        paint.setAlpha(Math.round(255 * (1 - eased)));
        if (drawn > 0.005f) c.drawRoundRect(left, cy - h / 2, left + Math.max(w * drawn, h), cy + h / 2, h / 2, h / 2, paint);
    }
}
