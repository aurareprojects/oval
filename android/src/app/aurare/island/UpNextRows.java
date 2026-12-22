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
/** « À suivre », étage 4 : dessiner la liste et une ligne (balayages compris). */
abstract class UpNextRows extends UpNextData {
    UpNextRows(Context context, Host h) { super(context, h); }


    // --- Dessin --------------------------------------------------------------------------

    boolean searching() { return !query().isEmpty(); }

    /** Hauteur de la liste : celle de ses lignes (jusqu'à 5), plus le titre et le champ de recherche. */
    private boolean twoStrips() {
        boolean people = false, albums = false;
        for (Song s : found) { if (s.key.startsWith("album:a")) people = true; else if (s.key.startsWith("album:")) albums = true; }
        return people && albums;
    }

    int heightPx() {
        List<Song> list = searching() ? found : queue;
        int shown = list.isEmpty() ? 0 : Math.min(list.size(), MAX_ROWS);
        int body = (int) ROW * Math.max(shown, 1);
        if (searching() && shown < 3) body = Math.max(body, 3 * (int) ROW);
        // La fenêtre épouse la file (comme sur le Mac) : « Précédemment » l'agrandit au moment où on remonte (looksBack).
        if (searching() ? loading : launching) body = 5 * (int) ROW;
        if (searching() && !loading && !found.isEmpty() && found.get(0).key.startsWith("album:")) body = 5 * (int) ROW;
        float bodyDp = body;
        if (searching() && !loading && twoStrips()) bodyDp += CARDS;      // deux rangées (artistes + albums) : la fenêtre en tient une de plus
        if (!searching() && !launching) bodyDp = Math.max(body, extraDp);
        return dp(Tokens.SECTION_HEIGHT + (canAdd ? FIELD + Tokens.FIELD_GAP : 0) + bodyDp);
    }

    void draw() {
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
            List<Song> albums = new ArrayList<>(), people = new ArrayList<>(), songs = new ArrayList<>();
            for (Song s : list) (s.key.startsWith("album:a") ? people : s.key.startsWith("album:") ? albums : songs).add(s);
            // Les artistes (en rond) forment leur propre rangée, au-dessus des albums.
            if (!people.isEmpty()) rows.addView(albumCards(people), new LinearLayout.LayoutParams(-1, dp(CARDS)));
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

    boolean marked(Song s) { return s.manual || marks.contains(s.key); }

    View row(Song s, boolean result) {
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

        final boolean swipeable = result ? !album && !added.contains(s.key) : canMove || (!canFirst && canLaunch);
        // La place des boutons découverts : deux dans la file, quatre sur un résultat Deezer.
        final int buttons = (canLaunch ? 4 : 2) - (canFirst ? 0 : 1);
        final float reach = buttons * Tokens.ACTION + (buttons - 1) * Tokens.ACTION_GAP + 8;
        if (swipeable) {
            // Derrière la ligne : « En premier » et « En dernier », découverts en balayant vers la droite.
            LinearLayout actions = new LinearLayout(ctx);
            actions.setTag("actions");
            actions.setAlpha(0);
            actions.setGravity(Gravity.CENTER_VERTICAL);
            // Déjà en premier : « En premier » s'efface, et c'est « En dernier » qui devient le bouton blanc.
            final boolean top = !result && !queue.isEmpty() && queue.get(0) == s && marked(s);      // en tête ET épinglé ; sans pastille, « En premier » la valide
            View firstB = glyphButton(true, !top, v -> { if (top) return; closeRow(); if (old) pick(s, "first"); else if (result) add(s, false); else glide(s, 0); });
            if (top) firstB.setAlpha(.4f);
            if (canFirst) actions.addView(firstB, new LinearLayout.LayoutParams(dp(Tokens.ACTION), dp(Tokens.ACTION)));
            LinearLayout.LayoutParams second = new LinearLayout.LayoutParams(dp(Tokens.ACTION), dp(Tokens.ACTION));
            second.leftMargin = dp(canFirst ? Tokens.ACTION_GAP : 0);
            actions.addView(glyphButton(false, top || !canFirst, v -> { closeRow(); if (old) pick(s, "last"); else if (result || !canFirst) add(s, true); else glide(s, lastIndexFor(s)); }), second);
            if (canLaunch) {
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
                                boolean armable = !canFirst ? !(result && added.contains(s.key)) : (result || (!queue.isEmpty() && !(queue.get(0).key.equals(s.key) && marked(s))));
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
                                    main.postDelayed(() -> { if (old) pick(s, "first"); else if (!canFirst) add(s, true); else if (result) add(s, false); else glide(s, 0); }, 380);
                                    if (drawLater) main.postDelayed(UpNextRows.this::draw, 800);
                                    return true;
                                }
                            }
                            boolean open = x > dp(reach) * 0.4f, trash = removable && x < -stop * 0.5f;
                            slide(row, open ? dp(reach) : trash ? -stop : 0);
                            revealed = open || trash ? row : null;
                            revealedTrack = open || trash ? trackOf(s.key) : null;
                            revealedBin = trash;
                            if (drawLater) main.post(UpNextRows.this::draw);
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
    void behind(View holder, float x, int rowWidth) {
        View actions = holder.findViewWithTag("actions");
        if (actions != null) {
            actions.setAlpha(Math.max(0, Math.min(x / dp(40), 1)));
            actions.setVisibility(x > 0 ? View.VISIBLE : View.INVISIBLE);
        }
        View bin = holder.findViewWithTag("bin");
        if (bin != null) stretch((ImageView) bin, (GradientDrawable) bin.getBackground(), x, rowWidth > 0 ? rowWidth : Integer.MAX_VALUE);
    }

    /** La corbeille derrière une ligne balayée de `x` : elle s'étire avec le doigt, et rougit quand lâcher suffit. */
    void stretch(ImageView bin, GradientDrawable bg, float x, int rowWidth) {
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
    void shine(View holder, boolean on) {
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

    void remove(Song s) {
        if (s.key.startsWith("pending:")) return;
        try {
            host.send("queue_remove", new JSONObject().put("key", s.key));
        } catch (Exception ignored) {
        }
        queue.remove(s);
        main.post(this::draw);           // pas pendant le geste : retirer la vue qu'on touche fait planter Android
    }

    void slide(View row, float x) {
        // Le même petit rebond que la pilule qui s'ouvre.
        row.animate().translationX(x).setDuration(360).setInterpolator(new android.view.animation.OvershootInterpolator(1.3f))
                .setUpdateListener(a -> behind((View) row.getParent(), row.getTranslationX(), row.getWidth())).start();
    }

    void closeRow() {
        if (revealed != null) slide(revealed, 0);
        revealed = null;
    }

    /** Un rond avec le dessin de la télécommande : lignes et flèche (haut : en premier ; bas : en dernier). */
    View glyphButton(boolean first, boolean primary, View.OnClickListener click) {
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
    View launchButton(String kind, Song s) {
        ImageView v = new ImageView(ctx);
        v.setImageDrawable(new GlyphDrawable(kind.equals("album") ? GlyphDrawable.ALBUM : GlyphDrawable.MIX, Color.WHITE, density));
        v.setScaleType(ImageView.ScaleType.CENTER);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.OVAL);
        bg.setColor(0x40FFFFFF);
        v.setBackground(bg);
        v.setContentDescription(Tr.t(kind.equals("album") ? "Lancer l’album" : "Lancer le mix"));
        v.setOnClickListener(x -> { if (s.key.startsWith("history:")) { closeRow(); pick(s, kind); } else launch(s, kind); });      // un titre déjà écouté : on le retrouve d'abord
        return v;
    }

    void launch(Song s, String kind) {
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
    int lastIndexFor(Song s) {
        int n = 0;
        for (Song other : queue) {
            if (other == s) continue;
            if (!marked(other)) break;
            n++;
        }
        return n;
    }
}
