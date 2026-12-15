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
    }

    static final float HEIGHT = 330;                 // dp, avec le champ de recherche
    private static final float ROW = 54;             // dp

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
    private final TextView title, empty;
    private final ScrollView scroll;
    private final LinearLayout rows;

    private final List<Song> queue = new ArrayList<>(), found = new ArrayList<>();
    private String current = "";
    private boolean canAdd, canMove, canPlay;
    private String app = "";
    private final java.util.Set<String> added = new java.util.HashSet<>();
    private Runnable pending;
    private int[] colors = {Color.WHITE};

    UpNext(Context context, Host h) {
        ctx = context;
        host = h;
        density = context.getResources().getDisplayMetrics().density;
        view = new LinearLayout(ctx);
        view.setOrientation(LinearLayout.VERTICAL);

        title = new TextView(ctx);
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        title.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        title.setTextColor(0x99FFFFFF);
        title.setText("À suivre");
        LinearLayout.LayoutParams tl = new LinearLayout.LayoutParams(-1, -2);
        tl.bottomMargin = dp(8);
        view.addView(title, tl);

        field = new EditText(ctx);
        field.setHint("Rechercher un titre");
        field.setHintTextColor(0x66FFFFFF);
        field.setTextColor(Color.WHITE);
        field.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        field.setSingleLine(true);
        field.setImeOptions(EditorInfo.IME_ACTION_SEARCH);
        field.setPadding(dp(14), 0, dp(14), 0);
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(0x1AFFFFFF);
        bg.setCornerRadius(dp(99));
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
            @Override public void afterTextChanged(Editable s) { ask(350); }
        });
        view.addView(field, new LinearLayout.LayoutParams(-1, dp(36)));

        scroll = new ScrollView(ctx);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setOverScrollMode(View.OVER_SCROLL_NEVER);
        rows = new LinearLayout(ctx);
        rows.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(rows, new ViewGroup.LayoutParams(-1, -2));
        LinearLayout.LayoutParams sl = new LinearLayout.LayoutParams(-1, 0, 1);
        sl.topMargin = dp(6);
        view.addView(scroll, sl);

        empty = new TextView(ctx);
        empty.setTextColor(0x80FFFFFF);
        empty.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        empty.setGravity(Gravity.CENTER);
        empty.setPadding(0, dp(40), 0, 0);
    }

    void look(int[] c) { colors = c; }

    private String query() { return field.getText().toString().trim(); }

    /** Le Mac envoie la file (`queue`). */
    void queue(JSONObject m) {
        main.post(() -> applyQueue(m));
    }

    private void applyQueue(JSONObject m) {
        app = m.optString("app");
        current = m.optString("current");
        canAdd = m.optBoolean("canAdd");
        canMove = m.optBoolean("canMove");
        canPlay = m.optBoolean("canPlay");
        queue.clear();
        JSONArray items = m.optJSONArray("items");
        for (int i = 0; items != null && i < items.length(); i++) queue.add(song(items.optJSONObject(i)));
        field.setVisibility(canAdd ? View.VISIBLE : View.GONE);
        if (!canAdd && query().length() > 0) field.setText("");
        if (!dragging) draw();
    }

    /** Résultats d'une recherche (`search`). */
    void found(JSONObject m) {
        if (!m.optString("q").equals(query())) return;
        found.clear();
        JSONArray items = m.optJSONArray("items");
        for (int i = 0; items != null && i < items.length(); i++) found.add(song(items.optJSONObject(i)));
        draw();
    }

    void added(JSONObject m) {
        if (m.optBoolean("ok")) {
            added.add(m.optString("title"));
            draw();
        }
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
        if (q.isEmpty()) { found.clear(); draw(); return; }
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

    /** À la fermeture de l'îlot : on repart d'une page propre. */
    void reset() {
        hideKeyboard();
        field.setText("");
        found.clear();
        added.clear();
        scroll.scrollTo(0, 0);
    }

    // --- Dessin --------------------------------------------------------------------------

    private boolean searching() { return !query().isEmpty(); }

    private void draw() {
        rows.removeAllViews();
        List<Song> list = searching() ? found : queue;
        title.setText(searching() ? "Résultats" : "À suivre");
        if (list.isEmpty()) {
            empty.setText(searching() ? "Rien trouvé" : "Rien à suivre, ou " + (app.isEmpty() ? "cette app" : app) + " ne donne pas sa liste.");
            if (empty.getParent() != null) ((ViewGroup) empty.getParent()).removeView(empty);
            rows.addView(empty, new LinearLayout.LayoutParams(-1, -2));
            return;
        }
        for (Song s : list) rows.addView(row(s, searching()), new LinearLayout.LayoutParams(-1, dp(ROW)));
    }

    private View row(Song s, boolean result) {
        LinearLayout row = new LinearLayout(ctx);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setTag(s.key);
        ImageView cover = new ImageView(ctx);
        cover.setScaleType(ImageView.ScaleType.CENTER_CROP);
        cover.setBackgroundColor(0x1FFFFFFF);
        cover.setClipToOutline(true);
        cover.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View v, Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), dp(8)); }
        });
        row.addView(cover, new LinearLayout.LayoutParams(dp(40), dp(40)));
        picture(s, cover);
        LinearLayout names = new LinearLayout(ctx);
        names.setOrientation(LinearLayout.VERTICAL);
        TextView t = text(14, Color.WHITE, s.title), a = text(12, 0x99FFFFFF, s.artist);
        names.addView(t);
        names.addView(a);
        LinearLayout.LayoutParams nl = new LinearLayout.LayoutParams(0, -2, 1);
        nl.leftMargin = dp(10);
        row.addView(names, nl);

        if (result) {
            TextView plus = text(13, added.contains(s.title) ? colors[0] : Color.WHITE, added.contains(s.title) ? "Ajouté" : "+");
            plus.setTextSize(TypedValue.COMPLEX_UNIT_SP, added.contains(s.title) ? 12 : 22);
            plus.setGravity(Gravity.CENTER);
            row.addView(plus, new LinearLayout.LayoutParams(dp(56), -1));
            row.setOnClickListener(v -> add(s, false));
            row.setOnLongClickListener(v -> { add(s, true); return true; });
        } else {
            if (s.manual) {
                View dot = new View(ctx);
                GradientDrawable d = new GradientDrawable();
                d.setShape(GradientDrawable.OVAL);
                d.setColor(colors[0]);
                dot.setBackground(d);
                row.addView(dot, new LinearLayout.LayoutParams(dp(6), dp(6)));
            }
            if (canPlay) row.setOnClickListener(v -> {
                try {
                    host.send("queue_play", new JSONObject().put("key", s.key));
                } catch (Exception ignored) {
                }
            });
            if (canMove) {
                TextView grip = text(18, 0x66FFFFFF, "≡");
                grip.setGravity(Gravity.CENTER);
                grip.setOnTouchListener((v, e) -> drag(row, e));
                row.addView(grip, new LinearLayout.LayoutParams(dp(44), -1));
            }
        }
        return row;
    }

    private TextView text(float sp, int color, String value) {
        TextView t = new TextView(ctx);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.setIncludeFontPadding(false);
        t.setText(value);
        return t;
    }

    private void picture(Song s, ImageView cover) {
        if (s.art == null || s.art.isEmpty()) return;
        Bitmap known = pictures.get(s.art);
        if (known != null) { cover.setImageBitmap(known); return; }
        host.art(s.art, bitmap -> {
            if (bitmap == null) return;
            pictures.put(s.art, bitmap);
            cover.setImageBitmap(bitmap);
        });
    }

    private void add(Song s, boolean last) {
        try {
            host.send("queue_add", new JSONObject().put("key", s.key).put("last", last));
        } catch (Exception ignored) {
        }
        added.add(s.title);
        draw();
    }

    // --- Réordonner ----------------------------------------------------------------------

    private boolean dragging;
    private float startY;
    private int from;

    /** Tirer une ligne par sa poignée : les autres s'écartent, et au lâcher le Mac déplace le titre. */
    private boolean drag(View row, MotionEvent e) {
        int rowH = dp(ROW), count = rows.getChildCount();
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                dragging = true;
                from = rows.indexOfChild(row);
                startY = e.getRawY();
                row.setElevation(dp(8));
                row.setBackgroundColor(0xFF1C1C1E);
                row.getParent().requestDisallowInterceptTouchEvent(true);
                scroll.requestDisallowInterceptTouchEvent(true);
                return true;
            case MotionEvent.ACTION_MOVE: {
                float dy = e.getRawY() - startY;
                dy = Math.max(-from * rowH, Math.min((count - 1 - from) * rowH, dy));
                row.setTranslationY(dy);
                int to = target(dy, rowH, count);
                for (int i = 0; i < count; i++) {
                    View other = rows.getChildAt(i);
                    if (other == row) continue;
                    float shift = 0;
                    if (from < to && i > from && i <= to) shift = -rowH;
                    if (from > to && i < from && i >= to) shift = rowH;
                    other.animate().translationY(shift).setDuration(120).start();
                }
                return true;
            }
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL: {
                float dy = e.getRawY() - startY;
                int to = target(Math.max(-from * rowH, Math.min((count - 1 - from) * rowH, dy)), rowH, count);
                dragging = false;
                final int src = from;
                if (e.getActionMasked() == MotionEvent.ACTION_UP && to != src) {
                    Song moved = queue.remove(src);
                    queue.add(to, moved);
                    String after = to == 0 ? current : queue.get(to - 1).key;
                    try {
                        host.send("queue_move", new JSONObject().put("key", moved.key).put("after", after));
                    } catch (Exception ignored) {
                    }
                }
                // Pas pendant le geste : retirer la vue qu'on touche fait planter Android.
                main.post(this::draw);
                return true;
            }
            default:
                return false;
        }
    }

    private int target(float dy, int rowH, int count) {
        return Math.max(0, Math.min(count - 1, from + Math.round(dy / rowH)));
    }

    private int dp(float v) { return Math.round(v * density); }
}
