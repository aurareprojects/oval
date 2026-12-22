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
/** « À suivre », étage 1 : ses champs et la construction de la page. */
abstract class UpNextBase {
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
    static final float ROW = Tokens.ROW;      // dp (les tailles viennent de design/tokens.json)

    static final class Song {
        String key, title, artist, art;
        boolean manual;
    }

    final LinearLayout view;
    final Context ctx;
    final Host host;
    final float density;
    final Handler main = new Handler(Looper.getMainLooper());
    final Map<String, Bitmap> pictures = new HashMap<>();
    final EditText field;
    final FrameLayout fieldBox;
    final ImageView clear;
    final TextView title, empty;
    final ScrollView scroll;
    final LinearLayout rows, past;
    final FrameLayout head;

    final List<Song> queue = new ArrayList<>(), found = new ArrayList<>();
    String current = "";
    boolean canAdd, canMove, canPlay, canLaunch, canRemove;
    /** Faux (Spotify) : pas de « En premier » ; la file se lit et on ajoute à la fin. */
    boolean canFirst = true;
    final TextView empties;          // « Vider », à droite du titre
    final Runnable disarm = this::disarmClear;
    String app = "";
    final java.util.Set<String> added = new java.util.HashSet<>();
    Runnable pending;
    boolean loading;                 // on attend les résultats : lignes fantômes
    int[] colors = {Color.WHITE};
    /** L'ordre qu'on vient de donner, tenu quelques secondes : l'app renvoie parfois encore l'ancien. */
    List<String> hold;
    long holdUntil;
    JSONObject held;
    /** Un mix ou un album est en train de se lancer : la liste montre des lignes en attente. */
    boolean launching;
    List<String> beforeLaunch;
    final Runnable launchOver = () -> { if (launching) { setLaunching(false); draw(); } };
    final Runnable holdOver = () -> {
        hold = null;
        if (held != null) applyQueue(held);
    };

    UpNextBase(Context context, Host h) {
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

    View fadeTop, fadeBottom;
    ImageView toTop;

    // --- « Précédemment » : les titres déjà écoutés, au-dessus de « À suivre » -----------------------------

    final List<Song> history = new ArrayList<>();
    String heardTitle = "", heardArtist = "", heardSource = "";
    long heardSince;
    /** Ce qu'on cherche pour réécouter ou remettre dans la file, puis le titre qu'on attend en tête de file. */
    String historyQuery, historyTitle, historyPick = "";
    final Runnable historyOver = () -> historyQuery = null;

    // --- Les albums trouvés : des pochettes carrées en tête des résultats, qu'on fait défiler de côté -----

    static final float CARD = 104, CARDS = CARD + 46;

    // La recherche est la même sur le Mac et sur le téléphone.
    boolean quiet;
    final Runnable tellMac = () -> {
        try { RemoteService.sendMac("search_text", new JSONObject().put("q", query())); } catch (Exception ignored) { }
    };

    /** Un titre qu'on vient d'ajouter : montré dès le geste, en attendant que l'app de musique l'ait (comme sur le Mac). */
    static class Pending { Song song; boolean last; int before; long until; }
    final List<Pending> expected = new ArrayList<>();

    long leftAt;

    /** L'app qui a répondu à la recherche affichée : les numéros d'Apple Music ne veulent rien dire chez Deezer, et inversement. */
    String searchApp = "";

    int lastHeight;

    /// Ordre des lignes à l'écran avant le redessin, et envie d'animer le prochain (un titre qu'on vient de placer).
    List<String> drawnKeys = new ArrayList<>();
    boolean slideNext;

    static final float FIELD = Tokens.FIELD;   // dp : hauteur du champ de recherche
    static final float ACTIONS = Tokens.SWIPE;  // dp : place des deux boutons découverts par le balayage
    View revealed;                         // la ligne dont les boutons sont sortis
    // La liste est redessinée à chaque message du Mac : on retient quelle ligne était ouverte pour la rouvrir,
    // et on ne redessine pas sous un doigt en train de balayer.
    String revealedTrack, keepOpen;
    boolean revealedBin, keepBin;    // ouverte sur sa corbeille plutôt que sur ses boutons
    boolean swipingNow, drawLater;
    final java.util.Set<String> marks = new java.util.HashSet<>();

    /** Les pochettes en route : toutes les vues qui attendent chacune (deux titres d'un même album ont la même image). */
    final Map<String, List<ImageView>> waiting = new HashMap<>();

    String justAdded;

    // --- Réordonner ----------------------------------------------------------------------

    boolean dragging;
    float startY;
    int from, lastTo;

    void setLaunching(boolean on) {
        launching = on;
        host.launching(on);
    }

    List<String> tracksOf(List<Song> list) {
        List<String> out = new ArrayList<>();
        for (Song s : list) out.add(trackOf(s.key));
        return out;
    }

    void holdOrder() {
        hold = tracksOf(queue);
        holdUntil = android.os.SystemClock.elapsedRealtime() + 3500;
        held = null;
        main.removeCallbacks(holdOver);
        main.postDelayed(holdOver, 3500);
    }

    /** Le titre sans sa place dans la file (chez Deezer la clé est « place:numéro »). */
    static String trackOf(String key) { return key.replaceFirst("^[0-9]+:", ""); }

    /** La ligne elle-même, posée sur ses boutons et sa corbeille : c'est elle qui s'éclaire quand on la soulève, pas ce qu'il y a derrière. */
    static View line(View holder) {
        ViewGroup group = (ViewGroup) holder;
        return group.getChildAt(group.getChildCount() - 1);
    }

    // --- Ce que les étages du dessus fournissent -------------------------------

    abstract void disarmClear();
    abstract View fade(boolean top);
    abstract void pin(View header);
    abstract void fades();
    abstract int home();
    abstract int heightPx();
    abstract Song past(String t, String by, String source);
    abstract void loadHistory();
    abstract ImageView chevron(float rotation);
    abstract String query();
    abstract void typed();
    abstract void queue(JSONObject m);
    abstract void place(List<Song> list, Pending p);
    abstract void expect(Song from, boolean last);
    abstract void applyQueue(JSONObject m);
    abstract void found(JSONObject m);
    abstract void added(JSONObject m);
    abstract Song song(JSONObject o);
    abstract void ask(long delay);
    abstract void hideKeyboard();
    abstract boolean searching();
    abstract void draw();
    abstract boolean marked(Song s);
    abstract View row(Song s, boolean result);
    abstract void remove(Song s);
    abstract void closeRow();
    abstract void launch(Song s, String kind);
    abstract void glide(Song s, int target);
    abstract void place(Song s, int to);
    abstract TextView strong(TextView t);
    abstract TextView text(float sp, int color, String value);
    abstract void picture(Song s, ImageView cover);
    abstract void add(Song s, boolean last);
    abstract boolean drag(View row, MotionEvent e);
    abstract int target(float dy, int rowH, int count);
    abstract int dp(float v);
}
