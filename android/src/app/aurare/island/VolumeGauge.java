package app.aurare.island;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.View;
import android.view.animation.PathInterpolator;

/**
 * Le volume dans la pilule repliée, dessiné comme sur le Mac (NoticeView) : la même icône, la même jauge,
 * et à zéro « En pause » qui prend la place de la jauge en fondu (0,28 s, sans glissé).
 */
final class VolumeGauge extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG), ink = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final PathInterpolator ease = new PathInterpolator(0.42f, 0f, 0.58f, 1f);
    private final Bitmap[] icons = new Bitmap[4];
    private final RectF box = new RectF();
    private final float d;
    private float level, drawn, words, from, goal;      // words : 0 la jauge, 1 « En pause », entre les deux le fondu
    private long since, last;
    /** Dans le lecteur ouvert, à la place de la qualité : sans marge à gauche, et une barre plus longue (comme sur le Mac). */
    boolean wide;

    VolumeGauge(Context context) {
        super(context);
        d = context.getResources().getDisplayMetrics().density;
        int[] ids = {R.drawable.sym_speaker_slash_fill, R.drawable.sym_speaker_wave_1_fill, R.drawable.sym_speaker_wave_2_fill, R.drawable.sym_speaker_wave_3_fill};
        BitmapFactory.Options raw = new BitmapFactory.Options();
        raw.inScaled = false;
        for (int i = 0; i < 4; i++) icons[i] = BitmapFactory.decodeResource(context.getResources(), ids[i], raw);
        paint.setTypeface(Type.of(context, 500));
    }

    void set(float level, boolean paused) {
        if (level < 0.015f) level = 0;      // « 1 % » renvoyé par le Mac, c'est zéro
        float next = paused && level <= 0 ? 1 : 0;
        if (getVisibility() != VISIBLE) { drawn = level; words = from = goal = next; }
        else if (next != goal) { from = words; goal = next; since = android.os.SystemClock.uptimeMillis(); }
        this.level = level;
        invalidate();
    }

    @Override protected void onDraw(Canvas c) {
        long now = android.os.SystemClock.uptimeMillis();
        float dt = Math.min(now - last, 50);
        last = now;
        boolean again = false;
        if (words != goal) {
            float t = Math.min((now - since) / 280f, 1);
            words = from + (goal - from) * ease.getInterpolation(t);
            if (t >= 1) words = goal; else again = true;
        }
        float cy = getHeight() / 2f;
        Bitmap icon = icons[level <= 0 ? 0 : level < 0.34f ? 1 : level < 0.67f ? 2 : 3];
        // Toutes à la même échelle (celle de la plus large), calées à gauche : les ondes s'ajoutent sans que le haut-parleur bouge.
        float scale = 18 * d / Math.max(icons[3].getWidth() - 16, 1);
        float left = (wide ? 0 : 12 * d) - 8 * scale, h = icon.getHeight() * scale;
        box.set(left, cy - h / 2, left + icon.getWidth() * scale, cy + h / 2);
        c.drawBitmap(icon, null, box, ink);
        float right = wide ? 94 * d : getWidth() - 9 * d;
        if (words > 0) {
            paint.setTextAlign(wide ? Paint.Align.LEFT : Paint.Align.RIGHT);
            paint.setTextSize(Math.min(11.5f * d, getHeight() * 0.42f));
            paint.setColor(0xFFFFFFFF);
            paint.setAlpha(Math.round(255 * words));
            c.drawText(Tr.t("En pause"), wide ? 24 * d : right, cy - (paint.ascent() + paint.descent()) / 2, paint);
        }
        if (words < 1) {
            float w = (wide ? 70 : 32) * d, bar = (wide ? 4 : 5) * d, start = right - w;
            paint.setColor(0xFFFFFFFF);
            paint.setAlpha(Math.round(56 * (1 - words)));
            c.drawRoundRect(start, cy - bar / 2, right, cy + bar / 2, bar / 2, bar / 2, paint);
            drawn += (level - drawn) * (1 - (float) Math.exp(-dt / 45f));
            if (Math.abs(level - drawn) < 0.004f) drawn = level; else again = true;
            paint.setAlpha(Math.round(255 * (1 - words)));
            if (drawn > 0.005f) c.drawRoundRect(start, cy - bar / 2, start + Math.max(w * drawn, bar), cy + bar / 2, bar / 2, bar / 2, paint);
        }
        if (again) postInvalidateOnAnimation();
    }
}
