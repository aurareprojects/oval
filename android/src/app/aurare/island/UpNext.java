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
final class UpNext {
    /** Ce que la page demande à l'îlot. */
    interface Host {
        void send(String type, JSONObject message);
        void art(String path, java.util.function.Consumer<Bitmap> done);
        /** Le clavier a besoin d'une fenêtre qui prend le focus. */
        void typing(boolean on);
        void resized();                 // la liste a changé de hauteur
        void launching(boolean on);     // un mix ou un album se prépare : le lecteur attend aussi
    }

    static final int MAX_ROWS = 5;                    // lignes visibles d'un coup, au-delà on défile
    private static final float ROW = Tokens.ROW;      // dp (les tailles viennent de design/tokens.json)

    private static final class Song {
        String key, title, artist, art;
        boolean manual;
    }

    final LinearLayout view;
    private final Context ctx;
    private final Host host;
    private final float density;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Map<String, Bitmap> pictures = new HashMap<>();
    private final EditText field;
    private final FrameLayout fieldBox;
    private final ImageView clear;
    private final TextView title, empty;
    private final ScrollView scroll;
    private final LinearLayout rows, past;
    private final FrameLayout head;

    private final List<Song> queue = new ArrayList<>(), found = new ArrayList<>();
    private String current = "";
    private boolean canAdd, canMove, canPlay, canLaunch, canRemove;
    private final TextView empties;          // « Vider », à droite du titre
    private final Runnable disarm = this::disarmClear;
    private String app = "";
    private final java.util.Set<String> added = new java.util.HashSet<>();
    private Runnable pending;
    private boolean loading;                 // on attend les résultats : lignes fantômes
    private int[] colors = {Color.WHITE};
    /** L'ordre qu'on vient de donner, tenu quelques secondes : l'app renvoie parfois encore l'ancien. */
    private List<String> hold;
    private long holdUntil;
    private JSONObject held;
    /** Un mix ou un album est en train de se lancer : la liste montre des lignes en attente. */
    private boolean launching;
    private List<String> beforeLaunch;
    private final Runnable launchOver = () -> { if (launching) { setLaunching(false); draw(); } };

    private void setLaunching(boolean on) {
        launching = on;
        host.launching(on);
    }
    private final Runnable holdOver = () -> {
        hold = null;
        if (held != null) applyQueue(held);
    };

    private List<String> tracksOf(List<Song> list) {
        List<String> out = new ArrayList<>();
        for (Song s : list) out.add(trackOf(s.key));
        return out;
    }

    private void holdOrder() {
        hold = tracksOf(queue);
        holdUntil = android.os.SystemClock.elapsedRealtime() + 3500;
        held = null;
        main.removeCallbacks(holdOver);
        main.postDelayed(holdOver, 3500);
    }

    UpNext(Context context, Host h) {
        ctx = context;
        host = h;
        density = context.getResources().getDisplayMetrics().density;
        view = new LinearLayout(ctx);
        view.setOrientation(LinearLayout.VERTICAL);
        view.setClipChildren(false);             // la liste déborde de 8 dp de chaque côté (le noir de ses lignes)

        title = new TextView(ctx);
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, Tokens.SECTION);
        title.setGravity(Gravity.CENTER_VERTICAL);
        title.setTypeface(Type.of(ctx, 600));
        title.setTextColor(0x99FFFFFF);
        title.setText(Tr.t(Tokens.QUEUE_TITLE));
        head = new FrameLayout(ctx);
        head.setPadding(dp(8), 0, dp(8), 0);
        pin(head);
        head.addView(title, new FrameLayout.LayoutParams(-1, -1));
        empties = new TextView(ctx);
        empties.setTextSize(TypedValue.COMPLEX_UNIT_SP, Tokens.SECTION);
        empties.setGravity(Gravity.CENTER_VERTICAL);
        empties.setTypeface(Type.of(ctx, 500));
        empties.setPadding(dp(16), 0, 0, 0);
        empties.setVisibility(View.GONE);
        empties.setOnClickListener(v -> {
            main.removeCallbacks(disarm);
            if (!Boolean.TRUE.equals(v.getTag())) {           // premier toucher : on demande confirmation
                v.setTag(true);
                empties.setText(Tr.t("Confirmer"));
                empties.setTextColor(0xFFFF453A);
                main.postDelayed(disarm, 2500);
                return;
            }
            disarmClear();
            expected.clear();
            host.send("queue_clear", new JSONObject());
            boolean any = false;
            for (Song s : queue) any |= marked(s);
            if (any) { for (int i = queue.size() - 1; i >= 0; i--) if (marked(queue.get(i))) queue.remove(i); }
            else queue.clear();
            closeRow();
            draw();
        });
        head.addView(empties, new FrameLayout.LayoutParams(-2, -1, Gravity.END));

        field = new EditText(ctx);
        field.setHint(Tr.t(Tokens.SEARCH_PLACEHOLDER));
        field.setTypeface(Type.of(ctx, 400));
        field.setHintTextColor(0x66FFFFFF);
        field.setTextColor(Color.WHITE);
        field.setTextSize(TypedValue.COMPLEX_UNIT_SP, Tokens.TITLE);
        field.setSingleLine(true);
        field.setImeOptions(EditorInfo.IME_ACTION_SEARCH);
        field.setPadding(dp(Tokens.SEARCH_ICON + 2 * 10), 0, dp(Tokens.SEARCH_ICON + 2 * 10), 0);   // place pour la loupe et la croix
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(0x1AFFFFFF);
        bg.setCornerRadius(dp(Tokens.FIELD_RADIUS));
        field.setBackground(bg);
        field.setOnFocusChangeListener((v, focus) -> {
            host.typing(focus);
            if (focus) main.postDelayed(() -> ctx.getSystemService(android.view.inputmethod.InputMethodManager.class)
                    .showSoftInput(field, 0), 200);
        });
        field.setOnEditorActionListener((v, action, e) -> {
            ask(0);
            hideKeyboard();
            return true;
        });
        field.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) { }
            @Override public void onTextChanged(CharSequence s, int a, int b, int c) { }
            @Override public void afterTextChanged(Editable s) { clear.setVisibility(s.length() > 0 ? View.VISIBLE : View.GONE); ask(350); typed(); }
        });
        // Le champ avec sa loupe à gauche et, quand on a tapé, sa croix à droite : comme sur le Mac.
        fieldBox = new FrameLayout(ctx);
        fieldBox.addView(field, new FrameLayout.LayoutParams(-1, -1));
        ImageView loupe = new ImageView(ctx);
        loupe.setImageDrawable(new SearchGlyph(density, false));
        loupe.setScaleType(ImageView.ScaleType.CENTER);
        fieldBox.addView(loupe, new FrameLayout.LayoutParams(dp(Tokens.SEARCH_ICON + 20), -1, Gravity.START));
        clear = new ImageView(ctx);
        clear.setImageDrawable(new SearchGlyph(density, true));
        clear.setScaleType(ImageView.ScaleType.CENTER);
        clear.setVisibility(View.GONE);
        clear.setOnClickListener(v -> field.setText(""));
        fieldBox.addView(clear, new FrameLayout.LayoutParams(dp(Tokens.SEARCH_ICON + 20), -1, Gravity.END));
        LinearLayout.LayoutParams fl = new LinearLayout.LayoutParams(-1, dp(FIELD));
        fl.bottomMargin = dp(Tokens.FIELD_GAP);
        view.addView(fieldBox, fl);

        scroll = new ScrollView(ctx) {
            // « À suivre » : un défilement parti d'en dessous s'y arrête ; il faut un second geste pour entrer dans l'historique.
            private int floor;

            @Override public boolean dispatchTouchEvent(MotionEvent e) {
                if (e.getActionMasked() == MotionEvent.ACTION_DOWN) floor = home() > 0 && getScrollY() > home() + dp(2) ? home() : 0;
                return super.dispatchTouchEvent(e);
            }

            @Override protected boolean overScrollBy(int dx, int dy, int x, int y, int rx, int ry, int mx, int my, boolean touch) {
                if (floor > 0 && dy < 0 && y + dy < floor) dy = Math.min(0, floor - y);
                return super.overScrollBy(dx, dy, x, y, rx, ry, mx, my, touch);
            }
        };
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setOverScrollMode(View.OVER_SCROLL_NEVER);
        rows = new LinearLayout(ctx);
        rows.setOrientation(LinearLayout.VERTICAL);
        LinearLayout content = new LinearLayout(ctx);
        content.setOrientation(LinearLayout.VERTICAL);
        past = new LinearLayout(ctx);
        past.setOrientation(LinearLayout.VERTICAL);
        content.addView(past, new LinearLayout.LayoutParams(-1, -2));
        content.addView(head, new LinearLayout.LayoutParams(-1, dp(Tokens.SECTION_HEIGHT)));
        content.addView(rows, new LinearLayout.LayoutParams(-1, -2));
        scroll.addView(content, new ViewGroup.LayoutParams(-1, -2));
        loadHistory();
        // Dégradés noirs en haut et en bas de la liste : ils apparaissent quand il reste des lignes à découvrir.
        FrameLayout listBox = new FrameLayout(ctx);
        listBox.addView(scroll, new FrameLayout.LayoutParams(-1, -1));
        fadeTop = fade(true);
        fadeBottom = fade(false);
        FrameLayout.LayoutParams ft = new FrameLayout.LayoutParams(-1, dp(Tokens.FADE_TOP), Gravity.TOP);
        ft.topMargin = dp(Tokens.SECTION_HEIGHT);      // sous le titre de section, qui reste collé
        listBox.addView(fadeTop, ft);
        listBox.addView(fadeBottom, new FrameLayout.LayoutParams(-1, dp(Tokens.FADE_BOTTOM), Gravity.BOTTOM));
        // « Revenir en haut » : un rond gris avec un chevron, comme sur le Mac, quand la liste a défilé.
        toTop = chevron(0);
        toTop.setAlpha(0f);
        toTop.setVisibility(View.INVISIBLE);
        toTop.setOnClickListener(v -> scroll.smoothScrollTo(0, home()));
        FrameLayout.LayoutParams tt = new FrameLayout.LayoutParams(dp(Tokens.TO_TOP), dp(Tokens.TO_TOP), Gravity.BOTTOM | Gravity.END);
        tt.bottomMargin = dp(8);
        tt.rightMargin = dp(12);
        listBox.addView(toTop, tt);
        scroll.setOnScrollChangeListener((v, x, y, ox, oy) -> fades());
        LinearLayout.LayoutParams sl = new LinearLayout.LayoutParams(-1, 0, 1);
        sl.leftMargin = sl.rightMargin = -dp(8);  // pochettes et icônes restent alignées sur la barre de recherche
        view.addView(listBox, sl);

        empty = new TextView(ctx);
        empty.setTextColor(0x80FFFFFF);
        empty.setTextSize(TypedValue.COMPLEX_UNIT_SP, Tokens.TITLE);
        empty.setGravity(Gravity.CENTER);
        empty.setPadding(0, 0, 0, 0);
    }

    private void disarmClear() {
        main.removeCallbacks(disarm);
        empties.setTag(false);
        empties.setText(Tr.t("Vider"));
        empties.setTextColor(0x66FFFFFF);
    }

    private View fadeTop, fadeBottom;
    private ImageView toTop;

    private View fade(boolean top) {
        View v = new View(ctx);
        v.setBackground(new GradientDrawable(top ? GradientDrawable.Orientation.TOP_BOTTOM : GradientDrawable.Orientation.BOTTOM_TOP,
                new int[]{Color.BLACK, 0x00000000}));
        v.setAlpha(0);
        v.setClickable(false);
        return v;
    }

    /** Un titre de section qui reste collé en haut de la liste : opaque, et dessiné par-dessus les lignes. */
    private void pin(View header) {
        header.setBackgroundColor(Color.BLACK);
        header.setTranslationZ(dp(12));
        header.setOutlineProvider(null);
    }

    /** Opacité des dégradés selon l'endroit où la liste a défilé (pleine à 20 dp du bord). */
    private void fades() {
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
        float top = Math.min(away / edge, 1f);
        toTop.setRotation(y < home() ? 180 : 0);
        toTop.setVisibility(top > 0.02f ? View.VISIBLE : View.INVISIBLE);
        toTop.setAlpha(top);
    }

    void look(int[] c) { colors = c; }

    // --- « Précédemment » : les titres déjà écoutés, au-dessus de « À suivre » -----------------------------

    private final List<Song> history = new ArrayList<>();
    private String heardTitle = "", heardArtist = "", heardSource = "";
    private long heardSince;
    /** Ce qu'on cherche pour réécouter ou remettre dans la file, puis le titre qu'on attend en tête de file. */
    private String historyQuery, historyTitle, historyPick = "";
    private final Runnable historyOver = () -> historyQuery = null;

    /** Sous « À suivre », la liste s'ouvre là : l'historique est au-dessus. */
    private int home() { return past.getVisibility() == View.VISIBLE ? past.getHeight() : 0; }

    /** D'où vient un titre : « deezer », « music », « youtube »… Le même mot que sur le Mac. */
    static String sourceKey(String app) {
        String id = app == null ? "" : app.toLowerCase();
        for (String name : new String[]{"deezer", "spotify", "tidal", "youtube"}) if (id.contains(name)) return name;
        if (id.contains("apple") || id.equals("music") || id.equals("musique")) return "music";
        return id;
    }

    /** L'historique de la source qui joue : ce qu'on a écouté ailleurs ne s'y mélange pas. */
    private List<Song> pastHere() {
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

    private Song past(String t, String by, String source) {
        Song s = new Song();
        s.key = "history:" + source + "|" + t + "|" + by;
        s.title = t;
        s.artist = by;
        s.art = "";
        return s;
    }

    private void loadHistory() {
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
    private void pick(Song s, String what) {
        if (!what.equals("play")) expect(s, what.equals("last"));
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

    private static String plainTitle(String t) {
        return t.toLowerCase().replaceAll("\\(.*?\\)|\\[.*?\\]", "").replaceAll("[^\\p{L}\\p{N}]", "");
    }

    private void historyFound(JSONArray items) {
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
        if (historyPick.equals("play")) { launch(best, "album"); return; }
        try {
            host.send("queue_add", new JSONObject().put("key", best.key).put("last", historyPick.equals("last")));
        } catch (Exception ignored) {
        }
    }

    private void drawPast(boolean show) {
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

    private GradientDrawable round(int color) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.OVAL);
        d.setColor(color);
        return d;
    }

    private ImageView cover(float radius) {
        ImageView cover = new ImageView(ctx);
        cover.setScaleType(ImageView.ScaleType.CENTER_CROP);
        cover.setBackgroundColor(0x1FFFFFFF);
        cover.setClipToOutline(true);
        cover.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View v, Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), radius); }
        });
        return cover;
    }

    // --- Les albums trouvés : des pochettes carrées en tête des résultats, qu'on fait défiler de côté -----

    private static final float CARD = 104, CARDS = CARD + 46;

    private View albumCards(List<Song> albums) {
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
            ImageView cover = cover(dp(12));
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
            card.addView(text(11, 0x8CFFFFFF, s.artist.replace("Album · ", "")), new LinearLayout.LayoutParams(-1, -2));
            card.setContentDescription(Tr.t("Lancer l’album"));
            card.setOnClickListener(v -> launch(s, "album"));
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
    private int snapped(android.widget.HorizontalScrollView strip, float target) {
        int max = Math.max(0, strip.getChildAt(0).getWidth() - strip.getWidth()), step = dp(CARD + 10);
        if (target > max - step / 2f) return max;
        return Math.min(Math.max(Math.round(target / step) * step, 0), max);
    }

    /** Une flèche de bord arrive et part en fondu. */
    private void appear(View edge, boolean on) {
        if (on == Boolean.TRUE.equals(edge.getTag())) return;
        edge.setTag(on);
        edge.animate().cancel();
        if (on) edge.setVisibility(View.VISIBLE);
        edge.animate().alpha(on ? 1 : 0).setDuration(200).withEndAction(on ? null : () -> edge.setVisibility(View.GONE)).start();
    }

    /** Le chevron de la liste, dans un rond gris pour « revenir en haut », seul pour les albums. Comme `RoundChevron` sur le Mac. */
    private ImageView chevron(float rotation) {
        ImageView v = new ImageView(ctx);
        v.setImageDrawable(new ChevronDrawable(density));
        v.setScaleType(ImageView.ScaleType.CENTER);
        v.setRotation(rotation);
        v.setBackground(round(0xFF383838));
        return v;
    }

    private View albumEdge(android.widget.HorizontalScrollView strip, boolean left) {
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

    private String query() { return field.getText().toString().trim(); }

    // La recherche est la même sur le Mac et sur le téléphone.
    private boolean quiet;
    private final Runnable tellMac = () -> {
        try { RemoteService.sendMac("search_text", new JSONObject().put("q", query())); } catch (Exception ignored) { }
    };

    private void typed() {
        main.removeCallbacks(tellMac);
        if (!quiet) main.postDelayed(tellMac, 400);
    }

    /** Une recherche tapée ailleurs : elle nous attend dans le champ. */
    void typedElsewhere(String q) {
        leftAt = android.os.SystemClock.elapsedRealtime();
        if (q.equals(query())) return;
        setQuietly(q);
    }

    /** Changer le champ sans le raconter au Mac. */
    private void setQuietly(String q) {
        quiet = true;
        field.setText(q);
        field.setSelection(field.length());
        quiet = false;
    }

    /** Le Mac envoie la file (`queue`). */
    void queue(JSONObject m) {
        main.post(() -> applyQueue(m));
    }

    /** Un titre qu'on vient d'ajouter : montré dès le geste, en attendant que l'app de musique l'ait (comme sur le Mac). */
    private static class Pending { Song song; boolean last; int before; long until; }
    private final List<Pending> expected = new ArrayList<>();

    private static int countOf(List<Song> list, String title) {
        int n = 0;
        for (Song s : list) if (!s.key.startsWith("pending:") && plainTitle(s.title).equals(plainTitle(title))) n++;
        return n;
    }

    private void place(List<Song> list, Pending p) {
        int at = 0;
        if (p.last) while (at < list.size() && marked(list.get(at))) at++;
        list.add(at, p.song);
    }

    private void expect(Song from, boolean last) {
        long now = android.os.SystemClock.elapsedRealtime();
        for (Pending p : expected) if (p.until > now && plainTitle(p.song.title).equals(plainTitle(from.title))) return;
        Pending p = new Pending();
        p.song = new Song();
        p.song.key = "pending:" + now;
        p.song.title = from.title;
        p.song.artist = from.artist;
        p.song.art = from.art;
        p.song.manual = true;
        p.last = last;
        p.before = countOf(queue, from.title);
        p.until = now + 8000;
        expected.add(p);
        place(queue, p);
        if (!searching()) main.post(() -> { if (!dragging && !swipingNow) draw(); else drawLater = true; });
        main.postDelayed(() -> { if (queue.remove(p.song) && !searching() && !dragging && !swipingNow) draw(); }, 8200);
    }

    private void applyQueue(JSONObject m) {
        List<Song> next = new ArrayList<>();
        JSONArray incoming = m.optJSONArray("items");
        for (int i = 0; incoming != null && i < incoming.length(); i++) next.add(song(incoming.optJSONObject(i)));
        List<String> tracks = tracksOf(next);
        if (hold != null && android.os.SystemClock.elapsedRealtime() < holdUntil && !tracks.equals(hold)) {
            List<String> a = new ArrayList<>(tracks), b = new ArrayList<>(hold);
            java.util.Collections.sort(a);
            java.util.Collections.sort(b);
            if (a.equals(b)) { held = m; return; }      // la file d'avant notre déplacement : on attend la suivante
        }
        held = null;
        long at = android.os.SystemClock.elapsedRealtime();
        expected.removeIf(p -> p.until < at || countOf(next, p.song.title) > p.before);
        for (Pending p : expected) place(next, p);
        if (launching && !next.isEmpty() && !tracks.equals(beforeLaunch)) {
            setLaunching(false);
            main.removeCallbacks(launchOver);
        }
        app = m.optString("app");
        current = m.optString("current");
        canAdd = m.optBoolean("canAdd");
        canMove = m.optBoolean("canMove");
        canPlay = m.optBoolean("canPlay");
        canLaunch = m.optBoolean("canLaunch");
        canRemove = m.optBoolean("canRemove");
        queue.clear();
        queue.addAll(next);
        marks.retainAll(keysOf(queue));
        fieldBox.setVisibility(canAdd ? View.VISIBLE : View.GONE);
        if (!canAdd && query().length() > 0) setQuietly("");
        if (swipingNow) drawLater = true;
        else if (!dragging) draw();
    }

    /** Résultats d'une recherche (`search`). */
    void found(JSONObject m) {
        if (historyQuery != null && m.optString("q").equals(historyQuery)) {
            main.post(() -> historyFound(m.optJSONArray("items")));
            return;
        }
        if (!m.optString("q").equals(query())) return;
        found.clear();
        loading = false;
        JSONArray items = m.optJSONArray("items");
        for (int i = 0; items != null && i < items.length(); i++) found.add(song(items.optJSONObject(i)));
        draw();
    }

    void added(JSONObject m) {
        // La ligne est déjà cochée depuis le toucher (voir add) : la réponse ne porte que le titre, et
        // plusieurs résultats ont souvent le même. On ne coche jamais par le titre.
    }

    private java.util.Set<String> keysOf(List<Song> list) {
        java.util.Set<String> keys = new java.util.HashSet<>();
        for (Song s : list) keys.add(s.key);
        return keys;
    }

    private Song song(JSONObject o) {
        Song s = new Song();
        s.key = o.optString("key");
        s.title = o.optString("title");
        s.artist = o.optString("artist");
        s.art = o.optString("art");
        s.manual = o.optBoolean("manual");
        return s;
    }

    private void ask(long delay) {
        if (pending != null) main.removeCallbacks(pending);
        String q = query();
        searchApp = app == null ? "" : app;
        found.clear();
        loading = !q.isEmpty();
        closeRow();
        draw();
        if (q.isEmpty()) return;
        pending = () -> {
            try {
                host.send("search", new JSONObject().put("q", q));
            } catch (Exception ignored) {
            }
        };
        main.postDelayed(pending, delay);
    }

    void hideKeyboard() {
        field.clearFocus();
        android.view.inputmethod.InputMethodManager imm = ctx.getSystemService(android.view.inputmethod.InputMethodManager.class);
        imm.hideSoftInputFromWindow(field.getWindowToken(), 0);
        host.typing(false);
    }

    private long leftAt;

    /** À la fermeture de l'îlot : on repart d'une page propre, sauf une recherche en cours, qu'on retrouve. */
    void reset() {
        hideKeyboard();
        leftAt = android.os.SystemClock.elapsedRealtime();
        if (searching()) return;
        clearSearch();
    }

    private void clearSearch() {
        field.setText("");
        loading = false;
        found.clear();
        added.clear();
        scroll.scrollTo(0, home());
    }

    /** L'îlot se rouvre. Vrai : une recherche de moins de dix minutes attend, la liste doit sortir avec. */
    boolean resumeSearch() {
        if (!searching()) return false;
        if (android.os.SystemClock.elapsedRealtime() - leftAt > 600000) { clearSearch(); return false; }
        if (found.isEmpty() || otherApp()) ask(0);       // partie avant sa réponse, ou on a changé d'app entre-temps
        return true;
    }

    /** L'app qui a répondu à la recherche affichée : les numéros d'Apple Music ne veulent rien dire chez Deezer, et inversement. */
    private String searchApp = "";

    private boolean otherApp() { return !searchApp.isEmpty() && !searchApp.equals(app); }

    // --- Dessin --------------------------------------------------------------------------

    private boolean searching() { return !query().isEmpty(); }

    /** Hauteur de la liste : celle de ses lignes (jusqu'à 5), plus le titre et le champ de recherche. */
    int heightPx() {
        List<Song> list = searching() ? found : queue;
        int shown = list.isEmpty() ? 0 : Math.min(list.size(), MAX_ROWS);
        int body = (int) ROW * Math.max(shown, 1);
        if (searching() && shown < 3) body = Math.max(body, 3 * (int) ROW);
        if (searching() ? loading : launching) body = 5 * (int) ROW;
        if (searching() && !loading && !found.isEmpty() && found.get(0).key.startsWith("album:")) body = 5 * (int) ROW;
        return dp(Tokens.SECTION_HEIGHT + (canAdd ? FIELD + Tokens.FIELD_GAP : 0) + body);
    }

    private int lastHeight;

    /// Ordre des lignes à l'écran avant le redessin, et envie d'animer le prochain (un titre qu'on vient de placer).
    private List<String> drawnKeys = new ArrayList<>();
    private boolean slideNext;

    private void draw() {
        final List<String> before = drawnKeys;
        final boolean slide = slideNext && !searching();
        slideNext = false;
        keepOpen = revealed != null ? revealedTrack : null;
        keepBin = revealedBin;
        revealed = null;
        drawLater = false;
        rows.removeAllViews();
        drawPast(!searching() && !launching && canAdd);
        // De quoi amener « À suivre » tout en haut, même avec une file courte.
        rows.setMinimumHeight(heightPx() - dp(Tokens.SECTION_HEIGHT + Tokens.SECTION_HEIGHT + (canAdd ? FIELD + Tokens.FIELD_GAP : 0)) + dp(Tokens.SECTION_HEIGHT));
        main.post(() -> {
            int h = heightPx();
            if (h != lastHeight) { lastHeight = h; host.resized(); }
        });
        List<Song> list = searching() ? found : queue;
        title.setText(searching() ? Tr.t(Tokens.SEARCH_TITLE) : Tr.t(Tokens.QUEUE_TITLE));
        boolean clearable = canRemove && !searching() && !launching && !queue.isEmpty();
        if (clearable && empties.getVisibility() != View.VISIBLE) disarmClear();
        empties.setVisibility(clearable ? View.VISIBLE : View.GONE);
        if (searching() ? loading : launching) {
            for (int i = 0; i < 5; i++) rows.addView(new SearchSkeleton(ctx, i % 3), new LinearLayout.LayoutParams(-1, dp(ROW)));
            drawnKeys = new ArrayList<>();
            rows.post(this::fades);
            return;
        }
        if (list.isEmpty()) {
            empty.setText(searching() ? Tr.t(Tokens.SEARCH_EMPTY) : Tr.t(Tokens.QUEUE_EMPTY));
            if (empty.getParent() != null) ((ViewGroup) empty.getParent()).removeView(empty);
            rows.addView(empty, new LinearLayout.LayoutParams(-1, dp(ROW)));
            return;
        }
        drawnKeys = new ArrayList<>();
        int index = 0;
        if (searching()) {
            List<Song> albums = new ArrayList<>(), songs = new ArrayList<>();
            for (Song s : list) (s.key.startsWith("album:") ? albums : songs).add(s);
            if (!albums.isEmpty()) rows.addView(albumCards(albums), new LinearLayout.LayoutParams(-1, dp(CARDS)));
            list = songs;
        }
        for (Song s : list) {
            View row = row(s, searching());
            rows.addView(row, new LinearLayout.LayoutParams(-1, dp(ROW)));
            drawnKeys.add(s.key);
            // Un titre placé : il glisse de son ancienne place à la nouvelle, les autres se décalent en même temps.
            int old = before.indexOf(s.key);
            if (slide && old >= 0 && old != index) {
                boolean mover = marks.contains(s.key) && Math.abs(old - index) > 1;
                row.setTranslationY((old - index) * dp(ROW));
                row.setTranslationZ(mover ? dp(4) : 0);
                row.animate().translationY(0).setDuration(320).setInterpolator(new android.view.animation.DecelerateInterpolator(1.6f)).start();
            }
            index++;
        }
        rows.post(this::fades);
    }

    private static final float FIELD = Tokens.FIELD;   // dp : hauteur du champ de recherche
    private static final float ACTIONS = Tokens.SWIPE;  // dp : place des deux boutons découverts par le balayage
    private View revealed;                         // la ligne dont les boutons sont sortis
    // La liste est redessinée à chaque message du Mac : on retient quelle ligne était ouverte pour la rouvrir,
    // et on ne redessine pas sous un doigt en train de balayer.
    private String revealedTrack, keepOpen;
    private boolean revealedBin, keepBin;    // ouverte sur sa corbeille plutôt que sur ses boutons
    private boolean swipingNow, drawLater;

    /** Le titre sans sa place dans la file (chez Deezer la clé est « place:numéro »). */
    private static String trackOf(String key) { return key.replaceFirst("^[0-9]+:", ""); }

    private boolean marked(Song s) { return s.manual || marks.contains(s.key); }
    private final java.util.Set<String> marks = new java.util.HashSet<>();

    private View row(Song s, boolean result) {
        FrameLayout holder = new FrameLayout(ctx);
        holder.setTag(s.key);
        LinearLayout row = new LinearLayout(ctx);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setBackgroundColor(Color.BLACK);
        row.setPadding(dp(8), 0, dp(8), 0);      // du noir de chaque côté : balayée, la ligne recouvre proprement les icônes
        ImageView cover = new ImageView(ctx);
        cover.setScaleType(ImageView.ScaleType.CENTER_CROP);
        cover.setBackgroundColor(0x1FFFFFFF);
        cover.setClipToOutline(true);
        cover.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View v, Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), dp(Tokens.COVER_RADIUS)); }
        });
        row.addView(cover, new LinearLayout.LayoutParams(dp(Tokens.COVER), dp(Tokens.COVER)));
        picture(s, cover);
        LinearLayout names = new LinearLayout(ctx);
        names.setOrientation(LinearLayout.VERTICAL);
        names.addView(strong(text(Tokens.TITLE, Color.WHITE, s.title)));
        names.addView(text(Tokens.SUBTITLE, 0x8CFFFFFF, s.artist));
        LinearLayout.LayoutParams nl = new LinearLayout.LayoutParams(0, -2, 1);
        nl.leftMargin = dp(Tokens.ROW_GAP);
        row.addView(names, nl);

        final boolean album = result && s.key.startsWith("album:");
        final boolean old = s.key.startsWith("history:");       // déjà écouté : même ligne qu'un résultat, sans mix ni album
        if (old) { cover.setAlpha(.65f); names.setAlpha(.65f); }
        if (album) {
            // Un album : un bouton lecture, il se lance tout de suite.
            TextView play = text(13, Color.WHITE, "\u25B6\uFE0E");
            play.setGravity(Gravity.CENTER);
            GradientDrawable round = new GradientDrawable();
            round.setShape(GradientDrawable.OVAL);
            round.setColor(0x1FFFFFFF);
            play.setBackground(round);
            play.setOnClickListener(v -> launch(s, "album"));
            row.addView(play, new LinearLayout.LayoutParams(dp(Tokens.ACTION), dp(Tokens.ACTION)));
        } else if (result) {
            boolean done = added.contains(s.key);
            // Le « + » devient une coche une fois le titre ajouté.
            TextView plus = text(20, Color.WHITE, done ? "" : "+");
            plus.setGravity(Gravity.CENTER);
            GradientDrawable round = new GradientDrawable();
            round.setShape(GradientDrawable.OVAL);
            round.setColor(done ? Color.WHITE : 0x1FFFFFFF);
            plus.setBackground(done ? new android.graphics.drawable.LayerDrawable(new android.graphics.drawable.Drawable[]{
                    round, new GlyphDrawable(GlyphDrawable.CHECK, Color.BLACK, density)}) : round);
            if (old) plus.setOnClickListener(v -> {
                pick(s, "last");
                plus.setText("");
                plus.setBackground(new android.graphics.drawable.LayerDrawable(new android.graphics.drawable.Drawable[]{
                        round(Color.WHITE), new GlyphDrawable(GlyphDrawable.CHECK, Color.BLACK, density)}));
                plus.setEnabled(false);
                main.postDelayed(() -> {
                    plus.setText("+");
                    plus.setBackground(round(0x1FFFFFFF));
                    plus.setEnabled(true);
                }, 4000);
            });
            else if (!done) plus.setOnClickListener(v -> add(s, true));
            else if (s.key.equals(justAdded)) {
                justAdded = null;
                plus.setScaleX(.3f); plus.setScaleY(.3f); plus.setRotation(-90);
                plus.animate().scaleX(1).scaleY(1).rotation(0).setDuration(420)
                        .setInterpolator(new android.view.animation.OvershootInterpolator(2f)).start();
            }
            row.addView(plus, new LinearLayout.LayoutParams(dp(Tokens.ACTION), dp(Tokens.ACTION)));
        }

        if (!result && marked(s)) {
            View dot = new View(ctx);
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(colors[0]);
            dot.setBackground(d);
            LinearLayout.LayoutParams dl = new LinearLayout.LayoutParams(dp(Tokens.DOT), dp(Tokens.DOT));
            dl.rightMargin = dp(Tokens.ROW_GAP);
            row.addView(dot, dl);
        }
        if (!result && canMove) {
            ImageView grip = new ImageView(ctx);
            grip.setImageDrawable(new GlyphDrawable(GlyphDrawable.GRIP, 0x66FFFFFF, density));
            grip.setScaleType(ImageView.ScaleType.CENTER);
            grip.setPadding(dp(Math.max(Tokens.GRIP - 16, 0)), 0, 0, 0);   // zone de toucher large, mais le dessin colle au bord droit
            grip.setOnTouchListener((v, e) -> drag(holder, e));
            row.addView(grip, new LinearLayout.LayoutParams(dp(Tokens.GRIP), -1));
        }

        final boolean swipeable = result ? !album && !added.contains(s.key) : canMove;
        // La place des boutons découverts : deux dans la file, quatre sur un résultat Deezer.
        final int buttons = canLaunch && !old ? 4 : 2;
        final float reach = buttons * Tokens.ACTION + (buttons - 1) * Tokens.ACTION_GAP + 8;
        if (swipeable) {
            // Derrière la ligne : « En premier » et « En dernier », découverts en balayant vers la droite.
            LinearLayout actions = new LinearLayout(ctx);
            actions.setTag("actions");
            actions.setAlpha(0);
            actions.setGravity(Gravity.CENTER_VERTICAL);
            // Déjà en premier : « En premier » s'efface, et c'est « En dernier » qui devient le bouton blanc.
            final boolean top = !result && !queue.isEmpty() && queue.get(0) == s;
            View firstB = glyphButton(true, !top, v -> { if (top) return; closeRow(); if (old) pick(s, "first"); else if (result) add(s, false); else glide(s, 0); });
            if (top) firstB.setAlpha(.4f);
            actions.addView(firstB, new LinearLayout.LayoutParams(dp(Tokens.ACTION), dp(Tokens.ACTION)));
            LinearLayout.LayoutParams second = new LinearLayout.LayoutParams(dp(Tokens.ACTION), dp(Tokens.ACTION));
            second.leftMargin = dp(Tokens.ACTION_GAP);
            actions.addView(glyphButton(false, top, v -> { closeRow(); if (old) pick(s, "last"); else if (result) add(s, true); else glide(s, lastIndexFor(s)); }), second);
            if (canLaunch && !old) {
                for (String kind : new String[]{"mix", "album"}) {
                    LinearLayout.LayoutParams more = new LinearLayout.LayoutParams(dp(Tokens.ACTION), dp(Tokens.ACTION));
                    more.leftMargin = dp(Tokens.ACTION_GAP);
                    actions.addView(launchButton(kind, s), more);
                }
            }
            FrameLayout.LayoutParams al = new FrameLayout.LayoutParams(-2, -1, Gravity.CENTER_VERTICAL);
            al.leftMargin = dp(8);   // aligné sur la pochette
            holder.addView(actions, al);
        }
        final boolean removable = !result && canRemove && swipeable;
        // Balayée vers la gauche : la corbeille, qui rougit quand lâcher suffit à retirer le titre.
        final ImageView bin = new ImageView(ctx);
        final GradientDrawable binBg = new GradientDrawable();
        if (removable) {
            bin.setImageDrawable(new GlyphDrawable(GlyphDrawable.TRASH, Color.WHITE, density));
            bin.setScaleType(ImageView.ScaleType.CENTER);
            binBg.setShape(GradientDrawable.RECTANGLE);
            binBg.setCornerRadius(dp(Tokens.ACTION) / 2f);
            binBg.setColor(0x40FFFFFF);
            bin.setBackground(binBg);
            bin.setTag("bin");
            bin.setVisibility(View.INVISIBLE);
            FrameLayout.LayoutParams binAt = new FrameLayout.LayoutParams(dp(Tokens.ACTION), dp(Tokens.ACTION), Gravity.CENTER_VERTICAL | Gravity.END);
            binAt.rightMargin = dp(8);
            holder.addView(bin, binAt);
        }
        holder.addView(row, new FrameLayout.LayoutParams(-1, -1));
        final float stop = dp(Tokens.ACTION + 8);      // là où la ligne se pose, corbeille ouverte
        if (swipeable && revealed == null && trackOf(s.key).equals(keepOpen)) {
            row.setTranslationX(keepBin && removable ? -stop : dp(reach));
            revealed = row;
            behind(holder, row.getTranslationX(), 0);
        }
        if (removable) bin.setOnClickListener(v -> {
            if (row.getTranslationX() > -stop / 2) return;
            revealed = null;
            revealedTrack = null;
            remove(s);
        });
        row.setOnTouchListener(new View.OnTouchListener() {
            float sx, sy, base, need;
            boolean swiping, armed;
            @Override public boolean onTouch(View v, MotionEvent e) {
                switch (e.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        sx = e.getRawX(); sy = e.getRawY(); base = row.getTranslationX(); swiping = false;
                        // Combien tirer au-delà des boutons pour « En premier » : 66 dp, ou moins si le bord de l'écran
                        // arrive avant (au trackpad du Mac il n'y a pas de bord ; ici, parti du titre, c'était impossible).
                        int[] at = new int[2];
                        holder.getLocationOnScreen(at);
                        float room = at[0] + holder.getWidth() - sx - dp(28) - (dp(reach) - base);
                        need = Math.min(dp(66), Math.max(dp(28), room));
                        return true;
                    case MotionEvent.ACTION_MOVE: {
                        float dx = e.getRawX() - sx, dy = e.getRawY() - sy;
                        if (!swiping && swipeable && Math.abs(dx) > dp(10) && Math.abs(dx) > Math.abs(dy)) {
                            swiping = true;
                            swipingNow = true;
                            if (revealed != null && revealed != row) slide(revealed, 0);
                            v.getParent().requestDisallowInterceptTouchEvent(true);
                        }
                        if (swiping) {
                            float x = base + dx, open = dp(reach);
                            // Une ligne ouverte d'un côté se referme d'abord : elle ne passe pas de l'autre dans le même geste.
                            if (base > 0 || !removable) x = Math.max(x, 0);
                            if (base < 0) x = Math.min(x, 0);
                            x = Math.max(x, -row.getWidth() * 0.5f);   // à la moitié de la liste, elle se bloque, en rouge
                            // Au-delà des boutons, la ligne suit encore un peu, de moins en moins : l'élastique.
                            if (x > open) {
                                // Tirée bien au-delà : « En premier » s'allume, lâcher suffit. Pas pour le titre qui est déjà en haut.
                                float over = (x - open) * dp(66) / need;
                                boolean armable = result || (!queue.isEmpty() && !queue.get(0).key.equals(s.key));
                                // Elle bute vite : 50 dp de plus au maximum, « En premier » s'allume avant.
                                x = open + (armable ? dp(50) * over / (over + dp(38)) : dp(19) * over / (over + dp(50)));
                            }
                            boolean now = x >= open + dp(Tokens.ARM_PULL);
                            if (now != armed) {
                                armed = now;
                                shine(holder, armed);
                                if (armed) v.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS);
                            }
                            row.setTranslationX(x);
                            behind(holder, x, row.getWidth());
                        }
                        return true;
                    }
                    case MotionEvent.ACTION_CANCEL:
                    case MotionEvent.ACTION_UP: {
                        if (swiping) {
                            swiping = false;
                            swipingNow = false;
                            float x = row.getTranslationX();
                            if (removable && e.getActionMasked() == MotionEvent.ACTION_UP && x <= -row.getWidth() * 0.5f + 1) {
                                revealed = null;
                                revealedTrack = null;
                                remove(s);
                                return true;
                            }
                            if (armed) {
                                armed = false;
                                shine(holder, false);
                                if (e.getActionMasked() == MotionEvent.ACTION_UP) {
                                    // Elle se referme d'abord, puis le titre remonte.
                                    slide(row, 0);
                                    revealed = null;
                                    revealedTrack = null;
                                    main.postDelayed(() -> { if (old) pick(s, "first"); else if (result) add(s, false); else glide(s, 0); }, 380);
                                    if (drawLater) main.postDelayed(UpNext.this::draw, 800);
                                    return true;
                                }
                            }
                            boolean open = x > dp(reach) * 0.4f, trash = removable && x < -stop * 0.5f;
                            slide(row, open ? dp(reach) : trash ? -stop : 0);
                            revealed = open || trash ? row : null;
                            revealedTrack = open || trash ? trackOf(s.key) : null;
                            revealedBin = trash;
                            if (drawLater) main.post(UpNext.this::draw);
                        } else if (e.getActionMasked() == MotionEvent.ACTION_UP && Math.abs(e.getRawX() - sx) < dp(10) && Math.abs(e.getRawY() - sy) < dp(10)) {
                            if (revealed != null) closeRow();
                            else if (old) pick(s, "play");
                            else if (album) launch(s, "album");
                            // Un résultat touché : sa radio, tout de suite. Le mettre à la suite : le glisser, ou le « + ».
                            else if (result && canLaunch) launch(s, "mix");
                            else if (canPlay && !result) {
                                try {
                                    host.send("queue_play", new JSONObject().put("key", s.key));
                                } catch (Exception ignored) {
                                }
                            }
                        }
                        return true;
                    }
                    default:
                        return true;
                }
            }
        });
        return holder;
    }

    /** Ce qui se voit derrière une ligne balayée de `x` : les pastilles vers la droite, la corbeille vers la gauche, jamais les deux. */
    private void behind(View holder, float x, int rowWidth) {
        View actions = holder.findViewWithTag("actions");
        if (actions != null) {
            actions.setAlpha(Math.max(0, Math.min(x / dp(40), 1)));
            actions.setVisibility(x > 0 ? View.VISIBLE : View.INVISIBLE);
        }
        View bin = holder.findViewWithTag("bin");
        if (bin != null) stretch((ImageView) bin, (GradientDrawable) bin.getBackground(), x, rowWidth > 0 ? rowWidth : Integer.MAX_VALUE);
    }

    /** La corbeille derrière une ligne balayée de `x` : elle s'étire avec le doigt, et rougit quand lâcher suffit. */
    private void stretch(ImageView bin, GradientDrawable bg, float x, int rowWidth) {
        bin.setVisibility(x < 0 ? View.VISIBLE : View.INVISIBLE);
        bin.setAlpha(Math.min(-x / dp(30), 1));
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(Tokens.ACTION) / 2f);
        bg.setColor(x <= -rowWidth * 0.5f + 1 ? 0xFFFF453A : 0x40FFFFFF);
        ViewGroup.LayoutParams lp = bin.getLayoutParams();
        int w = Math.max(dp(Tokens.ACTION), (int) -x - dp(8));
        if (lp.width != w) { lp.width = w; bin.setLayoutParams(lp); }
    }

    /** Le premier bouton derrière une ligne s'irise quand lâcher suffit à mettre le titre en premier. */
    private void shine(View holder, boolean on) {
        View actions = holder.findViewWithTag("actions");
        if (!(actions instanceof ViewGroup)) return;
        View first = ((ViewGroup) actions).getChildAt(0);
        // Un fond neuf à chaque fois : remettre une couleur sur un fond déjà irisé le laissait irisé.
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.OVAL);
        if (on) {
            bg.setOrientation(GradientDrawable.Orientation.TL_BR);
            bg.setColors(new int[]{0xFFDCC3F6, 0xFFC7CDF8, 0xFFC2E9F0, 0xFFD3F1C8, 0xFFF1EDBF, 0xFFF7D9BD});
        } else bg.setColor(0xFFFFFFFF);
        first.setBackground(bg);
    }

    private void remove(Song s) {
        if (s.key.startsWith("pending:")) return;
        try {
            host.send("queue_remove", new JSONObject().put("key", s.key));
        } catch (Exception ignored) {
        }
        queue.remove(s);
        main.post(this::draw);           // pas pendant le geste : retirer la vue qu'on touche fait planter Android
    }

    private void slide(View row, float x) {
        // Le même petit rebond que la pilule qui s'ouvre.
        row.animate().translationX(x).setDuration(360).setInterpolator(new android.view.animation.OvershootInterpolator(1.3f))
                .setUpdateListener(a -> behind((View) row.getParent(), row.getTranslationX(), row.getWidth())).start();
    }

    private void closeRow() {
        if (revealed != null) slide(revealed, 0);
        revealed = null;
    }

    /** Un rond avec le dessin de la télécommande : lignes et flèche (haut : en premier ; bas : en dernier). */
    private View glyphButton(boolean first, boolean primary, View.OnClickListener click) {
        // Le premier (« En premier ») est blanc, le second (« En dernier ») gris : on les distingue d'un coup d'œil.
        ImageView v = new ImageView(ctx);
        v.setImageDrawable(new GlyphDrawable(first ? GlyphDrawable.FIRST : GlyphDrawable.LAST, primary ? Color.BLACK : Color.WHITE, density));
        v.setScaleType(ImageView.ScaleType.CENTER);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.OVAL);
        bg.setColor(primary ? 0xFFFFFFFF : 0x40FFFFFF);
        v.setBackground(bg);
        v.setOnClickListener(click);
        return v;
    }

    /** « Lancer le mix » ou « Lancer l'album » : remplace tout de suite ce qui joue. */
    private View launchButton(String kind, Song s) {
        ImageView v = new ImageView(ctx);
        v.setImageDrawable(new GlyphDrawable(kind.equals("album") ? GlyphDrawable.ALBUM : GlyphDrawable.MIX, Color.WHITE, density));
        v.setScaleType(ImageView.ScaleType.CENTER);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.OVAL);
        bg.setColor(0x40FFFFFF);
        v.setBackground(bg);
        v.setContentDescription(Tr.t(kind.equals("album") ? "Lancer l’album" : "Lancer le mix"));
        v.setOnClickListener(x -> launch(s, kind));
        return v;
    }

    private void launch(Song s, String kind) {
        closeRow();
        if (searching() && found.contains(s) && otherApp()) { ask(0); return; }
        try {
            host.send("queue_launch", new JSONObject().put("key", s.key).put("kind", kind));
        } catch (Exception ignored) {
        }
        hideKeyboard();
        beforeLaunch = tracksOf(queue);
        hold = null;
        setLaunching(true);
        main.removeCallbacks(launchOver);
        main.postDelayed(launchOver, 15000);        // quoi qu'il arrive, la liste revient
        if (searching()) field.setText("");
        main.post(this::draw);
    }

    /** « En dernier » : après les titres déjà remontés à la main, avant le reste de la file. */
    private int lastIndexFor(Song s) {
        int n = 0;
        for (Song other : queue) {
            if (other == s) continue;
            if (!marked(other)) break;
            n++;
        }
        return n;
    }

    /** La ligne va à sa place comme si un doigt la tirait : elle glisse, les autres s'écartent à son passage. */
    private void glide(Song s, int target) {
        if (dragging) return;
        final int src = queue.indexOf(s), to = Math.max(0, Math.min(target, queue.size() - 1));
        if (src < 0) return;
        if (to == src) { place(s, to); return; }
        final View row = rows.getChildAt(src);
        if (row == null) { place(s, to); return; }
        final int rowH = dp(ROW), count = rows.getChildCount();
        dragging = true;
        row.setTranslationZ(dp(8));
        android.animation.ValueAnimator move = android.animation.ValueAnimator.ofFloat(0, (to - src) * rowH);
        move.setStartDelay(200);                                   // le temps que la ligne balayée revienne
        move.setDuration(Math.min(750, 380 + 50 * Math.abs(to - src)));
        move.setInterpolator(new android.view.animation.PathInterpolator(.5f, 0, .2f, 1));
        final int[] over = {src};
        move.addUpdateListener(a -> {
            float dy = (float) a.getAnimatedValue();
            row.setTranslationY(dy);
            int now = src + Math.round(dy / rowH);
            if (now == over[0]) return;
            over[0] = now;
            for (int i = 0; i < count; i++) {
                View other = rows.getChildAt(i);
                if (other == null || other == row) continue;
                float shift = 0;
                if (src < now && i > src && i <= now) shift = -rowH;
                if (src > now && i < src && i >= now) shift = rowH;
                other.animate().translationY(shift).setDuration(160).setInterpolator(new android.view.animation.DecelerateInterpolator()).start();
            }
        });
        move.addListener(new android.animation.AnimatorListenerAdapter() {
            @Override public void onAnimationEnd(android.animation.Animator animation) {
                // Laisser les dernières lignes finir de s'écarter, puis poser la vraie liste.
                main.postDelayed(() -> {
                    dragging = false;
                    for (Song now : queue) if (now.key.equals(s.key)) { place(now, to); slideNext = false; return; }
                    draw();
                }, 170);
            }
        });
        move.start();
    }

    /** Place le titre à cet indice, même s'il y est déjà (il est alors épinglé : pastille et ordre renvoyé à Music). */
    private void place(Song s, int to) {
        int from = queue.indexOf(s);
        if (from < 0) return;
        List<Song> list = new ArrayList<>(queue);
        list.remove(from);
        to = Math.max(0, Math.min(to, list.size()));
        String after = to == 0 ? current : list.get(to - 1).key;
        list.add(to, s);
        queue.clear();
        queue.addAll(list);
        marks.add(s.key);
        holdOrder();
        try {
            host.send("queue_move", new JSONObject().put("key", s.key).put("after", after));
        } catch (Exception ignored) {
        }
        slideNext = true;
        main.post(this::draw);
    }

    /** Un titre de morceau : un peu gras, comme sur le Mac. */
    private TextView strong(TextView t) {
        t.setTypeface(Type.of(ctx, 500));
        return t;
    }

    private TextView text(float sp, int color, String value) {
        TextView t = new TextView(ctx);
        t.setTypeface(Type.of(ctx, 400));
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.setIncludeFontPadding(false);
        t.setText(value);
        return t;
    }

    /** Les pochettes en route : toutes les vues qui attendent chacune (deux titres d'un même album ont la même image). */
    private final Map<String, List<ImageView>> waiting = new HashMap<>();

    private void picture(Song s, ImageView cover) {
        cover.setImageResource(R.drawable.cover_note);      // la note de musique tant que la pochette n'est pas là (comme sur le Mac)
        boolean given = s.art != null && !s.art.isEmpty();
        String id = given ? s.art : "find:" + s.title + "|" + s.artist;
        cover.setTag(id);
        Bitmap known = pictures.get(id);
        if (known != null) { cover.setImageBitmap(known); return; }
        List<ImageView> views = waiting.get(id);
        if (views != null) { views.add(cover); return; }
        List<ImageView> mine = new ArrayList<>();
        mine.add(cover);
        waiting.put(id, mine);
        // Une demande restée sans réponse (Mac parti en chemin) ne doit pas bloquer cette pochette pour de bon.
        main.postDelayed(() -> { if (waiting.get(id) == mine) waiting.remove(id); }, 25000);
        load(s, id, given ? 0 : 3);
    }

    private void arrived(String id, Bitmap bitmap) {
        if (bitmap == null) return;          // on laisse les essais suivants faire
        pictures.put(id, bitmap);
        List<ImageView> views = waiting.remove(id);
        if (views == null) return;
        for (ImageView cover : views) if (id.equals(cover.getTag())) cover.setImageBitmap(bitmap);
    }

    private void load(Song s, String id, int tries) {
        if (tries >= 3) {
            // Cherchée par titre et artiste ; toujours rien au bout de 3 s (réseau lent) : on redemande, trois fois.
            CoverFind.find(ctx, s.title, s.artist, bitmap -> arrived(id, bitmap));
            main.postDelayed(() -> {
                if (!waiting.containsKey(id)) return;
                if (tries < 6) load(s, id, tries + 1); else waiting.remove(id);
            }, 3000);
            if (tries > 3 && s.art != null && !s.art.isEmpty()) host.art(s.art, bitmap -> arrived(id, bitmap));
            return;
        }
        host.art(s.art, bitmap -> {
            if (bitmap != null) arrived(id, bitmap);
            // Sur `main`, pas sur la vue : une vue retirée par un redessin n'exécute jamais ce qu'on lui confie.
            else main.postDelayed(() -> load(s, id, tries + 1), 500L * (tries + 1));
        });
    }

    private void add(Song s, boolean last) {
        if (searching() && found.contains(s) && otherApp()) { ask(0); return; }
        if (added.contains(s.key)) return;      // déjà demandé : un second toucher ne l'ajoute pas deux fois
        try {
            host.send("queue_add", new JSONObject().put("key", s.key).put("last", last));
        } catch (Exception ignored) {
        }
        expect(s, last);
        added.add(s.key);
        justAdded = s.key;
        draw();
    }

    private String justAdded;

    // --- Réordonner ----------------------------------------------------------------------

    private boolean dragging;
    private float startY;
    private int from, lastTo;

    /** Tirer une ligne par sa poignée : les autres s'écartent, et au lâcher le Mac déplace le titre. */
    private boolean drag(View row, MotionEvent e) {
        int rowH = dp(ROW), count = rows.getChildCount();
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                dragging = true;
                lastTo = -1;
                from = rows.indexOfChild(row);
                startY = e.getRawY();
                row.setElevation(dp(8));
                // On soulève la ligne : ses boutons et sa corbeille se referment, et son fond est arrondi.
                closeRow();
                revealedTrack = null;
                line(row).animate().cancel();
                line(row).setTranslationX(0);
                behind(row, 0, row.getWidth());
                GradientDrawable lifted = new GradientDrawable();
                lifted.setColor(0xFF1C1C1E);
                lifted.setCornerRadius(dp(12));
                line(row).setBackground(lifted);
                row.setOutlineProvider(null);
                row.getParent().requestDisallowInterceptTouchEvent(true);
                scroll.requestDisallowInterceptTouchEvent(true);
                return true;
            case MotionEvent.ACTION_MOVE: {
                float dy = e.getRawY() - startY;
                dy = Math.max(-from * rowH, Math.min((count - 1 - from) * rowH, dy));
                row.setTranslationY(dy);
                int to = target(dy, rowH, count);
                if (to == lastTo) return true;   // relancer les animations à chaque pixel les ferait ramper
                lastTo = to;
                for (int i = 0; i < count; i++) {
                    View other = rows.getChildAt(i);
                    if (other == row) continue;
                    float shift = 0;
                    if (from < to && i > from && i <= to) shift = -rowH;
                    if (from > to && i < from && i >= to) shift = rowH;
                    other.animate().translationY(shift).setDuration(160).setInterpolator(new android.view.animation.DecelerateInterpolator()).start();
                }
                return true;
            }
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL: {
                float dy = e.getRawY() - startY;
                int to = target(Math.max(-from * rowH, Math.min((count - 1 - from) * rowH, dy)), rowH, count);
                dragging = false;
                line(row).setBackgroundColor(Color.BLACK);
                final int src = from;
                if (e.getActionMasked() == MotionEvent.ACTION_UP && to != src) {
                    Song moved = queue.remove(src);
                    queue.add(to, moved);
                    marks.add(moved.key);
                    holdOrder();
                    String after = to == 0 ? current : queue.get(to - 1).key;
                    try {
                        host.send("queue_move", new JSONObject().put("key", moved.key).put("after", after));
                    } catch (Exception ignored) {
                    }
                }
                // Pas pendant le geste : retirer la vue qu'on touche fait planter Android.
                slideNext = e.getActionMasked() == MotionEvent.ACTION_UP && to != src;
                main.post(this::draw);
                return true;
            }
            default:
                return false;
        }
    }

    /** La ligne elle-même, posée sur ses boutons et sa corbeille : c'est elle qui s'éclaire quand on la soulève, pas ce qu'il y a derrière. */
    private static View line(View holder) {
        ViewGroup group = (ViewGroup) holder;
        return group.getChildAt(group.getChildCount() - 1);
    }

    private int target(float dy, int rowH, int count) {
        return Math.max(0, Math.min(count - 1, from + Math.round(dy / rowH)));
    }

    private int dp(float v) { return Math.round(v * density); }

    /** La loupe (et la croix ronde d'effacement) du champ de recherche : même dessin que le Mac. */
    static final class SearchGlyph extends android.graphics.drawable.Drawable {
        private final float density;
        private final boolean cross;
        private final android.graphics.Paint paint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);

        SearchGlyph(float density, boolean cross) {
            this.density = density;
            this.cross = cross;
            paint.setStrokeCap(android.graphics.Paint.Cap.ROUND);
        }

        @Override public void draw(android.graphics.Canvas c) {
            android.graphics.Rect b = getBounds();
            float cx = b.exactCenterX(), cy = b.exactCenterY(), k = density * Tokens.SCALE;
            if (cross) {
                paint.setStyle(android.graphics.Paint.Style.FILL);
                paint.setColor(0x66FFFFFF);
                c.drawCircle(cx, cy, 6.5f * k, paint);
                paint.setStyle(android.graphics.Paint.Style.STROKE);
                paint.setStrokeWidth(1.6f * k);
                paint.setColor(0xFF000000);
                c.drawLine(cx - 2.4f * k, cy - 2.4f * k, cx + 2.4f * k, cy + 2.4f * k, paint);
                c.drawLine(cx - 2.4f * k, cy + 2.4f * k, cx + 2.4f * k, cy - 2.4f * k, paint);
            } else {
                paint.setStyle(android.graphics.Paint.Style.STROKE);
                paint.setStrokeWidth(1.5f * k);
                paint.setColor(0x66FFFFFF);
                c.drawCircle(cx - 1.2f * k, cy - 1.2f * k, 4.6f * k, paint);
                c.drawLine(cx + 2.2f * k, cy + 2.2f * k, cx + 6f * k, cy + 6f * k, paint);
            }
        }

        @Override public void setAlpha(int alpha) { paint.setAlpha(alpha); }
        @Override public void setColorFilter(android.graphics.ColorFilter filter) { paint.setColorFilter(filter); }
        @Override public int getOpacity() { return android.graphics.PixelFormat.TRANSLUCENT; }
    }

    /** Le chevron vers le haut du bouton « Revenir en haut ». */
    static final class ChevronDrawable extends android.graphics.drawable.Drawable {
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

    /** Dessins faits à la main : les deux de la télécommande (grille de 24) et la poignée à trois traits. */
    static final class GlyphDrawable extends android.graphics.drawable.Drawable {
        static final int FIRST = 0, LAST = 1, GRIP = 2, MIX = 3, ALBUM = 4, TRASH = 5, CHECK = 6;
        private final int kind;
        private final float density;
        private final android.graphics.Paint paint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);

        GlyphDrawable(int kind, int color, float density) {
            this.kind = kind;
            this.density = density;
            paint.setColor(color);
            paint.setStyle(android.graphics.Paint.Style.STROKE);
            paint.setStrokeCap(android.graphics.Paint.Cap.ROUND);
            paint.setStrokeJoin(android.graphics.Paint.Join.ROUND);
        }

        @Override public int getIntrinsicWidth() { return Math.round(16 * density); }
        @Override public int getIntrinsicHeight() { return Math.round(16 * density); }

        @Override public void draw(android.graphics.Canvas c) {
            android.graphics.Rect b = getBounds();
            float size = 16 * density, k = size / 24f;
            float ox = b.exactCenterX() - size / 2, oy = b.exactCenterY() - size / 2;
            android.graphics.Path p = new android.graphics.Path();
            paint.setStrokeWidth(kind == GRIP ? 2 * density : 2.2f * k);
            if (kind == CHECK) {
                p.moveTo(ox + 5.5f * k, oy + 12.5f * k); p.lineTo(ox + 9.7f * k, oy + 16.7f * k); p.lineTo(ox + 18.5f * k, oy + 7.3f * k);
            } else if (kind == TRASH) {
                p.moveTo(ox + 4 * k, oy + 6 * k); p.lineTo(ox + 20 * k, oy + 6 * k);
                p.moveTo(ox + 9 * k, oy + 6 * k); p.lineTo(ox + 9 * k, oy + 3 * k); p.lineTo(ox + 15 * k, oy + 3 * k); p.lineTo(ox + 15 * k, oy + 6 * k);
                p.moveTo(ox + 6 * k, oy + 6 * k); p.lineTo(ox + 7 * k, oy + 21 * k); p.lineTo(ox + 17 * k, oy + 21 * k); p.lineTo(ox + 18 * k, oy + 6 * k);
            } else if (kind == ALBUM) {
                p.addRoundRect(ox + 4 * k, oy + 9 * k, ox + 20 * k, oy + 21 * k, 3 * k, 3 * k, android.graphics.Path.Direction.CW);
                p.moveTo(ox + 6.5f * k, oy + 5.75f * k); p.lineTo(ox + 17.5f * k, oy + 5.75f * k);
                p.moveTo(ox + 9 * k, oy + 2.5f * k); p.lineTo(ox + 15 * k, oy + 2.5f * k);
            } else if (kind == MIX) {
                p.addCircle(ox + 12 * k, oy + 12 * k, 1.5f * k, android.graphics.Path.Direction.CW);
                for (float r : new float[]{6, 10.5f}) for (float middle : new float[]{0, 180})
                    p.addArc(ox + (12 - r) * k, oy + (12 - r) * k, ox + (12 + r) * k, oy + (12 + r) * k, middle - 45, 90);
            } else if (kind == GRIP) {
                float w = 14 * density;
                for (int i = -1; i <= 1; i++) {
                    p.moveTo(b.exactCenterX() - w / 2, b.exactCenterY() + i * 4.5f * density);
                    p.lineTo(b.exactCenterX() + w / 2, b.exactCenterY() + i * 4.5f * density);
                }
            } else {
                boolean first = kind == FIRST;
                float[][] lines = first ? new float[][]{{4, 13, 13, 13}, {4, 18, 13, 18}, {4, 8, 10, 8}, {17.5f, 18, 17.5f, 7}}
                        : new float[][]{{4, 6, 13, 6}, {4, 11, 13, 11}, {4, 16, 10, 16}, {17.5f, 6, 17.5f, 17}};
                for (float[] l : lines) { p.moveTo(ox + l[0] * k, oy + l[1] * k); p.lineTo(ox + l[2] * k, oy + l[3] * k); }
                float[][] head = first ? new float[][]{{14.5f, 10}, {17.5f, 6.5f}, {20.5f, 10}} : new float[][]{{14.5f, 14}, {17.5f, 17.5f}, {20.5f, 14}};
                p.moveTo(ox + head[0][0] * k, oy + head[0][1] * k);
                p.lineTo(ox + head[1][0] * k, oy + head[1][1] * k);
                p.lineTo(ox + head[2][0] * k, oy + head[2][1] * k);
            }
            c.drawPath(p, paint);
        }

        @Override public void setAlpha(int alpha) { paint.setAlpha(alpha); }
        @Override public void setColorFilter(android.graphics.ColorFilter filter) { paint.setColorFilter(filter); }
        @Override public int getOpacity() { return android.graphics.PixelFormat.TRANSLUCENT; }
    }
}
