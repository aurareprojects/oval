package app.aurare.island;

import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.Locale;

/**
 * La page « Agenda », dessinée comme sur le Mac (CalendarColumn) : le jour à gauche, les évènements de la journée à
 * droite, chacun teinté de la couleur de son calendrier. Le téléphone ne lit rien lui-même : tout vient du message
 * `agenda` du Mac.
 */
final class AgendaView {
    final LinearLayout view;
    private final LinearLayout list;
    private final ScrollView scroll;
    private final TextView weekday, day, month, none;
    private final Context ctx;
    private final float density;
    /** Un évènement s'ouvre : l'îlot se referme. */
    Runnable opened = () -> { };

    AgendaView(Context context) {
        ctx = context;
        density = context.getResources().getDisplayMetrics().density;
        view = new LinearLayout(context) {
            // Le jour est relu à chaque fois que la page se montre : passé minuit, ce n'est plus le même.
            @Override protected void onVisibilityChanged(View changed, int visibility) {
                super.onVisibilityChanged(changed, visibility);
                if (visibility == VISIBLE && day != null) date();
            }
        };
        view.setGravity(Gravity.CENTER_VERTICAL);
        view.setPadding(dp(22), 0, dp(20), 0);
        LinearLayout left = new LinearLayout(context);
        left.setOrientation(LinearLayout.VERTICAL);
        weekday = text(11, 0xFFED5966, 700);
        day = text(40, Color.WHITE, 400);
        month = text(12, 0x73FFFFFF, 400);
        left.addView(weekday);
        left.addView(day);
        left.addView(month);
        view.addView(left, new LinearLayout.LayoutParams(dp(88), -2));
        none = text(12, 0x73FFFFFF, 400);
        none.setSingleLine(false);
        none.setText(Tr.t("Rien aujourd'hui"));
        LinearLayout.LayoutParams nl = new LinearLayout.LayoutParams(0, -2, 1);
        nl.leftMargin = dp(14);
        view.addView(none, nl);
        scroll = new ScrollView(context);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setVerticalFadingEdgeEnabled(true);
        scroll.setFadingEdgeLength(dp(20));
        list = new LinearLayout(context);
        list.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(list);
        LinearLayout.LayoutParams sl = new LinearLayout.LayoutParams(0, -2, 1);
        sl.leftMargin = dp(14);
        view.addView(scroll, sl);
        date();
        set(null);
    }

    private int dp(float v) { return Math.round(v * density); }

    /** Le calendrier par défaut du téléphone, sur la journée, à l'heure de l'évènement. */
    private void open(String time) {
        java.time.LocalTime at = java.time.LocalTime.now();
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("(\\d{1,2})[:h](\\d{2})\\s*([AaPp])?").matcher(time);
        if (m.find()) {
            int h = Integer.parseInt(m.group(1));
            if (m.group(3) != null) h = h % 12 + (m.group(3).equalsIgnoreCase("p") ? 12 : 0);
            if (h < 24 && Integer.parseInt(m.group(2)) < 60) at = java.time.LocalTime.of(h, Integer.parseInt(m.group(2)));
        }
        long when = LocalDate.now().atTime(at).atZone(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli();
        android.content.Intent go = new android.content.Intent(android.content.Intent.ACTION_VIEW,
                android.net.Uri.parse("content://com.android.calendar/time/" + when)).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            ctx.startActivity(go);
        } catch (RuntimeException none) {
            try {
                ctx.startActivity(android.content.Intent.makeMainSelectorActivity(android.content.Intent.ACTION_MAIN, android.content.Intent.CATEGORY_APP_CALENDAR)
                        .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK));
            } catch (RuntimeException ignored) { return; }
        }
        opened.run();
    }

    private void date() {
        Locale locale = Locale.forLanguageTag(Tr.t("Rien aujourd'hui").startsWith("Rien") ? "fr" : "en");
        LocalDate today = LocalDate.now();
        weekday.setText(DateTimeFormatter.ofPattern("EEEE", locale).format(today).toUpperCase(locale));
        day.setText(String.valueOf(today.getDayOfMonth()));
        month.setText(DateTimeFormatter.ofPattern("MMMM", locale).format(today));
    }

    private TextView text(float sp, int color, int weight) {
        TextView t = new TextView(ctx);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setTypeface(Type.of(ctx, weight));
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.setIncludeFontPadding(false);
        return t;
    }

    /** Remplace la liste. `null` ou vide : « Rien aujourd'hui ». */
    void set(JSONArray events) {
        list.removeAllViews();
        int count = events == null ? 0 : events.length();
        none.setVisibility(count == 0 ? View.VISIBLE : View.GONE);
        scroll.setVisibility(count == 0 ? View.GONE : View.VISIBLE);
        int next = -1;
        for (int i = 0; i < count; i++) {
            JSONObject e = events.optJSONObject(i);
            if (e == null) continue;
            boolean past = e.optBoolean("past");
            if (!past && next < 0) next = list.getChildCount();
            int color;
            try { color = Color.parseColor(e.optString("color", "#FFFFFF")); } catch (IllegalArgumentException x) { color = Color.WHITE; }
            LinearLayout row = new LinearLayout(ctx);
            row.setPadding(dp(5), dp(4), dp(6), dp(4));
            GradientDrawable back = new GradientDrawable();
            back.setColor(color & 0x00FFFFFF | 0x21000000);
            back.setCornerRadius(dp(8));
            row.setBackground(back);
            View bar = new View(ctx);
            GradientDrawable capsule = new GradientDrawable();
            capsule.setColor(color);
            capsule.setCornerRadius(dp(2));
            bar.setBackground(capsule);
            row.addView(bar, new LinearLayout.LayoutParams(dp(3), -1));
            LinearLayout col = new LinearLayout(ctx);
            col.setOrientation(LinearLayout.VERTICAL);
            col.setGravity(Gravity.CENTER_VERTICAL);
            TextView name = text(12, color, 600);
            name.setText(e.optString("title"));
            TextView when = text(12, color & 0x00FFFFFF | 0xB3000000, 400);
            when.setText(e.optString("time"));
            col.addView(name);
            col.addView(when);
            LinearLayout.LayoutParams cl = new LinearLayout.LayoutParams(0, -1, 1);
            cl.leftMargin = dp(7);
            row.addView(col, cl);
            row.setAlpha(past ? 0.45f : 1f);
            String time = e.optString("time");
            row.setOnClickListener(v -> open(time));
            LinearLayout.LayoutParams rl = new LinearLayout.LayoutParams(-1, dp(39));
            if (list.getChildCount() > 0) rl.topMargin = dp(4);
            list.addView(row, rl);
        }
        // On arrive sur le prochain évènement, comme sur le Mac.
        final int to = Math.max(next, 0) * dp(43);
        scroll.post(() -> scroll.scrollTo(0, to));
    }
}
