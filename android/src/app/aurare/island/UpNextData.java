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
/** « À suivre », étage 3 : la recherche, la file qui arrive, les ajouts montrés tout de suite. */
abstract class UpNextData extends UpNextHistory {
    UpNextData(Context context, Host h) { super(context, h); }


    String query() { return field.getText().toString().trim(); }

    void typed() {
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
    void setQuietly(String q) {
        quiet = true;
        field.setText(q);
        field.setSelection(field.length());
        quiet = false;
    }

    /** Le Mac envoie la file (`queue`). */
    void queue(JSONObject m) {
        main.post(() -> applyQueue(m));
    }

    static int countOf(List<Song> list, String title) {
        int n = 0;
        for (Song s : list) if (!s.key.startsWith("pending:") && plainTitle(s.title).equals(plainTitle(title))) n++;
        return n;
    }

    void place(List<Song> list, Pending p) {
        int at = 0;
        if (p.last) while (at < list.size() && marked(list.get(at))) at++;
        list.add(at, p.song);
    }

    void expect(Song from, boolean last) {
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

    void applyQueue(JSONObject m) {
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
        canFirst = !m.has("canFirst") || m.optBoolean("canFirst");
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

    java.util.Set<String> keysOf(List<Song> list) {
        java.util.Set<String> keys = new java.util.HashSet<>();
        for (Song s : list) keys.add(s.key);
        return keys;
    }

    Song song(JSONObject o) {
        Song s = new Song();
        s.key = o.optString("key");
        s.title = o.optString("title");
        s.artist = o.optString("artist");
        s.art = o.optString("art");
        s.manual = o.optBoolean("manual");
        return s;
    }

    void ask(long delay) {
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

    /** À la fermeture de l'îlot : on repart d'une page propre, sauf une recherche en cours, qu'on retrouve. */
    void reset() {
        hideKeyboard();
        leftAt = android.os.SystemClock.elapsedRealtime();
        if (searching()) return;
        clearSearch();
    }

    void clearSearch() {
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

    boolean otherApp() { return !searchApp.isEmpty() && !searchApp.equals(app); }
}
