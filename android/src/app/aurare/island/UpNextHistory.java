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
/** « À suivre », étage 2 : « Précédemment » et les cartes d'albums. */
abstract class UpNextHistory extends UpNextBase {
    UpNextHistory(Context context, Host h) { super(context, h); }


    void disarmClear() {
        main.removeCallbacks(disarm);
        empties.setTag(false);
        empties.setText(Tr.t("Vider"));
        empties.setTextColor(0x66FFFFFF);
    }

    View fade(boolean top) {
        View v = new View(ctx);
        v.setBackground(new GradientDrawable(top ? GradientDrawable.Orientation.TOP_BOTTOM : GradientDrawable.Orientation.BOTTOM_TOP,
                new int[]{Color.BLACK, 0x00000000}));
        v.setAlpha(0);
        v.setClickable(false);
        return v;
    }

    /** Un titre de section qui reste collé en haut de la liste : opaque, et dessiné par-dessus les lignes. */
    void pin(View header) {
        header.setBackgroundColor(Color.BLACK);
        header.setTranslationZ(dp(12));
        header.setOutlineProvider(null);
    }

    /** Opacité des dégradés selon l'endroit où la liste a défilé (pleine à 20 dp du bord). */
    void fades() {
        lookBack();
        View content = scroll.getChildAt(0);
        int max = Math.max(content.getHeight() - scroll.getHeight(), 0), y = scroll.getScrollY(), away = Math.abs(y - home());
        float edge = dp(20);
        fadeTop.setAlpha(Math.min(Math.min(y, away) / edge, 1f));
        head.setTranslationY(Math.max(0, y - home()));
        if (home() > 0) past.getChildAt(0).setTranslationY(Math.min(y, home() - dp(Tokens.SECTION_HEIGHT)));
        // « À suivre » qui monte vers son titre collé passe devant le dégradé : celui-ci s'arrête à lui.
        int room = y < home() ? Math.max(0, home() - y - dp(Tokens.SECTION_HEIGHT)) : dp(Tokens.FADE_TOP);
        fadeTop.setClipBounds(new android.graphics.Rect(0, 0, scroll.getWidth(), Math.min(room, dp(Tokens.FADE_TOP))));
        fadeBottom.setAlpha(Math.min(Math.max(max - y, 0) / edge, 1f));
        float top = Math.min(away / (float) dp(6), 1f);      // pleine presque tout de suite : à moitié transparente, elle laissait voir la liste derrière
        toTop.setRotation(y < home() ? 180 : 0);
        toTop.setVisibility(top > 0.02f ? View.VISIBLE : View.INVISIBLE);
        toTop.setAlpha(top);
    }

    /** En remontant vers « Précédemment », la fenêtre grandit avec le doigt, au pixel (5 lignes au plus), et redescend avec lui. Jamais à l'ouverture. */
    float extraDp;
    boolean settled;

    private void lookBack() {
        int y = scroll.getScrollY(), home = home();
        if (home > 0 && y >= home - dp(1)) settled = true;
        float want = 0;
        if (settled && home > 0) want = Math.min(Math.max((home - y - dp(Tokens.SECTION_HEIGHT)) / density, 0), Math.min(pastHere().size(), 5) * ROW);
        if (Math.abs(want - extraDp) < 0.5f && !(want == 0 && extraDp != 0)) return;
        extraDp = want;
        main.post(() -> { int h = heightPx(); if (h != lastHeight) { lastHeight = h; host.resized(); } });
    }

    void look(int[] c) { colors = c; }

    /** Sous « À suivre », la liste s'ouvre là : l'historique est au-dessus. */
    int home() { return past.getVisibility() == View.VISIBLE ? past.getHeight() : 0; }

    /** D'où vient un titre : « deezer », « music », « youtube »… Le même mot que sur le Mac. */
    static String sourceKey(String app) {
        String id = app == null ? "" : app.toLowerCase();
        for (String name : new String[]{"deezer", "spotify", "tidal", "youtube"}) if (id.contains(name)) return name;
        if (id.contains("apple") || id.equals("music") || id.equals("musique")) return "music";
        return id;
    }

    /** L'historique de la source qui joue : ce qu'on a écouté ailleurs ne s'y mélange pas. */
    List<Song> pastHere() {
        List<Song> out = new ArrayList<>();
        for (Song s : history) if (s.key.startsWith("history:" + heardSource + "|")) out.add(s);
        return out;
    }

    /** Note le titre qu'on quitte. Un titre zappé en moins de 15 s ne compte pas. */
    void heard(String t, String by, String app) {
        if (t == null || t.equals(heardTitle)) return;
        long now = android.os.SystemClock.elapsedRealtime();
        boolean redraw = false;
        if (!heardTitle.isEmpty() && now - heardSince >= 15000) {
            Song left = past(heardTitle, heardArtist, heardSource);
            history.removeIf(s -> s.key.equals(left.key));
            history.add(left);
            List<Song> same = pastHere();
            if (same.size() > 30) history.remove(same.get(0));
            JSONArray save = new JSONArray();
            for (Song s : history) save.put(new JSONArray().put(s.title).put(s.artist).put(s.key.substring(8, s.key.indexOf('|'))));
            ctx.getSharedPreferences("history", 0).edit().putString("songs", save.toString()).apply();
            redraw = true;
        }
        String source = sourceKey(app);
        redraw |= !source.equals(heardSource);
        heardTitle = t;
        heardArtist = by == null ? "" : by;
        heardSource = source;
        heardSince = now;
        if (redraw) main.post(this::draw);
    }

    Song past(String t, String by, String source) {
        Song s = new Song();
        s.key = "history:" + source + "|" + t + "|" + by;
        s.title = t;
        s.artist = by;
        s.art = "";
        return s;
    }

    void loadHistory() {
        try {
            JSONArray saved = new JSONArray(ctx.getSharedPreferences("history", 0).getString("songs", "[]"));
            for (int i = 0; i < saved.length(); i++) {
                JSONArray one = saved.getJSONArray(i);
                if (one.length() > 2) history.add(past(one.optString(0), one.optString(1), one.optString(2)));
            }
        } catch (org.json.JSONException ignored) {
        }
    }

    /** Un titre déjà écouté : le réécouter depuis son album (« play »), ou le remettre dans la file (« first », « last »). On le retrouve par la recherche. */
    void pick(Song s, String what) {
        if (what.equals("first") || what.equals("last")) expect(s, what.equals("last"));
        historyQuery = s.title + " " + s.artist;
        historyTitle = s.title;
        historyPick = what;
        main.removeCallbacks(historyOver);
        main.postDelayed(historyOver, 12000);
        try {
            host.send("search", new JSONObject().put("q", historyQuery));
        } catch (Exception ignored) {
        }
    }

    static String plainTitle(String t) {
        return t.toLowerCase().replaceAll("\\(.*?\\)|\\[.*?\\]", "").replaceAll("[^\\p{L}\\p{N}]", "");
    }

    void historyFound(JSONArray items) {
        Song best = null;
        for (int i = 0; items != null && i < items.length(); i++) {
            Song s = song(items.optJSONObject(i));
            if (s.key.startsWith("album:")) continue;
            if (best == null) best = s;
            if (plainTitle(s.title).equals(plainTitle(historyTitle))) { best = s; break; }
        }
        historyQuery = null;
        if (best == null) return;
        // Réécouter remplace ce qui jouait : glissé dans la file en cours, il restait suivi de l'album d'avant.
        if (!historyPick.equals("first") && !historyPick.equals("last")) { launch(best, historyPick.equals("mix") ? "mix" : "album"); return; }
        try {
            host.send("queue_add", new JSONObject().put("key", best.key).put("last", historyPick.equals("last")));
        } catch (Exception ignored) {
        }
    }

    void drawPast(boolean show) {
        boolean was = past.getVisibility() == View.VISIBLE && past.getChildCount() > 0;
        List<Song> here = show ? pastHere() : new ArrayList<>();
        String stamp = here.isEmpty() ? "" : here.get(here.size() - 1).key + here.size();
        if (stamp.equals(past.getTag())) return;
        past.setTag(stamp);
        past.removeAllViews();
        past.setVisibility(here.isEmpty() ? View.GONE : View.VISIBLE);
        if (!here.isEmpty()) {
            TextView label = text(Tokens.SECTION, 0x99FFFFFF, Tr.t("Précédemment"));
            label.setTypeface(Type.of(ctx, 600));
            label.setGravity(Gravity.CENTER_VERTICAL);
            label.setPadding(dp(8), 0, dp(8), 0);
            pin(label);
            past.addView(label, new LinearLayout.LayoutParams(-1, dp(Tokens.SECTION_HEIGHT)));
            for (Song s : here) past.addView(row(s, true), new LinearLayout.LayoutParams(-1, dp(ROW)));
        }
        // Ce qui était au-dessus vient de changer de hauteur : on reste sur « À suivre ».
        past.post(() -> scroll.post(() -> { scroll.scrollTo(0, home()); fades(); }));
    }

    GradientDrawable round(int color) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.OVAL);
        d.setColor(color);
        return d;
    }

    ImageView cover(float radius) {
        ImageView cover = new ImageView(ctx);
        cover.setScaleType(ImageView.ScaleType.CENTER_CROP);
        cover.setBackgroundColor(0x1FFFFFFF);
        cover.setClipToOutline(true);
        cover.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View v, Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), radius); }
        });
        return cover;
    }

    View albumCards(List<Song> albums) {
        // Défilement libre sous le doigt ; l'aimant ne joue qu'une fois lâché, comme sur le Mac.
        android.widget.HorizontalScrollView strip = new android.widget.HorizontalScrollView(ctx) {
            boolean flung;
            float fromX, fromY;

            @Override public void fling(int velocity) {
                flung = true;
                smoothScrollTo(snapped(this, getScrollX() + velocity * .12f), 0);
            }

            @Override public boolean onTouchEvent(MotionEvent e) {
                int action = e.getActionMasked();
                if (action == MotionEvent.ACTION_DOWN) flung = false;
                boolean done = super.onTouchEvent(e);
                if ((action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) && !flung) smoothScrollTo(snapped(this, getScrollX()), 0);
                return done;
            }

            @Override public boolean dispatchTouchEvent(MotionEvent e) {
                // Le doigt est aux albums : ni la liste ni l'îlot ne prennent un geste de côté. Un geste vers le haut ou le bas
                // est rendu à la liste : clavier ouvert, les pochettes occupent presque tout ce qu'on peut toucher.
                if (e.getActionMasked() == MotionEvent.ACTION_DOWN) {
                    fromX = e.getRawX(); fromY = e.getRawY();
                    getParent().requestDisallowInterceptTouchEvent(true);
                } else if (e.getActionMasked() == MotionEvent.ACTION_MOVE) {
                    float dx = Math.abs(e.getRawX() - fromX), dy = Math.abs(e.getRawY() - fromY);
                    if (dy > dp(8) && dy > dx * 1.5f) getParent().requestDisallowInterceptTouchEvent(false);
                }
                return super.dispatchTouchEvent(e);
            }
        };
        strip.setHorizontalScrollBarEnabled(false);
        strip.setOverScrollMode(View.OVER_SCROLL_NEVER);
        LinearLayout line = new LinearLayout(ctx);
        for (Song s : albums) {
            LinearLayout card = new LinearLayout(ctx);
            card.setOrientation(LinearLayout.VERTICAL);
            FrameLayout art = new FrameLayout(ctx);
            boolean person = s.key.startsWith("album:a");      // un artiste : en rond, sa station se lance au toucher
            ImageView cover = cover(person ? dp(CARD) : dp(12));
            art.addView(cover, new FrameLayout.LayoutParams(-1, -1));
            picture(s, cover);
            TextView play = text(11, Color.WHITE, "\u25B6\uFE0E");
            play.setGravity(Gravity.CENTER);
            play.setBackground(round(0x99000000));
            FrameLayout.LayoutParams pl = new FrameLayout.LayoutParams(dp(28), dp(28), Gravity.BOTTOM | Gravity.END);
            pl.rightMargin = pl.bottomMargin = dp(6);
            art.addView(play, pl);
            card.addView(art, new LinearLayout.LayoutParams(dp(CARD), dp(CARD)));
            TextView name = text(12, Color.WHITE, s.title);
            LinearLayout.LayoutParams tl = new LinearLayout.LayoutParams(-1, -2);
            tl.topMargin = dp(5);
            card.addView(name, tl);
            card.addView(text(11, 0x8CFFFFFF, Tr.t(s.artist.replace("Album · ", ""))), new LinearLayout.LayoutParams(-1, -2));
            card.setContentDescription(Tr.t(person ? "Lancer la station" : "Lancer l’album"));
            card.setOnClickListener(v -> launch(s, person ? "mix" : "album"));
            LinearLayout.LayoutParams cl = new LinearLayout.LayoutParams(dp(CARD), -2);
            cl.rightMargin = dp(10);
            line.addView(card, cl);
        }
        strip.addView(line);
        // Les dégradés des bords, avec une flèche : un album de plus ou de moins à chaque toucher.
        FrameLayout box = new FrameLayout(ctx);
        box.setPadding(dp(8), 0, dp(8), 0);      // dehors : rien ne dépasse de la barre de recherche, même en défilant
        box.addView(strip, new FrameLayout.LayoutParams(-1, -1));
        View left = albumEdge(strip, true), right = albumEdge(strip, false);
        box.addView(left, new FrameLayout.LayoutParams(dp(52), dp(CARD), Gravity.START));
        box.addView(right, new FrameLayout.LayoutParams(dp(52), dp(CARD), Gravity.END));
        Runnable sync = () -> {
            int x = strip.getScrollX(), max = line.getWidth() - strip.getWidth();
            appear(left, x > dp(4));
            appear(right, x < max - dp(4));
        };
        strip.setOnScrollChangeListener((v, x, y, ox, oy) -> sync.run());
        line.addOnLayoutChangeListener((v, a, b, c, d, e, f, g, h) -> main.post(sync));
        return box;
    }

    /** L'album le plus proche de `target`, ou le bout de la rangée. */
    int snapped(android.widget.HorizontalScrollView strip, float target) {
        int max = Math.max(0, strip.getChildAt(0).getWidth() - strip.getWidth()), step = dp(CARD + 10);
        if (target > max - step / 2f) return max;
        return Math.min(Math.max(Math.round(target / step) * step, 0), max);
    }

    /** Une flèche de bord arrive et part en fondu. */
    void appear(View edge, boolean on) {
        if (on == Boolean.TRUE.equals(edge.getTag())) return;
        edge.setTag(on);
        edge.animate().cancel();
        if (on) edge.setVisibility(View.VISIBLE);
        edge.animate().alpha(on ? 1 : 0).setDuration(200).withEndAction(on ? null : () -> edge.setVisibility(View.GONE)).start();
    }

    /** Le chevron de la liste, dans un rond gris pour « revenir en haut », seul pour les albums. Comme `RoundChevron` sur le Mac. */
    ImageView chevron(float rotation) {
        ImageView v = new ImageView(ctx);
        v.setImageDrawable(new ChevronDrawable(density));
        v.setScaleType(ImageView.ScaleType.CENTER);
        v.setRotation(rotation);
        v.setBackground(round(0xFF383838));
        return v;
    }

    View albumEdge(android.widget.HorizontalScrollView strip, boolean left) {
        FrameLayout edge = new FrameLayout(ctx);
        edge.setBackground(new GradientDrawable(left ? GradientDrawable.Orientation.LEFT_RIGHT : GradientDrawable.Orientation.RIGHT_LEFT, new int[]{0xD9000000, 0x00000000}));
        ImageView arrow = chevron(left ? -90 : 90);
        arrow.setBackground(null);           // sur les albums : le chevron seul, sans rond
        arrow.setContentDescription(left ? "<" : ">");
        arrow.setOnClickListener(v -> strip.smoothScrollTo(snapped(strip, strip.getScrollX() + (left ? -1 : 1) * dp(CARD + 10)), 0));
        FrameLayout.LayoutParams at = new FrameLayout.LayoutParams(dp(Tokens.TO_TOP), dp(Tokens.TO_TOP), Gravity.CENTER_VERTICAL | (left ? Gravity.START : Gravity.END));
        at.leftMargin = at.rightMargin = dp(4);
        edge.addView(arrow, at);
        edge.setAlpha(0);
        edge.setVisibility(View.GONE);
        return edge;
    }
}
