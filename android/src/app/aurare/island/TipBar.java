package app.aurare.island;

import android.content.Context;
import android.graphics.PixelFormat;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * Une bulle qui reste affichée par-dessus les réglages d'Android pendant qu'on y cherche le bon interrupteur
 * (Mirror ne peut pas encore y surligner quoi que ce soit : son accessibilité n'est pas allumée). Ne prend aucun toucher.
 */
final class TipBar {
    private static View shown;
    private static WindowManager manager;

    private TipBar() { }

    static void show(Context context, String words) {
        hide();
        if (!android.provider.Settings.canDrawOverlays(context)) return;
        float d = context.getResources().getDisplayMetrics().density;
        LinearLayout bubble = new LinearLayout(context);
        bubble.setOrientation(LinearLayout.VERTICAL);
        bubble.setGravity(Gravity.CENTER_HORIZONTAL);
        bubble.setPadding(Math.round(22 * d), Math.round(16 * d), Math.round(22 * d), Math.round(14 * d));
        bubble.setBackground(Look.rounded(context, 0xF2141418, 22));
        TextView text = Look.label(context, words, 16, 0xFFFFFFFF);
        text.setTypeface(null, android.graphics.Typeface.BOLD);
        bubble.addView(text);
        ImageView arrow = new ImageView(context);
        arrow.setImageResource(R.drawable.ic_chevron_right);
        arrow.setColorFilter(0xFFA78BFA);
        arrow.setRotation(90);
        bubble.addView(arrow, new LinearLayout.LayoutParams(Math.round(26 * d), Math.round(26 * d)));
        WindowManager.LayoutParams params = new WindowManager.LayoutParams(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                PixelFormat.TRANSLUCENT);
        params.gravity = Gravity.BOTTOM;
        params.horizontalMargin = 0.04f;
        params.y = Math.round(40 * d);
        manager = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
        try {
            manager.addView(bubble, params);
            shown = bubble;
        } catch (RuntimeException ignored) { }
    }

    static void hide() {
        if (shown != null && manager != null) {
            try { manager.removeView(shown); } catch (RuntimeException ignored) { }
        }
        shown = null;
    }
}
