package app.aurare.island;

import android.animation.ValueAnimator;
import android.app.Notification;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.Icon;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.animation.DecelerateInterpolator;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Le bandeau de l'îlot ouvert : des pages côte à côte, qui suivent le doigt, dans la même bulle.
 * De gauche à droite : les notifications, le lecteur (la page de départ), l'agenda, puis ce qui se passe
 * (appel, minuteur, trajet, torche… dans l'ordre d'importance). Les boutons des activités sont ceux de la
 * notification de l'app : Mirror les répète, sans ouvrir l'app.
 * La bulle change de hauteur en même temps que le doigt, et des pilules fixes, tout en bas, disent où on est
 * (une cloche pour les notifications, toujours là).
 */
final class LiveCard {
    private final Context ctx;
    private final FrameLayout island;
    private final LinearLayout music;                  // la page du lecteur : la boîte de l'îlot
    private final java.util.function.BooleanSupplier hasMusic;
    private final Runnable close, moved, refreshNotifs;
    private final Dots dots;
    private final FrameLayout left, right;          // les notifications et l'agenda, chacun dans sa page
    private static final Object MUSIC = "musique", NOTIFS = "notifications", AGENDA = "agenda";
    private final float d;

    /** Une page d'aperçu : ce qu'on voit pour un minuteur, un trajet, la torche… */
    private final class Page {
        final FrameLayout root = new FrameLayout(ctx);
        final ImageView icon = new ImageView(ctx);
        final TextView title = text(17, 700, Color.WHITE), detail = text(14, 500, 0x99FFFFFF), time = text(30, 600, Color.WHITE);
        final LinearLayout buttons = new LinearLayout(ctx);
        final TorchBar bar = new TorchBar(ctx);          // l'intensité de la torche, quand le téléphone la règle
        Live.Item item;
        float fade = 1;
        TextView torchButton;
        GradientDrawable torchBg;
        int torchFill = -1;
        boolean barOn;
        ValueAnimator barAnim;
        String drawn = "";
        final Runnable tick;
        final LiveRules.Kind kind;

        Page(LiveRules.Kind kind) {
            this.kind = kind;
            LinearLayout column = new LinearLayout(ctx);
            column.setOrientation(LinearLayout.VERTICAL);
            LinearLayout head = new LinearLayout(ctx);
            head.setGravity(Gravity.CENTER_VERTICAL);
            icon.setScaleType(ImageView.ScaleType.FIT_CENTER);
            head.addView(icon, new LinearLayout.LayoutParams(dp(56), dp(56)));
            LinearLayout names = new LinearLayout(ctx);
            names.setOrientation(LinearLayout.VERTICAL);
            detail.setMaxLines(3);
            names.addView(title);
            names.addView(detail);
            LinearLayout.LayoutParams nl = new LinearLayout.LayoutParams(0, -2, 1);
            nl.leftMargin = dp(12);
            head.addView(names, nl);
            time.setFontFeatureSettings("tnum");
            LinearLayout.LayoutParams tl = new LinearLayout.LayoutParams(-2, -2);
            tl.leftMargin = dp(8);
            head.addView(time, tl);
            column.addView(head, new LinearLayout.LayoutParams(-1, -2));
            LinearLayout.LayoutParams ql = new LinearLayout.LayoutParams(-1, 0);
            bar.setAlpha(0);
            column.addView(bar, ql);
            // Un bouton qui s'enfonce puis rebondit dépasse un instant de sa case : aucun parent ne doit le couper.
            column.setClipChildren(false);
            buttons.setClipChildren(false);
            root.setClipChildren(false);
            LinearLayout.LayoutParams bl = new LinearLayout.LayoutParams(-1, dp(42));
            bl.topMargin = dp(16);
            column.addView(buttons, bl);
            root.addView(column, new FrameLayout.LayoutParams(-1, -2));
            root.setVisibility(View.INVISIBLE);
            island.addView(root, new FrameLayout.LayoutParams(0, ViewGroupWrap, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
            tick = new Runnable() {
                @Override public void run() {
                    if (!session) return;
                    time.setText(item == null ? "" : item.label());
                    if (item != null && item.when != 0) root.postDelayed(this, item.nextTick());
                }
            };
        }
    }

    private static final int ViewGroupWrap = android.view.ViewGroup.LayoutParams.WRAP_CONTENT;

    private final Map<LiveRules.Kind, Page> made = new HashMap<>();
    private final List<Object> pages = new ArrayList<>();           // MUSIC, NOTIFS, AGENDA, ou une activité
    private boolean session;                // l'îlot est ouvert : le bandeau existe
    private boolean fresh;                  // ouvert par `show` : `open` ne remet pas la page de départ
    private int own;                        // la hauteur du lecteur
    private float pos;                      // la page montrée, à la fraction près pendant un glissé
    private int at;                         // la page où on veut arriver
    private float base;
    private int width = 1;
    private ValueAnimator slide, grow;
    private final List<Object> dying = new ArrayList<>();   // pages d'activités finies, qui s'effacent pendant qu'on revient au lecteur
    private float growH = -1;               // pendant qu'une page change de hauteur toute seule (le bouton change, un texte passe à deux lignes)

    private final NotifsView notifsView;

    LiveCard(Context ctx, FrameLayout island, LinearLayout music, View notifs, NotifsView notifsList, View agenda, Runnable refreshNotifs,
             java.util.function.BooleanSupplier hasMusic, Runnable close, Runnable moved) {
        this.ctx = ctx;
        this.refreshNotifs = refreshNotifs;
        this.island = island;
        this.music = music;
        this.hasMusic = hasMusic;
        this.close = close;
        this.moved = moved;
        d = ctx.getResources().getDisplayMetrics().density;
        topPadNow = dp(44);
        left = side(notifs, Tokens.FIELD_GAP + 16);
        notifsView = notifsList;
        right = side(agenda, 0);
        dots = new Dots(ctx);
        dots.setVisibility(View.INVISIBLE);
        island.addView(dots, new FrameLayout.LayoutParams(-1, dp(12), Gravity.TOP));
    }

    /** Les notifications ou l'agenda : leur vue, posée dans une page de la largeur de l'îlot. */
    private FrameLayout side(View content, float side) {
        FrameLayout page = new FrameLayout(ctx);
        page.addView(content, new FrameLayout.LayoutParams(-1, -1));
        content.setVisibility(View.VISIBLE);
        page.setTag(Math.round(side * d));
        page.setVisibility(View.INVISIBLE);
        island.addView(page, new FrameLayout.LayoutParams(0, 0, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        return page;
    }

    // --- Ce qu'on en sait de l'extérieur -------------------------------------------------------

    /** Le bandeau existe (l'îlot est ouvert). */
    boolean active() { return session; }

    /** Une page d'activité (minuteur, torche…) est devant. */
    boolean on() { return session && kindAt(Math.round(pos)) != null; }

    /** Plusieurs pages : un glissé de côté passe de l'une à l'autre. */
    boolean paging() { return session && pages.size() > 1; }

    /** On n'est pas sur le lecteur (notifications, agenda ou activité) : haut et bas y défilent leur propre liste. */
    boolean away() {
        int m = pages.indexOf(MUSIC);
        return session && m >= 0 && Math.abs(pos - m) > .02f;
    }

    private LiveRules.Kind kindAt(int i) { return i < 0 || i >= pages.size() || !(pages.get(i) instanceof LiveRules.Kind) ? null : (LiveRules.Kind) pages.get(i); }

    /** Retour au lecteur, sans animation : l'îlot se referme, une notification arrive, un fichier est glissé. */
    void reset() {
        if (!session) return;
        if (slide != null) slide.cancel();
        int m = pages.indexOf(MUSIC);
        if (m < 0) return;
        at = m;
        pos = m;
        sync();
    }

    /** L'îlot s'ouvre (sur le lecteur), sauf si `show` l'a déjà ouvert sur une activité. */
    void open() {
        if (fresh) { fresh = false; return; }
        show(null);
    }

    // --- Ouvrir, fermer ------------------------------------------------------------------------

    /** Ouvre le bandeau, sur le lecteur, ou sur l'activité `what` si elle est donnée. */
    void show(Live.Item what) {
        session = true;
        fresh = what != null;
        pages.clear();
        // (les notifications se lisent dans le volet d'Android, comme sur iPhone : pas de page à gauche sur le téléphone)
        if (what == null || hasMusic.getAsBoolean()) pages.add(MUSIC);
        pages.add(AGENDA);
        for (LiveRules.Kind k : Live.kinds()) pages.add(k);
        if (what != null && !pages.contains(what.kind)) pages.add(what.kind);
        at = Math.max(pages.indexOf(what == null ? MUSIC : what.kind), 0);
        pos = at;
        growH = -1;
        if (what == null) refreshNotifs.run();
        for (Object k : pages) if (k instanceof LiveRules.Kind) drawPage(page((LiveRules.Kind) k), true);
        sync();
    }

    /** L'îlot est refermé : le lecteur reprend sa place. */
    void hide() {
        if (!session) return;
        session = false;
        fresh = false;
        if (slide != null) slide.cancel();
        if (grow != null) grow.cancel();
        for (Page p : made.values()) { p.root.removeCallbacks(p.tick); p.root.setVisibility(View.INVISIBLE); }
        pages.clear();
        music.setTranslationX(0);
        music.setVisibility(View.VISIBLE);
        left.setVisibility(View.INVISIBLE);
        right.setVisibility(View.INVISIBLE);
        dots.setVisibility(View.INVISIBLE);
    }

    private Page page(LiveRules.Kind kind) {
        Page p = made.get(kind);
        if (p == null) made.put(kind, p = new Page(kind));
        return p;
    }

    /** Ce qui se passe a changé (pause, nouvelle distance, torche éteinte…). */
    void update() {
        if (!session) return;
        Object shownPage = at >= 0 && at < pages.size() ? pages.get(at) : MUSIC;
        // Fini : sa page part (sauf la torche, qui reste éteinte pour pouvoir la rallumer). Si on la regarde, elle s'efface
        // en douceur pendant qu'on glisse vers le lecteur ; sinon elle part tout de suite.
        boolean changed = false, leaving = false;
        LiveRules.Kind urgent = null;          // un appel ou un minuteur qui sonne arrive : on y va tout de suite
        for (int i = pages.size() - 1; i >= 0; i--) {
            Object k = pages.get(i);
            if (!(k instanceof LiveRules.Kind) || k == LiveRules.Kind.TORCH || Live.find((LiveRules.Kind) k) != null || dying.contains(k)) continue;
            if (k == shownPage && pages.contains(MUSIC)) { dying.add(k); leaving = true; }
            else { pages.remove(i); changed = true; }
        }
        for (LiveRules.Kind k : Live.kinds()) if (!pages.contains(k)) {
            int to = pages.size();
            for (int i = 0; i < pages.size(); i++) if (pages.get(i) instanceof LiveRules.Kind && ((LiveRules.Kind) pages.get(i)).ordinal() > k.ordinal()) { to = i; break; }
            pages.add(to, k);
            changed = true;
            if (k == LiveRules.Kind.ALARM || k == LiveRules.Kind.CALL) urgent = k;
        }
        int to = pages.indexOf(shownPage);
        if (to < 0) {                       // la page où on était est partie, sans lecteur pour la remplacer
            to = pages.indexOf(MUSIC);
            if (to < 0) { close.run(); return; }
            changed = true;
        }
        if (dying.isEmpty() && (to != at || changed)) { at = to; if (slide != null) slide.cancel(); pos = at; }
        else if (!dying.isEmpty()) at = to;
        for (Object k : pages) if (k instanceof LiveRules.Kind && !dying.contains(k)) drawPage(page((LiveRules.Kind) k), false);
        if (leaving) leave();
        else if (urgent != null && !dying.contains(urgent)) goTo(pages.indexOf(urgent));
        sync();
    }

    private void goTo(int index) {
        if (index < 0) return;
        if (slide != null) slide.cancel();
        at = index;
        slide = ValueAnimator.ofFloat(pos, index);
        slide.setDuration(380);
        slide.setInterpolator(new DecelerateInterpolator(1.8f));
        slide.addUpdateListener(a -> { pos = (Float) a.getAnimatedValue(); sync(); });
        slide.start();
    }

    /** Glisse vers le lecteur ; la page finie s'efface en chemin, puis disparaît de la liste. */
    private void leave() {
        int m = pages.indexOf(MUSIC);
        if (slide != null) slide.cancel();
        at = m;
        slide = ValueAnimator.ofFloat(pos, m);
        slide.setDuration(420);
        slide.setInterpolator(new DecelerateInterpolator(1.6f));
        slide.addUpdateListener(a -> { pos = (Float) a.getAnimatedValue(); sync(); });
        slide.addListener(new android.animation.AnimatorListenerAdapter() {
            private boolean cancelled;
            @Override public void onAnimationCancel(android.animation.Animator animation) { cancelled = true; }
            @Override public void onAnimationEnd(android.animation.Animator animation) {
                if (cancelled || !session) return;
                pages.removeAll(dying);
                dying.clear();
                at = pages.indexOf(MUSIC);
                pos = at;
                sync();
            }
        });
        slide.start();
    }

    // --- Le glissé -----------------------------------------------------------------------------

    void begin(int w) {
        if (slide != null) slide.cancel();
        refreshNotifs.run();
        width = Math.max(w, 1);
        base = pos;
    }

    /** Au bout, on peut encore tirer : ça résiste et ça s'étire, puis ça rebondit au lâcher. */
    void drag(float dx) {
        float raw = base - dx / width, max = pages.size() - 1;
        pos = raw < 0 ? raw * .28f : raw > max ? max + (raw - max) * .28f : raw;
        sync();
    }

    /** De combien on dépasse le bout (0 au repos). */
    private float over() { return pos < 0 ? -pos : Math.max(pos - (pages.size() - 1), 0); }

    private void stretch(View v, float scale) {
        float o = over();
        v.setScaleX(scale * (1 + o * .3f));
        v.setPivotX(o == 0 ? width / 2f : pos < 0 ? -v.getTranslationX() : width - v.getTranslationX());
    }

    void release(float dx) {
        if (Math.abs(dx) > Math.min(width * .25f, 56 * d)) at = Math.max(0, Math.min(pages.size() - 1, at + (dx < 0 ? 1 : -1)));
        if (slide != null) slide.cancel();
        boolean bounce = over() > 0;
        slide = ValueAnimator.ofFloat(pos, at);
        slide.setDuration(bounce ? 520 : 340);
        slide.setInterpolator(bounce ? new android.view.animation.OvershootInterpolator(2.6f) : new DecelerateInterpolator(1.8f));
        slide.addUpdateListener(a -> { pos = (Float) a.getAnimatedValue(); sync(); });
        slide.start();
    }

    // --- Dessin --------------------------------------------------------------------------------

    /** La hauteur de la boîte : celle de la page, ou entre deux pages pendant qu'on glisse. `m` : celle du lecteur. */
    int height(int m) {
        own = m;
        if (growH >= 0) return Math.round(growH);
        float cp = Math.max(0, Math.min(pos, pages.size() - 1));
        int a = (int) Math.floor(cp), b = Math.min(a + 1, pages.size() - 1);
        float t = cp - a;
        return Math.round(heightOf(a, m) * (1 - t) + heightOf(b, m) * t);
    }

    private int topPadNow;          // le haut des pages au dernier tracé

    /** Les notifications : plus hautes que le lecteur, pour montrer 3 ou 4 lignes (Mac : pareil). */
    private int notifsHeight(int m) {
        int want = notifsView == null ? 0 : notifsView.wantedPx(Math.max(width, dp(200)) - 2 * ((Integer) left.getTag()));
        return want == 0 ? m : Math.max(m, topPadNow - dp(4) + want + bottomPad());
    }

    private int heightOf(int i, int m) {
        if (i >= 0 && i < pages.size() && pages.get(i) == NOTIFS) return notifsHeight(m);
        LiveRules.Kind k = kindAt(i);
        if (k == null) return m;
        Page p = page(k);
        p.root.measure(View.MeasureSpec.makeMeasureSpec(width(), View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
        return p.root.getMeasuredHeight();
    }

    private int width() { return Math.min(dp(IslandBase.OPEN_W), ctx.getResources().getDisplayMetrics().widthPixels - dp(44)); }

    /** Le bas de la boîte : plus haut qu'à l'ordinaire quand les pilules y sont. */
    int bottomPad() { return paging() ? dp(30) : dp(IslandBase.SIDE); }

    /** Les pages, à leur place et à leur taille ; `h` : la hauteur de la boîte en ce moment (pour les pilules). */
    void layout(int w, int h, int topPad, float alpha, float scale) {
        width = Math.max(w, 1);
        topPadNow = topPad;
        for (FrameLayout page : new FrameLayout[]{left, right}) {
            int side = (Integer) page.getTag();
            page.setPadding(side, topPad - dp(4), side, bottomPad());
            android.view.ViewGroup.LayoutParams lp = page.getLayoutParams();
            int tall = page == left ? notifsHeight(own) : own;
            if (lp.width != w || lp.height != tall) { lp.width = w; lp.height = tall; page.setLayoutParams(lp); }
            page.setAlpha(alpha);
            page.setPivotY(0);
            stretch(page, 1);
        }
        for (Page p : made.values()) {
            android.view.ViewGroup.LayoutParams lp = p.root.getLayoutParams();
            if (lp.width != w) { lp.width = w; p.root.setLayoutParams(lp); }
            p.root.setPadding(dp(IslandBase.SIDE), topPad, dp(IslandBase.SIDE), bottomPad());
            p.root.setAlpha(alpha * p.fade);
            p.root.setPivotY(0);
            p.root.setScaleY(scale);
            stretch(p.root, scale);
        }
        dots.setAlpha(alpha);
        dots.setTranslationY(h - dp(21));
        dots.setPivotX(w / 2f);
        dots.setPivotY(0);
    }

    /** Remet chaque page à sa place d'après `pos`, et redonne sa hauteur à la bulle. Appelé à chaque image du glissé. */
    void sync() {
        if (!session) return;
        place();
        moved.run();
    }

    /** Les pages seulement, sans toucher à la bulle (appelé par elle). */
    void place() {
        if (!session) return;
        for (Page p : made.values()) {
            int i = pages.indexOf(p.kind);
            float off = i - pos;
            boolean near = i >= 0 && Math.abs(off) < 1;
            p.root.setTranslationX(off * width);
            p.root.setVisibility(near ? View.VISIBLE : View.INVISIBLE);
            p.fade = dying.contains(p.kind) ? Math.max(0, 1 - Math.abs(off) * 1.6f) : 1;
        }
        int m = pages.indexOf(MUSIC);
        if (m >= 0) { music.setTranslationX((m - pos) * width); music.setVisibility(Math.abs(m - pos) < 1 ? View.VISIBLE : View.INVISIBLE); }
        else music.setVisibility(View.INVISIBLE);
        int n = pages.indexOf(NOTIFS), a = pages.indexOf(AGENDA);
        left.setTranslationX((n - pos) * width);
        left.setVisibility(n >= 0 && Math.abs(n - pos) < 1 ? View.VISIBLE : View.INVISIBLE);
        right.setTranslationX((a - pos) * width);
        right.setVisibility(a >= 0 && Math.abs(a - pos) < 1 ? View.VISIBLE : View.INVISIBLE);
        boolean[] bell = new boolean[pages.size()];
        for (int i = 0; i < bell.length; i++) bell[i] = pages.get(i) == NOTIFS;
        dots.set(bell, pos);
        dots.setVisibility(paging() ? View.VISIBLE : View.INVISIBLE);
    }

    private void drawPage(Page p, boolean fresh) {
        item(p);
        Notification n = p.item == null ? null : p.item.note;
        String name, line = "";
        int color;
        String symbol;
        switch (p.kind) {
            case CALL: name = "Appel"; symbol = "sym_phone_fill"; color = 0xFF30D158; break;
            case ALARM: name = "Minuteur terminé"; symbol = "sym_timer"; color = 0xFFFF453A; break;
            case TIMER: name = "Minuteur"; symbol = "sym_timer"; color = 0xFFFF9F0A; break;
            case STOPWATCH: name = "Chrono"; symbol = "sym_stopwatch_fill"; color = 0xFFFF9F0A; break;
            case RECORD: name = "Enregistrement"; symbol = "sym_record_circle"; color = 0xFFFF453A; break;
            case NAVIGATION: name = "Itinéraire"; symbol = "sym_location_north_fill"; color = 0xFF0A84FF; break;
            case HOTSPOT: name = "Partage de connexion"; symbol = "sym_personalhotspot"; color = 0xFF30D158; break;
            default:
                name = "Lampe torche";
                symbol = "sym_flashlight_on_fill";
                color = p.item == null ? 0x99FFFFFF : 0xFFFFD60A;
                line = Tr.t(p.item == null ? "Éteinte" : "Allumée");
        }
        name = Tr.t(name);
        if (n != null) {
            CharSequence t = n.extras.getCharSequence(Notification.EXTRA_TITLE), x = n.extras.getCharSequence(Notification.EXTRA_TEXT);
            // Un trajet : la distance en titre, la rue dessous. Un appel : la personne.
            boolean named = p.kind == LiveRules.Kind.NAVIGATION || p.kind == LiveRules.Kind.CALL || p.kind == LiveRules.Kind.RECORD
                    || (p.kind == LiveRules.Kind.ALARM && t != null && !t.toString().matches("(?i)minuteur|timer"));
            if (named && t != null && t.length() > 0) name = t.toString();
            if (p.kind != LiveRules.Kind.TIMER && p.kind != LiveRules.Kind.STOPWATCH && x != null) line = x.toString();
            // Un trajet : la ligne d'arrivée (heure, durée, distance restante) que Maps met en sous-texte.
            CharSequence sub = n.extras.getCharSequence(Notification.EXTRA_SUB_TEXT);
            if (p.kind == LiveRules.Kind.NAVIGATION && sub != null && sub.length() > 0) line = line.isEmpty() ? sub.toString() : line + "\n" + sub;
        }
        p.title.setText(name);
        p.title.setSingleLine(p.kind != LiveRules.Kind.NAVIGATION);
        p.detail.setText(line);
        p.detail.setVisibility(line.isEmpty() ? View.GONE : View.VISIBLE);
        p.time.setVisibility(p.kind == LiveRules.Kind.NAVIGATION || p.kind == LiveRules.Kind.ALARM || p.kind == LiveRules.Kind.TORCH || p.kind == LiveRules.Kind.HOTSPOT ? View.GONE : View.VISIBLE);
        p.time.setTextColor(color);
        p.root.removeCallbacks(p.tick);
        p.tick.run();

        // Maps dessine la flèche de la manœuvre dans la grande icône de sa notification.
        Icon arrow = p.kind == LiveRules.Kind.NAVIGATION && n != null ? n.getLargeIcon() : null;
        Drawable picture = arrow == null ? null : arrow.loadDrawable(ctx);
        GradientDrawable round = new GradientDrawable();
        round.setShape(GradientDrawable.OVAL);
        round.setColor((color & 0x00FFFFFF) | 0x2E000000);
        p.icon.setBackground(round);
        if (picture == null) {
            picture = ctx.getDrawable(ctx.getResources().getIdentifier(symbol, "drawable", ctx.getPackageName())).mutate();
            picture.setTint(color);
            p.icon.setPadding(dp(15), dp(15), dp(15), dp(15));
        } else p.icon.setPadding(dp(8), dp(8), dp(8), dp(8));
        p.icon.setImageDrawable(picture);

        // Les boutons ne sont refaits que s'ils changent : sinon un doigt posé dessus serait perdu.
        StringBuilder sig = new StringBuilder(p.kind.name());
        if (p.kind != LiveRules.Kind.TORCH) sig.append(p.item == null);
        if (n != null && n.actions != null) for (Notification.Action a : n.actions) sig.append('|').append(a.title);
        if (p.kind == LiveRules.Kind.TORCH) {
            boolean lit = p.item != null;
            if (!sig.toString().equals(p.drawn)) {
                p.drawn = sig.toString();
                p.buttons.removeAllViews();
                p.torchFill = -1;
                p.torchButton = button(p, "", 0, () -> Live.setTorch(Live.find(LiveRules.Kind.TORCH) == null));
                p.torchBg = (GradientDrawable) p.torchButton.getBackground();
            }
            torchLook(p, lit, !fresh);
            int steps = Live.torchSteps();
            boolean show = lit && steps > 1;
            if (show) p.bar.set(Live.torchLevel(), steps, Live::setTorchLevel);
            showBar(p, show, !fresh);
        } else if (p.kind == LiveRules.Kind.ALARM) {
            if (!sig.toString().equals(p.drawn)) {
                p.drawn = sig.toString();
                p.buttons.removeAllViews();
                // L'Horloge n'offre ces boutons que dans sa bannière : on les touche pour la personne. Sinon, on ouvre l'app.
                final Live.Item from = p.item;
                button(p, Tr.t("Arrêter"), 0xFFFF453A, () -> {
                    IslandService s = IslandService.instance;
                    if (s == null || !s.press("^(ignorer|dismiss|arrêter|stop|fermer)")) { if (from != null) Live.send(from.open); }
                });
                button(p, Tr.t("Redémarrer"), 0, () -> {
                    IslandService s = IslandService.instance;
                    if (s != null) s.press("(red[ée]mar|restart|reporter|snooze|répéter)");
                });
            }
        } else if (!sig.toString().equals(p.drawn)) {
            p.drawn = sig.toString();
            p.buttons.removeAllViews();
            List<Notification.Action> shown = new ArrayList<>();
            if (n != null && n.actions != null) for (Notification.Action a : n.actions)
                if (a.title != null && a.title.length() > 0 && a.actionIntent != null && a.getRemoteInputs() == null) shown.add(a);
            // Toujours dans le même ordre : annuler, pause / reprendre, puis le reste (arrêter…).
            shown.sort((x, y) -> rank(x.title.toString()) - rank(y.title.toString()));
            int count = 0;
            for (Notification.Action a : shown) {
                if (count == 3) break;
                String label = a.title.toString();
                boolean cancel = label.matches(CANCEL);
                int fill = cancel ? 0xFFFF453A : label.matches(MAIN) ? (p.kind == LiveRules.Kind.RECORD ? 0xFFFFFFFF : color) : 0;
                // Annuler un enregistrement fait demander confirmation par l'app, en bas de l'écran : l'îlot s'efface pour la laisser à portée.
                boolean away = cancel && p.kind == LiveRules.Kind.RECORD;
                button(p, label, fill, () -> { Live.send(a.actionIntent); if (away) close.run(); });
                count++;
            }
            final Live.Item from = p.item;
            if (count < 3 && from != null && from.open != null)
                button(p, Tr.t("Ouvrir"), p.kind == LiveRules.Kind.NAVIGATION || p.kind == LiveRules.Kind.HOTSPOT ? color : 0,
                        () -> { Live.send(from.open); close.run(); });
            if (!fresh) animateHeight();
        }
    }

    /** L'ordre des boutons : annuler d'abord, puis pause / reprendre, puis le reste. */
    private static int rank(String label) { return label.matches(CANCEL) ? 0 : label.matches("(?i).*(pause|reprendre|resume).*") ? 1 : 2; }

    /** La barre d'intensité entre ou sort en douceur : sa hauteur, son voile, et la bulle qui suit. */
    private void showBar(Page p, boolean show, boolean animate) {
        if (show == p.barOn) return;
        p.barOn = show;
        if (p.barAnim != null) p.barAnim.cancel();
        final LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) p.bar.getLayoutParams();
        final float from = p.bar.getAlpha();
        final int h = dp(34), top = dp(12), startH = lp.height, startTop = lp.topMargin;
        final int endH = show ? h : 0, endTop = show ? top : 0;
        p.barAnim = ValueAnimator.ofFloat(0, 1);
        p.barAnim.setDuration(animate ? 280 : 0);
        p.barAnim.setInterpolator(new DecelerateInterpolator());
        p.barAnim.addUpdateListener(a -> {
            float f = (Float) a.getAnimatedValue();
            lp.height = Math.round(startH + (endH - startH) * f);
            lp.topMargin = Math.round(startTop + (endTop - startTop) * f);
            p.bar.setAlpha(from + ((show ? 1 : 0) - from) * f);
            p.bar.setLayoutParams(lp);
            if (session && animate) moved.run();
        });
        p.barAnim.start();
    }

    /** La torche : un seul bouton, qui change de couleur en douceur (plein quand allumée, teinté quand éteinte). */
    private void torchLook(Page p, boolean lit, boolean animate) {
        int fill = lit ? 0xFFFFD60A : 0x40FFD60A, text = lit ? Color.BLACK : 0xFFFFD60A;
        ((TextView) p.torchButton).setText(Tr.t(lit ? "Éteindre" : "Allumer"));
        if (p.torchFill == fill) return;
        final int from = p.torchFill == -1 ? fill : p.torchFill;
        final int fromText = p.torchFill == -1 ? text : (from == 0xFFFFD60A ? Color.BLACK : 0xFFFFD60A);
        p.torchFill = fill;
        ValueAnimator a = ValueAnimator.ofFloat(0, 1);
        a.setDuration(animate ? 260 : 0);
        android.animation.ArgbEvaluator ev = new android.animation.ArgbEvaluator();
        a.addUpdateListener(u -> {
            float f = (Float) u.getAnimatedValue();
            p.torchBg.setColor((Integer) ev.evaluate(f, from, fill));
            p.torchButton.setTextColor((Integer) ev.evaluate(f, fromText, text));
        });
        a.start();
    }

    private void item(Page p) { p.item = Live.find(p.kind); }

    /** Une page a changé de hauteur sans qu'on glisse (un texte passe à deux lignes) : la bulle suit en douceur. */
    private void animateHeight() {
        if (!session) return;
        int from = height(music.getMeasuredHeight()), to;
        growH = -1;
        to = height(music.getMeasuredHeight());
        if (from == to) return;
        if (grow != null) grow.cancel();
        grow = ValueAnimator.ofFloat(from, to);
        grow.setDuration(220);
        grow.setInterpolator(new DecelerateInterpolator());
        grow.addUpdateListener(a -> { growH = (Float) a.getAnimatedValue(); moved.run(); });
        grow.addListener(new android.animation.AnimatorListenerAdapter() {
            @Override public void onAnimationEnd(android.animation.Animator animation) { growH = -1; moved.run(); }
        });
        grow.start();
    }

    /** Le bouton principal, rempli de la couleur de l'activité (comme sur un iPhone) ; les autres restent gris. */
    private static final String CANCEL = "(?i).*(annuler|cancel|quitter|exit|supprimer|delete|abandon|discard).*";
    private static final String MAIN = "(?i)pause|reprendre|resume|raccrocher|hang ?up|end call|arrêter|stop|terminer";

    /** `fill` : la couleur du bouton principal, ou 0 pour un bouton gris. */
    private TextView button(Page p, String label, int fill, Runnable action) {
        boolean light = fill == 0xFFFFD60A || fill == 0xFFFF9F0A || fill == 0xFF30D158 || fill == 0xFFFFFFFF;
        boolean tinted = (fill >>> 24) != 0 && (fill >>> 24) != 0xFF;
        TextView b = text(13, 600, tinted ? (fill | 0xFF000000) : light ? Color.BLACK : Color.WHITE);
        b.setText(label);
        b.setGravity(Gravity.CENTER);
        // Un libellé long (« Quitter la navigation ») rétrécit plutôt que de toucher les bords du bouton.
        b.setPadding(dp(10), 0, dp(10), 0);
        b.setAutoSizeTextTypeUniformWithConfiguration(9, 13, 1, TypedValue.COMPLEX_UNIT_SP);
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(fill == 0 ? 0x1FFFFFFF : fill);
        bg.setCornerRadius(dp(99));
        b.setBackground(bg);
        b.setOnClickListener(v -> action.run());
        // Un appui s'enfonce un peu et revient en rebondissant (la touche reste ensuite un vrai clic).
        b.setOnTouchListener((v, e) -> {
            int a = e.getActionMasked();
            if (a == android.view.MotionEvent.ACTION_DOWN) v.animate().scaleX(.94f).scaleY(.94f).alpha(.78f).setDuration(90).setInterpolator(new DecelerateInterpolator()).start();
            else if (a == android.view.MotionEvent.ACTION_UP || a == android.view.MotionEvent.ACTION_CANCEL)
                v.animate().scaleX(1).scaleY(1).alpha(1).setDuration(300).setInterpolator(new android.view.animation.OvershootInterpolator(3f)).start();
            return false;
        });
        // Plus de place aux libellés longs.
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, -1, 1f + Math.max(0, label.length() - 9) / 10f);
        if (p.buttons.getChildCount() > 0) lp.leftMargin = dp(8);
        p.buttons.addView(b, lp);
        return b;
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

    /** L'intensité de la torche : une barre à crans qu'on touche ou qu'on tire, jaune comme la torche. */
    private final class TorchBar extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private int level = 1, steps = 1;
        private java.util.function.IntConsumer change;
        private boolean dragging;

        TorchBar(Context c) { super(c); }

        void set(int level, int steps, java.util.function.IntConsumer change) {
            this.change = change;
            this.steps = steps;
            if (!dragging) this.level = level;
            invalidate();
        }

        @Override protected void onDraw(Canvas c) {
            float h = dp(10), top = (getHeight() - h) / 2f, w = getWidth();
            paint.setColor(0x24FFFFFF);
            c.drawRoundRect(0, top, w, top + h, h, h, paint);
            paint.setColor(0xFFFFD60A);
            c.drawRoundRect(0, top, h + (w - h) * (level - 1) / Math.max(steps - 1, 1), top + h, h, h, paint);
        }

        @Override public boolean onTouchEvent(android.view.MotionEvent e) {
            int a = e.getActionMasked();
            if (a == android.view.MotionEvent.ACTION_DOWN) { dragging = true; getParent().requestDisallowInterceptTouchEvent(true); }
            if (a == android.view.MotionEvent.ACTION_UP || a == android.view.MotionEvent.ACTION_CANCEL) { dragging = false; return true; }
            int next = 1 + Math.round(Math.max(0, Math.min(1, e.getX() / Math.max(getWidth(), 1))) * (steps - 1));
            if (next != level) {
                level = next;
                invalidate();
                if (change != null) change.accept(next);
                performHapticFeedback(android.view.HapticFeedbackConstants.CLOCK_TICK);
            }
            return true;
        }
    }

    /** Les petites pilules : la page où on est est allongée, et s'étire avec le doigt. Les notifications : une cloche. */
    private static final class Dots extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final android.graphics.Path path = new android.graphics.Path();
        private final float d;
        private boolean[] bell = new boolean[0];
        private float pos;

        Dots(Context c) {
            super(c);
            d = c.getResources().getDisplayMetrics().density;
        }

        void set(boolean[] b, float p) { bell = b; pos = p; invalidate(); }

        private float widthOf(int i, float near) { return bell[i] ? (9 + 3 * near) * d : (6 + 12 * near) * d; }

        @Override protected void onDraw(Canvas c) {
            float gap = 6 * d, total = (bell.length - 1) * gap;
            for (int i = 0; i < bell.length; i++) total += widthOf(i, Math.max(0, 1 - Math.abs(i - pos)));
            float x = (getWidth() - total) / 2f, mid = getHeight() / 2f;
            for (int i = 0; i < bell.length; i++) {
                float near = Math.max(0, 1 - Math.abs(i - pos)), w = widthOf(i, near);
                paint.setColor(Color.argb(Math.round(64 + 166 * near), 255, 255, 255));
                if (bell[i]) {
                    float s = w, top = mid - s / 2f;
                    path.reset();
                    path.moveTo(x + .08f * s, top + .78f * s);
                    path.quadTo(x + .22f * s, top + .70f * s, x + .22f * s, top + .42f * s);
                    path.cubicTo(x + .22f * s, top + .10f * s, x + .78f * s, top + .10f * s, x + .78f * s, top + .42f * s);
                    path.quadTo(x + .78f * s, top + .70f * s, x + .92f * s, top + .78f * s);
                    path.close();
                    c.drawPath(path, paint);
                    c.drawCircle(x + .5f * s, top + .9f * s, .09f * s, paint);
                } else c.drawRoundRect(new RectF(x, mid - 3 * d, x + w, mid + 3 * d), 3 * d, 3 * d, paint);
                x += w + gap;
            }
        }
    }
}
