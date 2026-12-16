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

/**
 * La page « Notifications », comme sur le Mac : une ligne par conversation, à effacer une par une ou toutes.
 * Effacer ici efface aussi sur le Mac. La liste elle-même est tenue par NotifCard.
 */
final class NotifsView {
    final ScrollView view;
    private final LinearLayout list;
    private final Context ctx;
    private final float density;

    NotifsView(Context context) {
        ctx = context;
        density = context.getResources().getDisplayMetrics().density;
        view = new ScrollView(context);
        view.setVerticalScrollBarEnabled(false);
        // Fondu en haut et en bas selon le défilement, comme la liste d'attente.
        view.setVerticalFadingEdgeEnabled(true);
        view.setFadingEdgeLength(dp(Tokens.FADE_BOTTOM));
        view.setOutlineProvider(android.view.ViewOutlineProvider.BOUNDS);      // rien ne dépasse sous la liste
        view.setClipToOutline(true);
        list = new LinearLayout(context);
        list.setOrientation(LinearLayout.VERTICAL);
        list.setPadding(0, dp(6), 0, dp(10));
        view.addView(list);
        refresh();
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

    void refresh() {
        list.removeAllViews();
        java.util.List<NotifCard.Kept> all = NotifCard.kept();
        LinearLayout head = new LinearLayout(ctx);
        head.setGravity(Gravity.CENTER_VERTICAL);
        head.addView(text(Tr.t("Notifications"), 15, Color.WHITE, true), new LinearLayout.LayoutParams(0, -2, 1));
        if (!all.isEmpty()) {
            TextView clear = text(Tr.t("Tout effacer"), 12, 0x99FFFFFF, false);
            clear.setPadding(dp(12), dp(8), 0, dp(8));
            clear.setOnClickListener(v -> NotifCard.discard(ctx, NotifCard.kept()));
            head.addView(clear);
        }
        list.addView(head);
        if (all.isEmpty()) {
            TextView none = text(Tr.t("Rien de neuf"), 13, 0x99FFFFFF, false);
            none.setPadding(0, dp(10), 0, 0);
            list.addView(none);
            return;
        }
        for (NotifCard.Kept entry : all) {
            LinearLayout row = new LinearLayout(ctx);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(dp(12), dp(9), dp(4), dp(9));
            GradientDrawable back = new GradientDrawable();
            back.setColor(0x12FFFFFF);
            back.setCornerRadius(dp(14));
            row.setBackground(back);
            LinearLayout col = new LinearLayout(ctx);
            col.setOrientation(LinearLayout.VERTICAL);
            boolean same = entry.app.isEmpty() || entry.app.equalsIgnoreCase(entry.conv);
            col.addView(text(same ? entry.conv : entry.conv + "  ·  " + entry.app, 13, Color.WHITE, true));
            TextView last = text(entry.text, 12, 0x99FFFFFF, false);
            last.setPadding(0, dp(3), 0, 0);
            col.addView(last);
            row.addView(col, new LinearLayout.LayoutParams(0, -2, 1));
            TextView x = text("✕", 12, 0x99FFFFFF, false);
            x.setGravity(Gravity.CENTER);
            x.setContentDescription(Tr.t("Effacer"));
            x.setOnClickListener(v -> NotifCard.discard(ctx, java.util.Collections.singletonList(entry)));
            row.addView(x, new LinearLayout.LayoutParams(dp(36), dp(36)));
            if (entry.open != null) row.setOnClickListener(v -> {
                try { entry.open.send(); } catch (android.app.PendingIntent.CanceledException ignored) { }
                NotifCard.discard(ctx, java.util.Collections.singletonList(entry));
            });
            LinearLayout.LayoutParams rl = new LinearLayout.LayoutParams(-1, -2);
            rl.topMargin = dp(6);
            list.addView(row, rl);
        }
    }
}
