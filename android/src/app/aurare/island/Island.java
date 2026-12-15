package app.aurare.island;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.*;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.media.session.MediaController;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.Settings;
import android.util.DisplayMetrics;
import android.util.TypedValue;
import android.view.*;
import android.view.animation.DecelerateInterpolator;
import android.widget.*;
import org.json.JSONObject;

/**
 * L'îlot flottant : la même pilule que sur le Mac, par-dessus tout. Replié, elle montre la
 * pochette et les barres ; un toucher la déplie en lecteur (mêmes boutons, mêmes icônes, même
 * barre que sur le Mac). Elle montre ce que joue le Mac ; Mac éteint ou muet, ce que joue le
 * téléphone lui-même. Rien ne joue : aucune fenêtre, aucune consommation.
 */
interface Seek { void to(float fraction, boolean done); }

final class Island {
    // Tailles, en dp (l'allure du Mac, remise à l'échelle du téléphone).
    private static final float PILL_W = 196, PILL_H = 30, OPEN_W = 336, SIDE = 18, SHADOW = 26;
    private static final long IDLE_MS = 10000;

    private final Context ctx;
    private final Context windowContext;      // le service d'accessibilité s'il est là (au-dessus de la barre d'état)
    private final WindowManager wm;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final float density;

    private Now mac, phone;
    private long pausedSince;
    private boolean expanded, shown;
    private String barStyle = "colored";
    private boolean showFavorite = true, showShuffle = true, showRepeat = true, showCopy = false, wave = true;

    // Les vues.
    private FrameLayout host, island, pill;
    private LinearLayout box;
    private ImageView pillArt, art, star;
    private BarsView pillBars, bars;
    private TextView title, artist, tag, left, right;
    private ProgressView progress;
    private ImageView shuffleB, prevB, playB, nextB, repeatB, copyB;
    private WindowManager.LayoutParams params;
    private ValueAnimator animator;
    private float open;                 // 0 replié, 1 déplié (pendant l'animation, entre les deux)
    private int cutoutTop, cutoutBottom;
    // Page 2 (« À suivre », Mac seulement).
    private UpNext upNext;
    private LinearLayout queueBox, dots;
    private int page;                   // 0 lecteur, 1 « À suivre »
    private float pageT;                // 0..1, pendant le glissement entre les deux
    private ValueAnimator pager;
    private boolean typing;
    private float downX, downY;

    Island(Context context, Context window) {
        ctx = context;
        windowContext = window == null ? context : window;
        wm = windowContext.getSystemService(WindowManager.class);
        density = context.getResources().getDisplayMetrics().density;
        android.content.SharedPreferences prefs = context.getSharedPreferences("island", Context.MODE_PRIVATE);
        barStyle = prefs.getString("look.bars", "colored");
        showFavorite = prefs.getBoolean("look.favorite", true);
        showShuffle = prefs.getBoolean("look.shuffle", true);
        showRepeat = prefs.getBoolean("look.repeat", true);
        showCopy = prefs.getBoolean("look.copy", false);
        wave = prefs.getBoolean("look.wave", true);
    }

    static boolean allowed(Context context) {
        return IslandService.instance != null || Settings.canDrawOverlays(context);
    }

    // --- Ce qui arrive ------------------------------------------------------------------

    /** Le Mac annonce son état (`null` : rien en lecture, ou plus relié). */
    void macChanged(Now now) {
        mac = now;
        refresh();
    }

    /** Une app du téléphone a changé. */
    void phoneChanged() {
        phone = PhoneWatch.phoneNow();
        refresh();
    }

    void lookChanged(JSONObject look) {
        if (look == null) return;
        barStyle = look.optString("bars", barStyle);
        showFavorite = look.optBoolean("favorite", showFavorite);
        showShuffle = look.optBoolean("shuffle", showShuffle);
        showRepeat = look.optBoolean("repeat", showRepeat);
        showCopy = look.optBoolean("copy", showCopy);
        wave = look.optBoolean("wave", wave);
        ctx.getSharedPreferences("island", Context.MODE_PRIVATE).edit().putString("look.bars", barStyle)
                .putBoolean("look.favorite", showFavorite).putBoolean("look.shuffle", showShuffle)
                .putBoolean("look.repeat", showRepeat).putBoolean("look.copy", showCopy).putBoolean("look.wave", wave).apply();
        refresh();
    }

    /** Ce qu'on montre : le Mac s'il joue, sinon le téléphone, sinon ce qui est en pause depuis peu. */
    private Now current() {
        if (mac != null && mac.playing) return mac;
        if (phone != null && phone.playing) return phone;
        Now paused = mac != null ? mac : phone;
        if (paused == null) return null;
        return expanded || SystemClock.elapsedRealtime() - pausedSince < IDLE_MS ? paused : null;
    }

    private Now last;

    private void refresh() {
        Now now = current();
        boolean playing = (mac != null && mac.playing) || (phone != null && phone.playing);
        if (playing) pausedSince = SystemClock.elapsedRealtime();
        else if (last != null && pausedSince == 0) pausedSince = SystemClock.elapsedRealtime();
        if (now == null || !allowed(ctx)) {
            hide();
            main.removeCallbacks(idle);
            return;
        }
        last = now;
        if (!shown) show();
        draw(now);
        main.removeCallbacks(idle);
        if (!playing) main.postDelayed(idle, IDLE_MS + 200);
    }

    private final Runnable idle = this::refresh;

    // --- La fenêtre ---------------------------------------------------------------------

    private void show() {
        build();
        params = new WindowManager.LayoutParams(WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
                // Le service d'accessibilité passe au-dessus de la barre d'état (touchable) ; sinon, une
                // fenêtre ordinaire, sous elle (le toucher près de la caméra n'y arrive pas).
                windowContext != ctx ? WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY
                        : WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
                        | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
                        | WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH,
                PixelFormat.TRANSLUCENT);
        params.gravity = Gravity.TOP | Gravity.CENTER_HORIZONTAL;
        params.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
        params.setTitle("Oval");
        place();
        try {
            wm.addView(host, params);
            shown = true;
        } catch (RuntimeException e) {
            shown = false;
        }
    }

    private void hide() {
        if (!shown) return;
        shown = false;
        expanded = false;
        if (animator != null) animator.cancel();
        try {
            wm.removeView(host);
        } catch (RuntimeException ignored) {
        }
        pillBars.run(false);
        bars.run(false);
        main.removeCallbacks(tick);
    }

    void destroy() {
        main.removeCallbacksAndMessages(null);
        hide();
    }

    /** Autour de la caméra : la pilule est centrée sur son trou, à la hauteur du trou. */
    private void place() {
        Rect hole = null;
        try {
            DisplayCutout cut = ctx.getSystemService(android.hardware.display.DisplayManager.class)
                    .getDisplay(Display.DEFAULT_DISPLAY).getCutout();
            if (cut != null && !cut.getBoundingRects().isEmpty()) hole = cut.getBoundingRects().get(0);
        } catch (RuntimeException ignored) {
        }
        if (hole != null) {
            cutoutTop = hole.top;
            cutoutBottom = hole.bottom;
        } else {
            cutoutTop = (int) (8 * density);
            cutoutBottom = (int) (8 * density + 14 * density);
        }
        int center = (cutoutTop + cutoutBottom) / 2;
        // Replié : centrée sur le trou. Déplié : calée en haut, juste sous les bords de l'écran.
        params.y = (int) (center - PILL_H * density / 2 - SHADOW * density);
        if (params.y < 0) params.y = 0;
    }

    // --- Construction -------------------------------------------------------------------

    private int dp(float v) {
        return Math.round(v * density);
    }

    private void build() {
        host = new FrameLayout(ctx);
        host.setPadding(dp(SHADOW), dp(SHADOW), dp(SHADOW), dp(SHADOW));
        host.setClipChildren(false);
        host.setClipToPadding(false);
        island = new FrameLayout(ctx) {
            // Un glissé surtout horizontal change de page (sans voler les boutons ni la barre).
            @Override public boolean onInterceptTouchEvent(MotionEvent e) {
                if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { downX = e.getRawX(); downY = e.getRawY(); }
                if (e.getActionMasked() == MotionEvent.ACTION_MOVE && expanded && pagesOn()) {
                    float dx = e.getRawX() - downX, dy = e.getRawY() - downY;
                    return Math.abs(dx) > dp(14) && Math.abs(dx) > Math.abs(dy) * 1.5f;
                }
                return false;
            }
        };
        island.setBackground(black(PILL_H / 2));
        island.setClipToOutline(true);
        island.setClipChildren(true);
        host.addView(island, new FrameLayout.LayoutParams(dp(PILL_W), dp(PILL_H)));

        // Replié : pochette à gauche, barres à droite, de part et d'autre de la caméra.
        pill = new FrameLayout(ctx);
        pillArt = new ImageView(ctx);
        pillArt.setScaleType(ImageView.ScaleType.CENTER_CROP);
        round(pillArt, 5);
        FrameLayout.LayoutParams a = new FrameLayout.LayoutParams(dp(20), dp(20), Gravity.CENTER_VERTICAL | Gravity.START);
        a.leftMargin = dp(6);
        pill.addView(pillArt, a);
        pillBars = new BarsView(ctx);
        FrameLayout.LayoutParams b = new FrameLayout.LayoutParams(dp(22), dp(14), Gravity.CENTER_VERTICAL | Gravity.END);
        b.rightMargin = dp(10);
        pill.addView(pillBars, b);
        island.addView(pill, new FrameLayout.LayoutParams(dp(PILL_W), dp(PILL_H), Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        pill.setOnClickListener(v -> setExpanded(true));

        // Déplié : le lecteur.
        box = new LinearLayout(ctx);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setAlpha(0);
        box.setVisibility(View.INVISIBLE);
        FrameLayout.LayoutParams bl = new FrameLayout.LayoutParams(dp(OPEN_W), ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        island.addView(box, bl);

        upNext = new UpNext(ctx, new UpNext.Host() {
            @Override public void send(String type, JSONObject message) { RemoteService.sendMac(type, message); }
            @Override public void art(String path, java.util.function.Consumer<Bitmap> done) { RemoteService.fetchArt(path, done); }
            @Override public void typing(boolean on) { setTyping(on); }
        });
        queueBox = new LinearLayout(ctx);
        queueBox.addView(upNext.view, new LinearLayout.LayoutParams(-1, dp(UpNext.HEIGHT)));
        queueBox.setAlpha(0);
        queueBox.setVisibility(View.INVISIBLE);
        island.addView(queueBox, new FrameLayout.LayoutParams(dp(OPEN_W), ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.CENTER_HORIZONTAL));

        // Deux points : la page où l'on est.
        dots = new LinearLayout(ctx);
        for (int i = 0; i < 2; i++) {
            View dot = new View(ctx);
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(Color.WHITE);
            dot.setBackground(d);
            LinearLayout.LayoutParams dl = new LinearLayout.LayoutParams(dp(5), dp(5));
            dl.leftMargin = dl.rightMargin = dp(3);
            dots.addView(dot, dl);
        }
        dots.setVisibility(View.GONE);
        FrameLayout.LayoutParams dotsLp = new FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        dotsLp.bottomMargin = dp(7);
        island.addView(dots, dotsLp);

        LinearLayout head = new LinearLayout(ctx);
        head.setOrientation(LinearLayout.HORIZONTAL);
        art = new ImageView(ctx);
        art.setScaleType(ImageView.ScaleType.CENTER_CROP);
        round(art, 12);
        head.addView(art, new LinearLayout.LayoutParams(dp(60), dp(60)));
        LinearLayout text = new LinearLayout(ctx);
        text.setOrientation(LinearLayout.VERTICAL);
        title = label(15, Typeface.create("sans-serif-medium", Typeface.NORMAL), Color.WHITE);
        artist = label(13, Typeface.DEFAULT, 0x99FFFFFF);
        tag = label(11, Typeface.DEFAULT_BOLD, 0xB0FFFFFF);
        tag.setPadding(dp(8), dp(1), dp(8), dp(2));
        GradientDrawable chip = new GradientDrawable();
        chip.setColor(0x1AFFFFFF);
        chip.setCornerRadius(dp(99));
        tag.setBackground(chip);
        text.addView(title);
        text.addView(artist);
        LinearLayout.LayoutParams tl = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tl.topMargin = dp(5);
        text.addView(tag, tl);
        LinearLayout.LayoutParams textLp = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1);
        textLp.leftMargin = dp(12);
        head.addView(text, textLp);
        LinearLayout side = new LinearLayout(ctx);
        side.setOrientation(LinearLayout.VERTICAL);
        side.setGravity(Gravity.END);
        bars = new BarsView(ctx);
        side.addView(bars, new LinearLayout.LayoutParams(dp(22), dp(14)));
        LinearLayout actions = new LinearLayout(ctx);
        actions.setGravity(Gravity.CENTER_VERTICAL);
        copyB = button("sym_doc_on_doc", 13, v -> copy());
        star = button("sym_star", 14, v -> command("favorite"));
        actions.addView(copyB, new LinearLayout.LayoutParams(dp(34), dp(30)));
        actions.addView(star, new LinearLayout.LayoutParams(dp(34), dp(30)));
        LinearLayout.LayoutParams al = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(30));
        al.topMargin = dp(6);
        al.rightMargin = -dp(6);
        side.addView(actions, al);
        LinearLayout.LayoutParams sl = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        sl.leftMargin = dp(8);
        head.addView(side, sl);
        box.addView(head);

        LinearLayout time = new LinearLayout(ctx);
        time.setGravity(Gravity.CENTER_VERTICAL);
        left = label(11, Typeface.create("sans-serif-medium", Typeface.NORMAL), 0x99FFFFFF);
        right = label(11, Typeface.create("sans-serif-medium", Typeface.NORMAL), 0x99FFFFFF);
        left.setTypeface(Typeface.MONOSPACE);
        right.setTypeface(Typeface.MONOSPACE);
        right.setGravity(Gravity.END);
        progress = new ProgressView(ctx);
        progress.onSeek = this::seek;
        time.addView(left, new LinearLayout.LayoutParams(dp(36), ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams pl = new LinearLayout.LayoutParams(0, dp(14), 1);
        pl.leftMargin = dp(6);
        pl.rightMargin = dp(6);
        time.addView(progress, pl);
        time.addView(right, new LinearLayout.LayoutParams(dp(40), ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams tm = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tm.topMargin = dp(12);
        box.addView(time, tm);

        LinearLayout controls = new LinearLayout(ctx);
        controls.setGravity(Gravity.CENTER);
        shuffleB = button("sym_shuffle", 14, v -> command("shuffle"));
        prevB = button("sym_backward_fill", 18, v -> command("previous"));
        playB = button("sym_pause_fill", 26, v -> command("toggle"));
        nextB = button("sym_forward_fill", 18, v -> command("next"));
        repeatB = button("sym_repeat", 14, v -> command("repeat"));
        for (View v : new View[]{shuffleB, prevB, playB, nextB, repeatB}) {
            LinearLayout.LayoutParams cl = new LinearLayout.LayoutParams(dp(34), dp(30));
            cl.leftMargin = cl.rightMargin = dp(10);
            controls.addView(v, cl);
        }
        LinearLayout.LayoutParams cm = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cm.topMargin = dp(4);
        box.addView(controls, cm);
        box.setPadding(dp(SIDE), 0, dp(SIDE), dp(24));

        // Un toucher à côté referme ; un glissé vers le haut aussi.
        host.setOnTouchListener((v, e) -> {
            if (e.getAction() == MotionEvent.ACTION_OUTSIDE && expanded && !typing) setExpanded(false);
            return false;
        });
        island.setOnTouchListener(new View.OnTouchListener() {
            @Override public boolean onTouch(View v, MotionEvent e) {
                if (!expanded) return false;
                if (e.getAction() == MotionEvent.ACTION_DOWN) { downX = e.getRawX(); downY = e.getRawY(); }
                if (e.getAction() == MotionEvent.ACTION_UP) {
                    float dx = e.getRawX() - downX, dy = e.getRawY() - downY;
                    if (pagesOn() && Math.abs(dx) > dp(50) && Math.abs(dx) > Math.abs(dy)) setPage(dx < 0 ? 1 : 0);
                    else if (-dy > dp(40) && Math.abs(dy) > Math.abs(dx)) setExpanded(false);
                }
                return true;
            }
        });
        if (lastQueue != null) upNext.queue(lastQueue);
        setOpen(0);
    }

    private GradientDrawable black(float radiusDp) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(Color.BLACK);
        d.setCornerRadius(dp(radiusDp));
        return d;
    }

    private void round(View view, float radiusDp) {
        view.setClipToOutline(true);
        view.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View v, Outline outline) {
                outline.setRoundRect(0, 0, v.getWidth(), v.getHeight(), dp(radiusDp));
            }
        });
    }

    private TextView label(float sp, Typeface face, int color) {
        TextView t = new TextView(ctx);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTypeface(face);
        t.setTextColor(color);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.setIncludeFontPadding(false);
        return t;
    }

    /** Un bouton rond de 34 × 30 dp, avec l'icône des SF Symbols du Mac à `size` points. */
    private ImageView button(String icon, float size, View.OnClickListener click) {
        ImageView v = new ImageView(ctx);
        v.setScaleType(ImageView.ScaleType.FIT_CENTER);
        setIcon(v, icon, size);
        v.setOnClickListener(click);
        // Petit enfoncement, comme sur le Mac.
        v.setOnTouchListener((view, e) -> {
            if (e.getAction() == MotionEvent.ACTION_DOWN) view.animate().scaleX(0.82f).scaleY(0.82f).setDuration(80).start();
            if (e.getAction() == MotionEvent.ACTION_UP || e.getAction() == MotionEvent.ACTION_CANCEL)
                view.animate().scaleX(1).scaleY(1).setDuration(120).start();
            return false;
        });
        v.setTag(size);
        return v;
    }

    /** Les icônes sont les SF Symbols du Mac à 100 pt : à `size` pt, leur taille est `size / 100`. */
    private void setIcon(ImageView v, String name, float size) {
        int id = ctx.getResources().getIdentifier(name, "drawable", ctx.getPackageName());
        Drawable d = ctx.getDrawable(id);
        v.setImageDrawable(d);
        // 1 px du fichier = 1 pt à 100 pt : le fichier est rangé en xxhdpi (480 dpi).
        float dpi = ctx.getResources().getDisplayMetrics().densityDpi;
        float wDp = d.getIntrinsicWidth() * 480f / dpi * size / 100f;
        float hDp = d.getIntrinsicHeight() * 480f / dpi * size / 100f;
        // Le bouton fait 34 × 30 dp : l'icône est centrée dedans, à sa taille exacte.
        int padX = Math.max(0, (dp(34) - dp(wDp)) / 2), padY = Math.max(0, (dp(30) - dp(hDp)) / 2);
        v.setPadding(padX, padY, padX, padY);
    }

    // --- Dessin -------------------------------------------------------------------------

    private int[] colors(Now now) {
        switch (barStyle) {
            case "mono": return new int[]{0xFFD9D9D9};
            case "gradient": return new int[]{now.tint, 0xFFF29966};
            default: return new int[]{now.tint};
        }
    }

    private void draw(Now now) {
        int[] colors = colors(now);
        pillArt.setImageBitmap(now.art);
        art.setImageBitmap(now.art);
        if (now.art == null) {
            pillArt.setBackgroundColor(0x1FFFFFFF);
            art.setBackgroundColor(0x1FFFFFFF);
        }
        upNext.look(colors);
        pillBars.setLook(colors);
        bars.setLook(colors);
        pillBars.setVisibility(wave ? View.VISIBLE : View.INVISIBLE);
        pillBars.run(now.playing && wave && !expanded);
        bars.run(now.playing && expanded);
        title.setText(now.title);
        artist.setText(now.artist);
        tag.setText(now.mac ? "Sur le Mac" : "Sur le téléphone");
        star.setVisibility(showFavorite && now.favorite != null ? View.VISIBLE : View.GONE);
        if (now.favorite != null) {
            setIcon(star, now.favorite ? "sym_star_fill" : "sym_star", 14);
            star.setColorFilter(Color.WHITE);
        }
        copyB.setVisibility(showCopy ? View.VISIBLE : View.GONE);
        shuffleB.setVisibility(showShuffle && now.shuffle != null ? View.VISIBLE : View.INVISIBLE);
        shuffleB.setAlpha(Boolean.TRUE.equals(now.shuffle) ? 1f : 0.4f);
        repeatB.setVisibility(showRepeat && now.repeat >= 0 ? View.VISIBLE : View.INVISIBLE);
        repeatB.setAlpha(now.repeat > 0 ? 1f : 0.4f);
        setIcon(repeatB, now.repeat == 2 ? "sym_repeat_1" : "sym_repeat", 14);
        setIcon(playB, now.playing ? "sym_pause_fill" : "sym_play_fill", 26);
        progress.setLook(colors);
        updateTimes(now);
        // La lueur de la pochette autour de l'îlot déplié.
        island.setElevation(expanded ? dp(20) : 0);
        island.setOutlineAmbientShadowColor(now.tint);
        island.setOutlineSpotShadowColor(now.tint);
        main.removeCallbacks(tick);
        if (expanded && now.playing) main.postDelayed(tick, 250);
    }

    private void updateTimes(Now now) {
        long p = now.now();
        left.setText(format(p));
        right.setText(now.duration > 0 ? "-" + format(now.duration - p) : "");
        progress.setFraction(now.duration > 0 ? p / (float) now.duration : 0);
    }

    private static String format(long ms) {
        long s = Math.max(ms, 0) / 1000;
        return String.format(java.util.Locale.US, "%d:%02d", s / 60, s % 60);
    }

    private final Runnable tick = () -> {
        Now now = last;
        if (now == null || !expanded) return;
        if (!progress.dragging) updateTimes(now);
        if (now.playing) main.postDelayed(this.tickRef(), 250);
    };
    private Runnable tickRef() { return tick; }

    // --- Dépliage -----------------------------------------------------------------------

    private void setExpanded(boolean value) {
        if (expanded == value || !shown) return;
        expanded = value;
        if (!value) {
            page = 0;
            pageT = 0;
            upNext.reset();
            setTyping(false);
        } else {
            RemoteService.sendMac("queue_get", new JSONObject());
        }
        if (value) {
            box.setVisibility(View.VISIBLE);
            Now now = current();
            if (now != null) draw(now);
        }
        if (animator != null) animator.cancel();
        float from = open, to = value ? 1 : 0;
        animator = ValueAnimator.ofFloat(from, to);
        animator.setDuration(260);
        animator.setInterpolator(new DecelerateInterpolator(1.6f));
        animator.addUpdateListener(a -> setOpen((float) a.getAnimatedValue()));
        animator.addListener(new android.animation.AnimatorListenerAdapter() {
            @Override public void onAnimationEnd(android.animation.Animator animation) {
                if (!expanded) box.setVisibility(View.INVISIBLE);
                Now now = current();
                if (now != null) draw(now);
                refresh();
            }
        });
        animator.start();
        // Fenêtre touchable en dehors seulement quand elle est dépliée.
        Now now = current();
        if (now != null) draw(now);
    }

    /** Une image de l'animation : taille, coins et fondu entre les deux contenus. */
    private void setOpen(float t) {
        open = t;
        box.measure(View.MeasureSpec.makeMeasureSpec(dp(OPEN_W), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
        // Sous la caméra : le contenu déplié commence sous le trou.
        int topPad = Math.max(cutoutBottom - (params != null ? params.y + dp(SHADOW) : 0), dp(PILL_H)) + dp(8);
        box.setPadding(dp(SIDE), topPad, dp(SIDE), dp(24));
        box.measure(View.MeasureSpec.makeMeasureSpec(dp(OPEN_W), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
        queueBox.setPadding(dp(SIDE), topPad, dp(SIDE), dp(24));
        queueBox.measure(View.MeasureSpec.makeMeasureSpec(dp(OPEN_W), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
        float content = box.getMeasuredHeight() + (queueBox.getMeasuredHeight() - box.getMeasuredHeight()) * pageT;
        float w = dp(PILL_W) + (dp(OPEN_W) - dp(PILL_W)) * t;
        float h = dp(PILL_H) + (content - dp(PILL_H)) * t;
        float radius = dp(PILL_H / 2) + (dp(30) - dp(PILL_H / 2)) * t;
        ViewGroup.LayoutParams lp = island.getLayoutParams();
        lp.width = Math.round(w);
        lp.height = Math.round(h);
        island.setLayoutParams(lp);
        GradientDrawable d = (GradientDrawable) island.getBackground();
        d.setCornerRadius(radius);
        island.invalidateOutline();
        pill.setAlpha(1 - Math.min(t * 2.2f, 1));
        pill.setVisibility(t > 0.45f ? View.INVISIBLE : View.VISIBLE);
        float shownAlpha = Math.max((t - 0.35f) / 0.65f, 0);
        box.setAlpha(shownAlpha * (1 - pageT));
        box.setTranslationX(-pageT * dp(OPEN_W) * 0.35f);
        queueBox.setAlpha(shownAlpha * pageT);
        queueBox.setTranslationX((1 - pageT) * dp(OPEN_W) * 0.35f);
        queueBox.setVisibility(pageT > 0 && t > 0.45f ? View.VISIBLE : View.INVISIBLE);
        box.setVisibility(pageT >= 1 || t <= 0.1f ? View.INVISIBLE : View.VISIBLE);
        dots.setAlpha(shownAlpha);
        dots.setVisibility(t > 0.45f && pagesOn() ? View.VISIBLE : View.GONE);
        dots.getChildAt(0).setAlpha(0.35f + 0.65f * (1 - pageT));
        dots.getChildAt(1).setAlpha(0.35f + 0.65f * pageT);
        if (params != null && shown) {
            // Replié, la pilule est autour du trou ; déplié, elle part du haut de l'écran.
            int collapsedY = (int) ((cutoutTop + cutoutBottom) / 2f - dp(PILL_H) / 2f - dp(SHADOW));
            params.y = Math.max(Math.round(collapsedY * (1 - t)), 0);
            params.flags = expanded || t > 0 ? params.flags : params.flags;
            try {
                wm.updateViewLayout(host, params);
            } catch (RuntimeException ignored) {
            }
        }
    }

    // --- Pages --------------------------------------------------------------------------

    /** La page « À suivre » n'existe que pour le Mac. */
    private boolean pagesOn() {
        return last != null && last.mac && RemoteService.linked();
    }

    private void setPage(int value) {
        if (value == page || !expanded) return;
        page = value;
        if (value == 0) upNext.hideKeyboard();
        if (pager != null) pager.cancel();
        pager = ValueAnimator.ofFloat(pageT, value);
        pager.setDuration(240);
        pager.setInterpolator(new DecelerateInterpolator(1.6f));
        pager.addUpdateListener(a -> {
            pageT = (float) a.getAnimatedValue();
            setOpen(open);
        });
        pager.start();
        if (value == 1) RemoteService.sendMac("queue_get", new JSONObject());
    }

    /** Le clavier : la fenêtre prend le focus le temps de taper, puis le rend. */
    private void setTyping(boolean on) {
        if (typing == on || params == null) return;
        typing = on;
        if (on) params.flags &= ~WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE;
        else params.flags |= WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE;
        try {
            wm.updateViewLayout(host, params);
        } catch (RuntimeException ignored) {
        }
    }

    // Ces messages arrivent dès la connexion, avant que l'îlot ait été construit (pas d'autorisation, ou
    // rien en lecture) : on les retient et on les donne à la page une fois construite.
    private JSONObject lastQueue;
    void queueMessage(JSONObject m) { lastQueue = m; if (upNext != null) upNext.queue(m); }
    void searchMessage(JSONObject m) { if (upNext != null) upNext.found(m); }
    void addedMessage(JSONObject m) { if (upNext != null) upNext.added(m); }

    // --- Actions ------------------------------------------------------------------------

    private void command(String action) {
        Now now = last;
        if (now == null) return;
        if (now.mac) {
            RemoteService.macCommand(action, null);
            return;
        }
        MediaController c = PhoneWatch.phoneController();
        if (c == null) return;
        switch (action) {
            case "toggle": if (now.playing) c.getTransportControls().pause(); else c.getTransportControls().play(); break;
            case "next": c.getTransportControls().skipToNext(); break;
            case "previous": c.getTransportControls().skipToPrevious(); break;
            default: break;
        }
    }

    private void seek(float fraction, boolean done) {
        Now now = last;
        if (now == null || now.duration <= 0) return;
        long ms = (long) (now.duration * fraction);
        if (!done) {
            now.position = ms;
            now.at = SystemClock.elapsedRealtime();
            updateTimes(now);
            return;
        }
        if (now.mac) RemoteService.macCommand("seek", ms / 1000.0);
        else {
            MediaController c = PhoneWatch.phoneController();
            if (c != null) c.getTransportControls().seekTo(ms);
        }
    }

    private void copy() {
        Now now = last;
        if (now == null) return;
        android.content.ClipboardManager clip = ctx.getSystemService(android.content.ClipboardManager.class);
        clip.setPrimaryClip(android.content.ClipData.newPlainText("titre", now.title + " · " + now.artist));
    }

    // --- Les petites vues ---------------------------------------------------------------

    /** Les barres qui dansent (décoratif) : 5 barres de 2,5 dp, comme sur le Mac, 30 images par seconde. */
    private final class BarsView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private int[] colors = {Color.WHITE};
        private boolean running;
        private final Runnable step = new Runnable() {
            @Override public void run() {
                invalidate();
                if (running && isAttachedToWindow()) postDelayed(this, 33);
            }
        };

        BarsView(Context c) { super(c); }

        void setLook(int[] c) { colors = c; invalidate(); }

        void run(boolean on) {
            if (on == running) { invalidate(); return; }
            running = on;
            if (on) post(step); else invalidate();
        }

        @Override protected void onDraw(Canvas canvas) {
            float t = SystemClock.uptimeMillis() / 1000f;
            for (int i = 0; i < 5; i++) {
                float scale;
                if (running) {
                    // Triangle entre 0,25 et 1, période propre à chaque barre.
                    float period = 0.32f + ((i * 3) % 5) * 0.07f;
                    float x = (t / period + i * 0.17f) % 2f;
                    scale = 0.25f + 0.75f * (x < 1 ? x : 2 - x);
                } else scale = 0.2f;
                float h = dp(14) * scale, cx = dp(1.25f) + i * dp(4.5f) + dp(1.25f);
                paint.setColor(mix(colors[0], colors[colors.length - 1], i / 4f));
                canvas.drawRoundRect(cx - dp(1.25f), (getHeight() - h) / 2, cx + dp(1.25f), (getHeight() + h) / 2,
                        dp(1.25f), dp(1.25f), paint);
            }
        }

        @Override protected void onDetachedFromWindow() { running = false; super.onDetachedFromWindow(); }
    }

    private static int mix(int a, int b, float f) {
        return Color.rgb((int) (Color.red(a) + (Color.red(b) - Color.red(a)) * f),
                (int) (Color.green(a) + (Color.green(b) - Color.green(a)) * f),
                (int) (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * f));
    }

    /** La barre de progression : 6 dp, fond blanc à 18 %, remplissage de la couleur choisie. */
    private final class ProgressView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private float fraction;
        private int[] colors = {Color.WHITE};
        boolean dragging;
        Seek onSeek = (f, d) -> { };

        ProgressView(Context c) { super(c); }

        void setLook(int[] c) { colors = c; invalidate(); }
        void setFraction(float f) { fraction = Math.min(Math.max(f, 0), 1); invalidate(); }

        @Override protected void onDraw(Canvas canvas) {
            float top = (getHeight() - dp(6)) / 2f, r = dp(3);
            paint.setShader(null);
            paint.setColor(0x2EFFFFFF);
            canvas.drawRoundRect(0, top, getWidth(), top + dp(6), r, r, paint);
            float w = getWidth() * fraction;
            if (w <= 0) return;
            paint.setShader(colors.length > 1 ? new LinearGradient(0, 0, w, 0, colors[0], colors[colors.length - 1], Shader.TileMode.CLAMP) : null);
            paint.setColor(colors[0]);
            canvas.drawRoundRect(0, top, w, top + dp(6), r, r, paint);
        }

        @Override public boolean onTouchEvent(MotionEvent e) {
            float f = Math.min(Math.max(e.getX() / getWidth(), 0), 1);
            switch (e.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                case MotionEvent.ACTION_MOVE:
                    dragging = true;
                    getParent().requestDisallowInterceptTouchEvent(true);
                    setFraction(f);
                    onSeek.to(f, false);
                    return true;
                case MotionEvent.ACTION_UP:
                    dragging = false;
                    onSeek.to(f, true);
                    return true;
                case MotionEvent.ACTION_CANCEL:
                    dragging = false;
                    return true;
                default:
                    return super.onTouchEvent(e);
            }
        }
    }
}
