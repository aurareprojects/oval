package app.aurare.island;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * La page « Agenda » : les évènements du jour de l'app Calendrier du Mac, comme sur le Mac (pastille de couleur,
 * titre, heure ; ceux qui sont passés sont estompés). Le téléphone ne lit rien lui-même : tout vient du message
 * `agenda` du Mac.
 */
final class AgendaView {
    final ScrollView view;
    private final LinearLayout list;
    private final Context ctx;
    private final float density;

    AgendaView(Context context) {
        ctx = context;
        density = context.getResources().getDisplayMetrics().density;
        view = new ScrollView(context);
        view.setVerticalScrollBarEnabled(false);
        list = new LinearLayout(context);
        list.setOrientation(LinearLayout.VERTICAL);
        list.setPadding(dp(22), dp(6), dp(22), dp(10));
        view.addView(list);
        set(null);
    }

    private int dp(float v) { return Math.round(v * density); }

    private TextView text(String s, float sp, int color, boolean bold) {
        TextView t = new TextView(ctx);
        t.setText(s);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setTypeface(bold ? Typeface.DEFAULT_BOLD : Typeface.DEFAULT);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.setIncludeFontPadding(false);
        return t;
    }

    /** Remplace la liste. `null` ou vide : « Rien aujourd'hui ». */
    void set(JSONArray events) {
        list.removeAllViews();
        list.addView(text(Tr.t("Agenda"), 15, Color.WHITE, true));
        if (events == null || events.length() == 0) {
            TextView none = text(Tr.t("Rien aujourd'hui"), 13, 0x99FFFFFF, false);
            none.setPadding(0, dp(10), 0, 0);
            list.addView(none);
            return;
        }
        for (int i = 0; i < events.length(); i++) {
            JSONObject e = events.optJSONObject(i);
            if (e == null) continue;
            boolean past = e.optBoolean("past");
            LinearLayout row = new LinearLayout(ctx);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(0, dp(9), 0, 0);
            View dot = new View(ctx);
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            int color;
            try { color = Color.parseColor(e.optString("color", "#FFFFFF")); } catch (IllegalArgumentException x) { color = Color.WHITE; }
            d.setColor(color);
            dot.setBackground(d);
            row.addView(dot, new LinearLayout.LayoutParams(dp(9), dp(9)));
            LinearLayout col = new LinearLayout(ctx);
            col.setOrientation(LinearLayout.VERTICAL);
            col.addView(text(e.optString("title"), 14, Color.WHITE, true));
            col.addView(text(e.optString("time"), 12, 0x99FFFFFF, false));
            LinearLayout.LayoutParams cl = new LinearLayout.LayoutParams(0, -2, 1);
            cl.leftMargin = dp(12);
            row.addView(col, cl);
            row.setAlpha(past ? 0.45f : 1f);
            list.addView(row);
        }
    }
}
