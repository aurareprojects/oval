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
    // Les pages : tout ce qui est en cours, puis la musique (`null`). On passe de l'une à l'autre en glissant de côté.
    private final java.util.List<LiveRules.Kind> pages = new java.util.ArrayList<>();
    private final LinearLayout dots;
    private final java.util.function.BooleanSupplier music;
    private boolean session;                // l'îlot a été ouvert sur un aperçu, et pas encore refermé

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (kind == null) return;
            time.setText(item == null ? "" : item.label());
            if (item != null && item.when != 0) view.postDelayed(this, item.nextTick());
        }
    };

    LiveCard(Context ctx, LinearLayout box, java.util.function.BooleanSupplier music, Runnable close, Runnable resized) {
        this.music = music;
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
        dots = new LinearLayout(ctx);
        dots.setGravity(Gravity.CENTER);
        dots.setVisibility(View.GONE);
        LinearLayout.LayoutParams dl = new LinearLayout.LayoutParams(-1, dp(6));
        dl.topMargin = dp(14);
        box.addView(dots, dl);
    }

    boolean on() { return kind != null; }

    /** Plusieurs pages : un glissé de côté passe de l'une à l'autre (au lieu d'ouvrir les notifications ou l'agenda). */
    boolean paging() { return session && pages.size() > 1; }

    void show(Live.Item what) {
        session = true;
        pages.clear();
        pages.addAll(Live.kinds());
        if (!pages.contains(what.kind)) pages.add(0, what.kind);
        if (music.getAsBoolean()) pages.add(null);
        open(what.kind);
    }

    /** Page suivante (+1) ou précédente (-1), en glissant. */
    void step(int way) {
        int to = pages.indexOf(kind) + way;
        if (!paging() || to < 0 || to >= pages.size()) return;
        float w = box.getWidth() * 0.35f;
        box.animate().cancel();
        box.animate().translationX(-way * w).alpha(0).setDuration(110).withEndAction(() -> {
            if (!session) return;
            open(pages.get(to));
            box.setTranslationX(way * w);
            box.animate().translationX(0).alpha(1).setDuration(220)
                    .setInterpolator(new android.view.animation.DecelerateInterpolator()).withEndAction(null).start();
        }).start();
    }

    private void open(LiveRules.Kind page) {
        kind = page;
        item = page == null ? null : Live.find(page);
        drawn = "";
        view.removeCallbacks(tick);
        for (int i = 0; i < box.getChildCount(); i++) {
            View child = box.getChildAt(i);
            if (child != dots) child.setVisibility((child == view) == (page != null) ? View.VISIBLE : View.GONE);
        }
        drawDots();
        if (page == null) resized.run(); else draw();
    }

    private void drawDots() {
        dots.removeAllViews();
        dots.setVisibility(paging() ? View.VISIBLE : View.GONE);
        for (LiveRules.Kind page : pages) {
            View dot = new View(ctx);
            GradientDrawable bg = new GradientDrawable();
            bg.setColor(page == kind ? 0xE6FFFFFF : 0x40FFFFFF);
            bg.setCornerRadius(dp(99));
            dot.setBackground(bg);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(dp(page == kind ? 18 : 6), dp(6));
            lp.leftMargin = lp.rightMargin = dp(3);
            dots.addView(dot, lp);
        }
    }

    /** L'îlot est refermé : le lecteur reprend sa place. */
    void hide() {
        if (!session) return;
        session = false;
        pages.clear();
        kind = null;
        item = null;
        view.removeCallbacks(tick);
        box.animate().cancel();
        box.setTranslationX(0);
        dots.setVisibility(View.GONE);
        for (int i = 0; i < box.getChildCount(); i++) {
            View child = box.getChildAt(i);
            if (child != dots) child.setVisibility(child == view ? View.GONE : View.VISIBLE);
        }
    }

    /** Ce qui se passe a changé (pause, nouvelle distance, torche éteinte…). */
    void update() {
        if (!session) return;
        // Quelque chose a commencé entre-temps : sa page s'ajoute, avant la musique.
        for (LiveRules.Kind k : Live.kinds()) if (!pages.contains(k)) pages.add(pages.contains(null) ? pages.size() - 1 : pages.size(), k);
        // Fini : sa page part. Sauf la torche, qui reste une fois éteinte pour pouvoir la rallumer.
        LiveRules.Kind shownPage = kind;
        int at = pages.indexOf(kind);
        pages.removeIf(k -> k != null && k != LiveRules.Kind.TORCH && Live.find(k) == null);
        if (pages.isEmpty() || (pages.size() == 1 && pages.get(0) == null && shownPage != null)) { close.run(); return; }
        if (!pages.contains(shownPage)) { open(pages.get(Math.min(at, pages.size() - 1))); return; }
        drawDots();
        if (kind == null) { resized.run(); return; }
        item = Live.find(kind);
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
                button(Tr.t(lit ? "Éteindre" : "Allumer"), 0xFFFFD60A, () -> Live.setTorch(!lit));
            } else {
                int count = 0;
                if (n != null && n.actions != null) for (Notification.Action a : n.actions) {
                    if (count == 3 || a.title == null || a.title.length() == 0 || a.actionIntent == null || a.getRemoteInputs() != null) continue;
                    String label = a.title.toString();
                    button(label, label.matches(MAIN) ? color : 0, () -> Live.send(a.actionIntent));
                    count++;
                }
                final Live.Item from = item;
                if (count < 3 && from != null && from.open != null)
                    button(Tr.t("Ouvrir"), kind == LiveRules.Kind.NAVIGATION || kind == LiveRules.Kind.HOTSPOT ? color : 0,
                            () -> { Live.send(from.open); close.run(); });
            }
        }
        resized.run();
    }

    /** Le bouton principal, rempli de la couleur de l'activité (comme sur un iPhone) ; les autres restent gris. */
    private static final String MAIN = "(?i)pause|reprendre|resume|raccrocher|hang ?up|end call|arrêter|stop|terminer";

    /** `fill` : la couleur du bouton principal, ou 0 pour un bouton gris. */
    private void button(String label, int fill, Runnable action) {
        boolean light = fill == 0xFFFFD60A || fill == 0xFFFF9F0A || fill == 0xFF30D158;
        TextView b = text(13, 600, light ? Color.BLACK : Color.WHITE);
        b.setText(label);
        b.setGravity(Gravity.CENTER);
        b.setPadding(dp(3), 0, dp(3), 0);
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(fill == 0 ? 0x1FFFFFFF : fill);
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
