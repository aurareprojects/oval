package app.aurare.island;

import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.View;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Les deux petites lignes d'aide des écrans de connexion et de scan : le chemin sur le Mac, et la mention de confidentialité (vraies icônes, pas d'emoji). */
final class Hints {
    private Hints() { }

    private static int dp(Context c, float v) { return Math.round(v * c.getResources().getDisplayMetrics().density); }

    private static ImageView icon(Context c, int res, int color, int size) {
        ImageView v = new ImageView(c);
        v.setImageResource(res);
        v.setColorFilter(color);
        v.setLayoutParams(new LinearLayout.LayoutParams(dp(c, size), dp(c, size)));
        return v;
    }

    private static TextView text(Context c, String words, int color, float size) {
        TextView t = new TextView(c);
        t.setText(words);
        t.setTextColor(color);
        t.setTextSize(size);
        t.setSingleLine(true);
        return t;
    }

    /** « [portable] Préférences › Téléphone » dans une pastille : où trouver le QR code sur le Mac. */
    static View whereOnMac(Context c) {
        LinearLayout chip = new LinearLayout(c);
        chip.setOrientation(LinearLayout.HORIZONTAL);
        chip.setGravity(Gravity.CENTER_VERTICAL);
        chip.setPadding(dp(c, 14), dp(c, 9), dp(c, 14), dp(c, 9));
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(0x14FFFFFF);
        shape.setCornerRadius(dp(c, 20));
        shape.setStroke(1, 0x1FFFFFFF);
        chip.setBackground(shape);
        chip.addView(icon(c, R.drawable.ic_laptop, 0xFFC4B5FD, 18));
        TextView mac = text(c, Tr.t("Sur le Mac"), 0xFFB4B1C2, 13.5f);
        mac.setPadding(dp(c, 8), 0, dp(c, 6), 0);
        chip.addView(mac);
        chip.addView(icon(c, R.drawable.ic_chevron_right, 0xFF6F6C7C, 14));
        TextView prefs = text(c, Tr.t("Préférences"), Color.WHITE, 13.5f);
        prefs.setPadding(dp(c, 6), 0, dp(c, 6), 0);
        chip.addView(prefs);
        chip.addView(icon(c, R.drawable.ic_chevron_right, 0xFF6F6C7C, 14));
        TextView phone = text(c, Tr.t("Téléphone"), Color.WHITE, 13.5f);
        phone.setTypeface(null, android.graphics.Typeface.BOLD);
        phone.setPadding(dp(c, 6), 0, 0, 0);
        chip.addView(phone);
        LinearLayout row = new LinearLayout(c);
        row.setGravity(Gravity.CENTER);
        row.addView(chip);
        return row;
    }

    /** « [cadenas] texte » en petit, centré. */
    static View lock(Context c, String words) {
        LinearLayout row = new LinearLayout(c);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER);
        row.addView(icon(c, R.drawable.ic_lock, 0xFF8A8793, 13));
        TextView t = text(c, words, 0xFF8A8793, 12.5f);
        t.setSingleLine(false);
        t.setPadding(dp(c, 6), 0, 0, 0);
        row.addView(t);
        return row;
    }
}
