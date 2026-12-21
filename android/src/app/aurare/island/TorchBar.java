package app.aurare.island;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;

/** L'intensité de la torche : une barre à crans qu'on touche ou qu'on tire, jaune comme la torche. */
final class TorchBar extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int level = 1, steps = 1;
    private java.util.function.IntConsumer change;
    private boolean dragging;

    private final float d;

    TorchBar(Context c) { super(c); d = c.getResources().getDisplayMetrics().density; }

    void set(int level, int steps, java.util.function.IntConsumer change) {
        this.change = change;
        this.steps = steps;
        if (!dragging) this.level = level;
        invalidate();
    }

    @Override protected void onDraw(Canvas c) {
        float h = Math.round(10 * d), top = (getHeight() - h) / 2f, w = getWidth();
        paint.setColor(0x24FFFFFF);
        c.drawRoundRect(0, top, w, top + h, h, h, paint);
        paint.setColor(0xFFFFD60A);
        c.drawRoundRect(0, top, h + (w - h) * (level - 1) / Math.max(steps - 1, 1), top + h, h, h, paint);
    }

    @Override public boolean onTouchEvent(android.view.MotionEvent e) {
        int a = e.getActionMasked();
        if (a == android.view.MotionEvent.ACTION_DOWN) { dragging = true; getParent().requestDisallowInterceptTouchEvent(true); }
        if (a == android.view.MotionEvent.ACTION_UP || a == android.view.MotionEvent.ACTION_CANCEL) { dragging = false; return true; }
        int next = 1 + Math.round(Math.max(0, Math.min(1, e.getX() / Math.max(getWidth(), 1))) * (steps - 1));
        if (next != level) {
            level = next;
            invalidate();
            if (change != null) change.accept(next);
            performHapticFeedback(android.view.HapticFeedbackConstants.CLOCK_TICK);
        }
        return true;
    }
}
