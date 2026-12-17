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

/** La loupe (et la croix ronde d'effacement) du champ de recherche : même dessin que le Mac. */
final class SearchGlyph extends android.graphics.drawable.Drawable {
    private final float density;
    private final boolean cross;
    private final android.graphics.Paint paint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);

    SearchGlyph(float density, boolean cross) {
        this.density = density;
        this.cross = cross;
        paint.setStrokeCap(android.graphics.Paint.Cap.ROUND);
    }

    @Override public void draw(android.graphics.Canvas c) {
        android.graphics.Rect b = getBounds();
        float cx = b.exactCenterX(), cy = b.exactCenterY(), k = density * Tokens.SCALE;
        if (cross) {
            paint.setStyle(android.graphics.Paint.Style.FILL);
            paint.setColor(0x66FFFFFF);
            c.drawCircle(cx, cy, 6.5f * k, paint);
            paint.setStyle(android.graphics.Paint.Style.STROKE);
            paint.setStrokeWidth(1.6f * k);
            paint.setColor(0xFF000000);
            c.drawLine(cx - 2.4f * k, cy - 2.4f * k, cx + 2.4f * k, cy + 2.4f * k, paint);
            c.drawLine(cx - 2.4f * k, cy + 2.4f * k, cx + 2.4f * k, cy - 2.4f * k, paint);
        } else {
            paint.setStyle(android.graphics.Paint.Style.STROKE);
            paint.setStrokeWidth(1.5f * k);
            paint.setColor(0x66FFFFFF);
            c.drawCircle(cx - 1.2f * k, cy - 1.2f * k, 4.6f * k, paint);
            c.drawLine(cx + 2.2f * k, cy + 2.2f * k, cx + 6f * k, cy + 6f * k, paint);
        }
    }

    @Override public void setAlpha(int alpha) { paint.setAlpha(alpha); }
    @Override public void setColorFilter(android.graphics.ColorFilter filter) { paint.setColorFilter(filter); }
    @Override public int getOpacity() { return android.graphics.PixelFormat.TRANSLUCENT; }
}
