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

/** Le chevron vers le haut du bouton « Revenir en haut ». */
final class ChevronDrawable extends android.graphics.drawable.Drawable {
    private final float density;
    private final android.graphics.Paint paint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);

    ChevronDrawable(float density) {
        this.density = density;
        paint.setColor(Color.WHITE);
        paint.setStyle(android.graphics.Paint.Style.STROKE);
        paint.setStrokeWidth(2f * density);
        paint.setStrokeCap(android.graphics.Paint.Cap.ROUND);
        paint.setStrokeJoin(android.graphics.Paint.Join.ROUND);
    }

    @Override public void draw(android.graphics.Canvas c) {
        android.graphics.Rect b = getBounds();
        float cx = b.exactCenterX(), cy = b.exactCenterY(), w = 5.5f * density, h = 3f * density;
        android.graphics.Path p = new android.graphics.Path();
        p.moveTo(cx - w, cy + h); p.lineTo(cx, cy - h); p.lineTo(cx + w, cy + h);
        c.drawPath(p, paint);
    }

    @Override public void setAlpha(int alpha) { paint.setAlpha(alpha); }
    @Override public void setColorFilter(android.graphics.ColorFilter filter) { paint.setColorFilter(filter); }
    @Override public int getOpacity() { return android.graphics.PixelFormat.TRANSLUCENT; }
}
