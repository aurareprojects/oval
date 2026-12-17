package app.aurare.island;

import android.app.Notification;
import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.Icon;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * L'îlot ouvert sur ce qui se passe (minuteur, trajet, torche, appel…), à la place du lecteur et dans la même bulle.
 * Les boutons sont ceux de la notification de l'app : Mirror les répète, sans ouvrir l'app.
 */
final class LiveCard {
    private final Context ctx;
    private final LinearLayout box, view, buttons;
    private final ImageView icon;
    private final TextView title, detail, time;
    private final Runnable close, resized;
    private final float d;
    private LiveRules.Kind kind;            // null : pas d'aperçu, c'est le lecteur
    private Live.Item item;
    private String drawn = "";

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (kind == null) return;
            time.setText(item == null ? "" : item.label());
            if (item != null && item.when != 0) view.postDelayed(this, 1000 - System.currentTimeMillis() % 1000);
        }
    };

    LiveCard(Context ctx, LinearLayout box, Runnable close, Runnable resized) {
        this.ctx = ctx;
        this.box = box;
        this.close = close;
        this.resized = resized;
        d = ctx.getResources().getDisplayMetrics().density;
        view = new LinearLayout(ctx);
        view.setOrientation(LinearLayout.VERTICAL);
        view.setVisibility(View.GONE);

        LinearLayout head = new LinearLayout(ctx);
        head.setGravity(Gravity.CENTER_VERTICAL);
        icon = new ImageView(ctx);
        icon.setScaleType(ImageView.ScaleType.FIT_CENTER);
        head.addView(icon, new LinearLayout.LayoutParams(dp(56), dp(56)));
        LinearLayout names = new LinearLayout(ctx);
        names.setOrientation(LinearLayout.VERTICAL);
        title = text(17, 700, Color.WHITE);
        detail = text(14, 500, 0x99FFFFFF);
        detail.setMaxLines(2);
        names.addView(title);
        names.addView(detail);
        LinearLayout.LayoutParams nl = new LinearLayout.LayoutParams(0, -2, 1);
        nl.leftMargin = dp(12);
        head.addView(names, nl);
        time = text(30, 600, Color.WHITE);
        time.setFontFeatureSettings("tnum");
        LinearLayout.LayoutParams tl = new LinearLayout.LayoutParams(-2, -2);
        tl.leftMargin = dp(8);
        head.addView(time, tl);
        view.addView(head, new LinearLayout.LayoutParams(-1, -2));

        buttons = new LinearLayout(ctx);
        LinearLayout.LayoutParams bl = new LinearLayout.LayoutParams(-1, dp(42));
        bl.topMargin = dp(16);
        view.addView(buttons, bl);
        box.addView(view, new LinearLayout.LayoutParams(-1, -2));
    }

    boolean on() { return kind != null; }

    void show(Live.Item what) {
        kind = what.kind;
        item = what;
        drawn = "";
        for (int i = 0; i < box.getChildCount(); i++) box.getChildAt(i).setVisibility(box.getChildAt(i) == view ? View.VISIBLE : View.GONE);
        draw();
    }

    /** L'îlot est refermé : le lecteur reprend sa place. */
    void hide() {
        if (kind == null) return;
        kind = null;
        item = null;
        view.removeCallbacks(tick);
        for (int i = 0; i < box.getChildCount(); i++) box.getChildAt(i).setVisibility(box.getChildAt(i) == view ? View.GONE : View.VISIBLE);
    }

    /** Ce qui se passe a changé (pause, nouvelle distance, torche éteinte…). */
    void update() {
        if (kind == null) return;
        item = Live.find(kind);
        // La torche reste là une fois éteinte, pour pouvoir la rallumer. Le reste est fini : l'îlot se referme.
        if (item == null && kind != LiveRules.Kind.TORCH) { close.run(); return; }
        draw();
    }

    private void draw() {
        Notification n = item == null ? null : item.note;
        String name, line = "";
        int color;
        String symbol;
        switch (kind) {
            case CALL: name = "Appel"; symbol = "sym_phone_fill"; color = 0xFF30D158; break;
            case TIMER: name = "Minuteur"; symbol = "sym_timer"; color = 0xFFFF9F0A; break;
            case STOPWATCH: name = "Chrono"; symbol = "sym_stopwatch_fill"; color = 0xFFFF9F0A; break;
            case RECORD: name = "Enregistrement"; symbol = "sym_record_circle"; color = 0xFFFF453A; break;
            case NAVIGATION: name = "Itinéraire"; symbol = "sym_location_north_fill"; color = 0xFF0A84FF; break;
            case HOTSPOT: name = "Partage de connexion"; symbol = "sym_personalhotspot"; color = 0xFF30D158; break;
            default:
                name = "Lampe torche";
                symbol = "sym_flashlight_on_fill";
                color = item == null ? 0x99FFFFFF : 0xFFFFD60A;
                line = Tr.t(item == null ? "Éteinte" : "Allumée");
        }
        name = Tr.t(name);
        if (n != null) {
            CharSequence t = n.extras.getCharSequence(Notification.EXTRA_TITLE), x = n.extras.getCharSequence(Notification.EXTRA_TEXT);
            // Un trajet : « 250 m » en titre, la rue dessous. Un appel : la personne.
            if ((kind == LiveRules.Kind.NAVIGATION || kind == LiveRules.Kind.CALL || kind == LiveRules.Kind.RECORD) && t != null && t.length() > 0) name = t.toString();
            if (kind != LiveRules.Kind.TIMER && kind != LiveRules.Kind.STOPWATCH && x != null) line = x.toString();
        }
        title.setText(name);
        title.setSingleLine(kind != LiveRules.Kind.NAVIGATION);
        detail.setText(line);
        detail.setVisibility(line.isEmpty() ? View.GONE : View.VISIBLE);
        time.setVisibility(kind == LiveRules.Kind.NAVIGATION || kind == LiveRules.Kind.TORCH || kind == LiveRules.Kind.HOTSPOT ? View.GONE : View.VISIBLE);
        time.setTextColor(color);
        view.removeCallbacks(tick);
        tick.run();

        // Maps dessine la flèche de la manœuvre dans la grande icône de sa notification.
        Icon arrow = kind == LiveRules.Kind.NAVIGATION && n != null ? n.getLargeIcon() : null;
        Drawable picture = arrow == null ? null : arrow.loadDrawable(ctx);
        GradientDrawable round = new GradientDrawable();
        round.setShape(GradientDrawable.OVAL);
        round.setColor((color & 0x00FFFFFF) | 0x2E000000);
        icon.setBackground(round);
        if (picture == null) {
            picture = ctx.getDrawable(ctx.getResources().getIdentifier(symbol, "drawable", ctx.getPackageName())).mutate();
            picture.setTint(color);
            icon.setPadding(dp(15), dp(15), dp(15), dp(15));
        } else icon.setPadding(dp(8), dp(8), dp(8), dp(8));
        icon.setImageDrawable(picture);

        // Les boutons ne sont refaits que s'ils changent : sinon un doigt posé dessus serait perdu.
        StringBuilder sig = new StringBuilder(kind.name()).append(item == null);
        if (n != null && n.actions != null) for (Notification.Action a : n.actions) sig.append('|').append(a.title);
        if (!sig.toString().equals(drawn)) {
            drawn = sig.toString();
            buttons.removeAllViews();
            if (kind == LiveRules.Kind.TORCH) {
                boolean lit = item != null;
                button(Tr.t(lit ? "Éteindre" : "Allumer"), () -> Live.setTorch(!lit));
            } else {
                int count = 0;
                if (n != null && n.actions != null) for (Notification.Action a : n.actions) {
                    if (count == 3 || a.title == null || a.title.length() == 0 || a.actionIntent == null || a.getRemoteInputs() != null) continue;
                    button(a.title.toString(), () -> Live.send(a.actionIntent));
                    count++;
                }
                final Live.Item from = item;
                if (count < 3 && from != null && from.open != null)
                    button(Tr.t("Ouvrir"), () -> { Live.send(from.open); close.run(); });
            }
        }
        resized.run();
    }

    private void button(String label, Runnable action) {
        TextView b = text(13, 600, Color.WHITE);
        b.setText(label);
        b.setGravity(Gravity.CENTER);
        b.setPadding(dp(3), 0, dp(3), 0);
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(0x1FFFFFFF);
        bg.setCornerRadius(dp(99));
        b.setBackground(bg);
        b.setOnClickListener(v -> action.run());
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, -1, 1);
        if (buttons.getChildCount() > 0) lp.leftMargin = dp(8);
        buttons.addView(b, lp);
    }

    private TextView text(float sp, int weight, int color) {
        TextView t = new TextView(ctx);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTypeface(Type.of(ctx, weight));
        t.setTextColor(color);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.setIncludeFontPadding(false);
        return t;
    }

    private int dp(float v) { return Math.round(v * d); }
}
