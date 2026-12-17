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
/** « À suivre », dernier étage (la classe qu'on crée) : déplacer, épingler, pochettes, glisser par la poignée. */
final class UpNext extends UpNextRows {
    UpNext(Context context, Host h) { super(context, h); }


    /** La ligne va à sa place comme si un doigt la tirait : elle glisse, les autres s'écartent à son passage. */
    void glide(Song s, int target) {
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
    void place(Song s, int to) {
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
    TextView strong(TextView t) {
        t.setTypeface(Type.of(ctx, 500));
        return t;
    }

    TextView text(float sp, int color, String value) {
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

    void picture(Song s, ImageView cover) {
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

    void arrived(String id, Bitmap bitmap) {
        if (bitmap == null) return;          // on laisse les essais suivants faire
        pictures.put(id, bitmap);
        List<ImageView> views = waiting.remove(id);
        if (views == null) return;
        for (ImageView cover : views) if (id.equals(cover.getTag())) cover.setImageBitmap(bitmap);
    }

    void load(Song s, String id, int tries) {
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

    void add(Song s, boolean last) {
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

    /** Tirer une ligne par sa poignée : les autres s'écartent, et au lâcher le Mac déplace le titre. */
    boolean drag(View row, MotionEvent e) {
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

    int target(float dy, int rowH, int count) {
        return Math.max(0, Math.min(count - 1, from + Math.round(dy / rowH)));
    }

    int dp(float v) { return Math.round(v * density); }
}
