package app.aurare.island;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Outline;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Handler;
import android.os.Looper;
import android.text.Editable;
import android.text.TextWatcher;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewOutlineProvider;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * La page « À suivre » de l'îlot : la file de Music sur le Mac, réordonnable (poignée à droite),
 * avec une recherche pour ajouter un titre. Même protocole que la télécommande (voir PROTOCOL.md).
 */

/** Dessins faits à la main : les deux de la télécommande (grille de 24) et la poignée à trois traits. */
final class GlyphDrawable extends android.graphics.drawable.Drawable {
    static final int FIRST = 0, LAST = 1, GRIP = 2, MIX = 3, ALBUM = 4, TRASH = 5, CHECK = 6;
    private final int kind;
    private final float density;
    private final android.graphics.Paint paint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);

    GlyphDrawable(int kind, int color, float density) {
        this.kind = kind;
        this.density = density;
        paint.setColor(color);
        paint.setStyle(android.graphics.Paint.Style.STROKE);
        paint.setStrokeCap(android.graphics.Paint.Cap.ROUND);
        paint.setStrokeJoin(android.graphics.Paint.Join.ROUND);
    }

    @Override public int getIntrinsicWidth() { return Math.round(16 * density); }
    @Override public int getIntrinsicHeight() { return Math.round(16 * density); }

    @Override public void draw(android.graphics.Canvas c) {
        android.graphics.Rect b = getBounds();
        float size = 16 * density, k = size / 24f;
        float ox = b.exactCenterX() - size / 2, oy = b.exactCenterY() - size / 2;
        android.graphics.Path p = new android.graphics.Path();
        paint.setStrokeWidth(kind == GRIP ? 2 * density : 2.2f * k);
        if (kind == CHECK) {
            p.moveTo(ox + 5.5f * k, oy + 12.5f * k); p.lineTo(ox + 9.7f * k, oy + 16.7f * k); p.lineTo(ox + 18.5f * k, oy + 7.3f * k);
        } else if (kind == TRASH) {
            p.moveTo(ox + 4 * k, oy + 6 * k); p.lineTo(ox + 20 * k, oy + 6 * k);
            p.moveTo(ox + 9 * k, oy + 6 * k); p.lineTo(ox + 9 * k, oy + 3 * k); p.lineTo(ox + 15 * k, oy + 3 * k); p.lineTo(ox + 15 * k, oy + 6 * k);
            p.moveTo(ox + 6 * k, oy + 6 * k); p.lineTo(ox + 7 * k, oy + 21 * k); p.lineTo(ox + 17 * k, oy + 21 * k); p.lineTo(ox + 18 * k, oy + 6 * k);
        } else if (kind == ALBUM) {
            p.addRoundRect(ox + 4 * k, oy + 9 * k, ox + 20 * k, oy + 21 * k, 3 * k, 3 * k, android.graphics.Path.Direction.CW);
            p.moveTo(ox + 6.5f * k, oy + 5.75f * k); p.lineTo(ox + 17.5f * k, oy + 5.75f * k);
            p.moveTo(ox + 9 * k, oy + 2.5f * k); p.lineTo(ox + 15 * k, oy + 2.5f * k);
        } else if (kind == MIX) {
            p.addCircle(ox + 12 * k, oy + 12 * k, 1.5f * k, android.graphics.Path.Direction.CW);
            for (float r : new float[]{6, 10.5f}) for (float middle : new float[]{0, 180})
                p.addArc(ox + (12 - r) * k, oy + (12 - r) * k, ox + (12 + r) * k, oy + (12 + r) * k, middle - 45, 90);
        } else if (kind == GRIP) {
            float w = 14 * density;
            for (int i = -1; i <= 1; i++) {
                p.moveTo(b.exactCenterX() - w / 2, b.exactCenterY() + i * 4.5f * density);
                p.lineTo(b.exactCenterX() + w / 2, b.exactCenterY() + i * 4.5f * density);
            }
        } else {
            boolean first = kind == FIRST;
            float[][] lines = first ? new float[][]{{4, 13, 13, 13}, {4, 18, 13, 18}, {4, 8, 10, 8}, {17.5f, 18, 17.5f, 7}}
                    : new float[][]{{4, 6, 13, 6}, {4, 11, 13, 11}, {4, 16, 10, 16}, {17.5f, 6, 17.5f, 17}};
            for (float[] l : lines) { p.moveTo(ox + l[0] * k, oy + l[1] * k); p.lineTo(ox + l[2] * k, oy + l[3] * k); }
            float[][] head = first ? new float[][]{{14.5f, 10}, {17.5f, 6.5f}, {20.5f, 10}} : new float[][]{{14.5f, 14}, {17.5f, 17.5f}, {20.5f, 14}};
            p.moveTo(ox + head[0][0] * k, oy + head[0][1] * k);
            p.lineTo(ox + head[1][0] * k, oy + head[1][1] * k);
            p.lineTo(ox + head[2][0] * k, oy + head[2][1] * k);
        }
        c.drawPath(p, paint);
    }

    @Override public void setAlpha(int alpha) { paint.setAlpha(alpha); }
    @Override public void setColorFilter(android.graphics.ColorFilter filter) { paint.setColorFilter(filter); }
    @Override public int getOpacity() { return android.graphics.PixelFormat.TRANSLUCENT; }
}
