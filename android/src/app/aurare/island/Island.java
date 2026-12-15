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
import android.view.Choreographer;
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
    private static final float PILL_W = 196, PILL_H = 30, OPEN_W = 340, SIDE = 22;   // SIDE : la même marge à gauche, à droite et en haut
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
    private TextView title, artist, tag, left, right, handoffB;
    private ProgressView progress;
    private ImageView shuffleB, prevB, playB, nextB, repeatB, copyB;
    private WindowManager.LayoutParams params;
    private float open;                 // 0 replié, 1 déplié (pendant l'animation, entre les deux)
    private int cutoutTop, cutoutBottom;     // px : le trou de la caméra (ou la barre d'état, faute de trou)
    private int holeW, holeDx;               // px : sa largeur et son écart au milieu de l'écran
    private float nudgeX, nudgeY, nudgeW;    // dp : calibrage réglé par Andy dans les réglages
    /** Réglages ouverts : l'îlot se montre avec un faux titre, pour qu'on puisse le caler sur la caméra. */
    static boolean calibrating;
    // Page 2 (« À suivre », Mac seulement).
    private UpNext upNext;
    private LinearLayout queueBox;
    private int page;                   // 0 lecteur, 1 « À suivre »
    private float pageT;                // 0..1, pendant le glissement entre les deux
    private boolean typing;
    private float downX, downY, downLocalY;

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
        nudgeX = prefs.getFloat("nudge.x", 0);
        nudgeY = prefs.getFloat("nudge.y", 0);
        nudgeW = prefs.getFloat("nudge.w", 0);
    }

    /** Le calibrage a changé (réglages) : on relit et on replace. */
    void recalibrate() {
        android.content.SharedPreferences prefs = ctx.getSharedPreferences("island", Context.MODE_PRIVATE);
        nudgeX = prefs.getFloat("nudge.x", 0);
        nudgeY = prefs.getFloat("nudge.y", 0);
        nudgeW = prefs.getFloat("nudge.w", 0);
        if (shown) { if (!expanded) fixWindow(false); setOpen(open); }
    }

    /** Les réglages s'ouvrent ou se ferment : l'îlot de calibrage apparaît ou part. */
    void calibrationChanged() { refresh(); }

    /** Largeur réelle de l'écran, telle que la voit le gestionnaire de fenêtres (et non les ressources de l'appli). */
    private int screenW() {
        try {
            int w = wm.getMaximumWindowMetrics().getBounds().width();
            int h = wm.getMaximumWindowMetrics().getBounds().height();
            if (w > 0) return Math.min(w, h > 0 ? Math.max(Math.min(w, h), 1) : w);   // portrait : la petite dimension
        } catch (RuntimeException ignored) {
        }
        return ctx.getResources().getDisplayMetrics().widthPixels;
    }

    private int openW() {
        int screen = screenW();
        return Math.min(dp(OPEN_W), screen - dp(44));
    }

    /** Largeur de la pilule repliée : le trou, plus une aile de chaque côté. */
    private int pillW() {
        float base = holeW > 0 ? Math.max(holeW + dp(2 * 46), dp(150)) : dp(PILL_W);
        return Math.round(base + dp(nudgeW));
    }

    private Now calibration;
    private Now calibrationNow() {
        if (calibration == null) {
            calibration = new Now();
            calibration.mac = false;
            calibration.title = "Mirror";
            calibration.artist = "Réglage de la position";
            calibration.playing = true;
            calibration.tint = 0xFFB4B1C2;
        }
        return calibration;
    }

    static boolean allowed(Context context) {
        return IslandService.instance != null || Settings.canDrawOverlays(context);
    }

    // --- Ce qui arrive ------------------------------------------------------------------

    /** Le Mac annonce son état (`null` : rien en lecture, ou plus relié). */
    // Position lâchée à la main : pendant 2,5 s on ne laisse pas une réponse tardive (ancienne position) faire sauter la barre.
    private long seekTarget, seekAt, seekUntil;
    private boolean seekOnMac;

    private void holdSeek(Now n) {
        long t = SystemClock.elapsedRealtime();
        if (n == null || t > seekUntil || n.mac != seekOnMac) return;
        long expected = seekTarget + (n.playing ? t - seekAt : 0);
        if (Math.abs(n.now() - expected) > 2500) {
            n.position = expected;
            n.at = t;
        }
    }

    void macChanged(Now now) {
        holdSeek(now);
        transition(true, mac, now);
        mac = now;
        refresh();
    }

    /** Une app du téléphone a changé. */
    void phoneChanged() {
        Now next = PhoneWatch.phoneNow();
        holdSeek(next);
        transition(false, phone, next);
        phone = next;
        if (last != null && !last.mac && upNext != null) feedPhoneQueue(false);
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

    // Source montrée : celle qui a démarré en dernier. Elle reste là même en pause (la personne ne veut pas
    // que l'îlot saute tout seul vers l'autre) ; seule une autre source qui DÉMARRE, ou un tap sur l'étiquette,
    // la change. Si la source choisie reste en pause plus de IDLE_MS, l'îlot passe à l'autre qui joue.
    private Boolean focusMac;          // null : pas encore de choix
    private long focusPausedAt;

    /** Une source se met à jour : on note si elle vient de démarrer ou de se mettre en pause. */
    private void transition(boolean onMac, Now before, Now after) {
        boolean was = before != null && before.playing, is = after != null && after.playing;
        if (is && !was) focusMac = onMac;
        if (was && !is && focusMac != null && focusMac == onMac) focusPausedAt = SystemClock.elapsedRealtime();
    }

    /** Toucher l'étiquette : montrer l'autre source (si elle existe). */
    private void switchSource() {
        Now now = last;
        if (now == null) return;
        if ((now.mac ? phone : mac) == null) return;
        focusMac = !now.mac;
        focusPausedAt = SystemClock.elapsedRealtime();
        refresh();
    }

    /** Ce qu'on montre. */
    private Now current() {
        Now mine = focusMac == null ? null : focusMac ? mac : phone;
        Now other = focusMac == null ? null : focusMac ? phone : mac;
        if (mine != null) {
            if (mine.playing) return mine;
            if (other != null && other.playing
                    && !(expanded || SystemClock.elapsedRealtime() - focusPausedAt < IDLE_MS)) return other;
            if (other == null || !other.playing) {
                if (expanded || SystemClock.elapsedRealtime() - pausedSince < IDLE_MS) return mine;
                return null;
            }
            return mine;
        }
        if (mac != null && mac.playing) return mac;
        if (phone != null && phone.playing) return phone;
        if (calibrating && mac == null && phone == null) return calibrationNow();
        Now paused = mac != null ? mac : phone;
        if (paused == null) return calibrating ? calibrationNow() : null;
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
        if (!playing || (now != null && !now.playing)) main.postDelayed(idle, IDLE_MS + 200);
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
        params.setTitle("Mirror");
        noMoveAnimation(params);
        place();
        try {
            wm.addView(host, params);
            shown = true;
        } catch (RuntimeException e) {
            shown = false;
            return;
        }
        setOpen(0);
        // Apparition : la pilule sort de la caméra en grandissant (fondu + léger rebond).
        island.setPivotX(pillW() / 2f);   // du milieu, pas du coin gauche
        island.setPivotY(pillH() / 2f);
        island.setAlpha(0);
        island.setScaleX(.55f);
        island.setScaleY(.55f);
        island.animate().alpha(1).scaleX(1).scaleY(1).setDuration(380)
                .setInterpolator(new android.view.animation.OvershootInterpolator(1.3f)).start();
        // Le vrai trou de la caméra n'est connu qu'une fois la fenêtre posée.
        host.post(this::measureHole);
    }

    /** Certaines versions d'Android font glisser une fenêtre qui change de taille : on le leur interdit (si possible). */
    private static void noMoveAnimation(WindowManager.LayoutParams p) {
        try {
            java.lang.reflect.Field flags = WindowManager.LayoutParams.class.getField("privateFlags");
            flags.setInt(p, flags.getInt(p) | 0x00000040);   // PRIVATE_FLAG_NO_MOVE_ANIMATION
        } catch (ReflectiveOperationException | RuntimeException ignored) {
        }
    }

    // --- L'icône de la source (Musique, Dia, Apple Music du téléphone…) devant « Sur le Mac » ---------

    private final java.util.Map<String, Drawable> icons = new java.util.HashMap<>();
    private final java.util.Set<String> asked = new java.util.HashSet<>();

    private void showSourceIcon(Now now) {
        String key = now.mac ? now.appBundle : now.app;
        Drawable icon = key == null || key.isEmpty() ? null : icons.get(key);
        if (icon == null && key != null && !key.isEmpty() && asked.add(key)) {
            if (now.mac) {
                RemoteService.fetchAppIcon(key, bitmap -> {
                    if (bitmap == null) { asked.remove(key); return; }
                    icons.put(key, new android.graphics.drawable.BitmapDrawable(ctx.getResources(), bitmap));
                    if (last != null) draw(last);
                });
            } else {
                try {
                    icons.put(key, ctx.getPackageManager().getApplicationIcon(key));
                    icon = icons.get(key);
                } catch (Exception ignored) {
                }
            }
        }
        if (icon != null) {
            Drawable copy = icon.getConstantState() == null ? icon : icon.getConstantState().newDrawable().mutate();
            copy.setBounds(0, 0, dp(14), dp(14));
            tag.setCompoundDrawablesRelative(copy, null, null, null);
            tag.setCompoundDrawablePadding(dp(5));
            tag.setPadding(dp(5), dp(1), dp(8), dp(2));
        } else {
            tag.setCompoundDrawablesRelative(null, null, null, null);
            tag.setPadding(dp(8), dp(1), dp(8), dp(2));
        }
    }

    /** Volet des notifications ouvert : l'îlot s'efface (et ne reçoit plus les touchers) puis revient. */
    void setCovered(boolean covered) {
        shadeCovered = covered;
        applyCovered();
    }

    /** Le panneau de volume du système s'affiche (derrière l'îlot) : on s'efface un instant pour qu'on le voie. */
    void aside(long ms) {
        asideCovered = true;
        applyCovered();
        main.removeCallbacks(asideEnd);
        main.postDelayed(asideEnd, ms);
    }

    private final Runnable asideEnd = () -> { asideCovered = false; applyCovered(); };
    private boolean shadeCovered, asideCovered;

    private void applyCovered() {
        boolean covered = shadeCovered || asideCovered;
        if (!shown || host == null || params == null) return;
        if (covered) params.flags |= WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE;
        else params.flags &= ~WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE;
        try {
            wm.updateViewLayout(host, params);
        } catch (RuntimeException ignored) {
        }
        host.animate().cancel();
        host.animate().alpha(covered ? 0f : 1f).setDuration(160).start();
    }

    private void hide() { hide(true); }

    private void hide(boolean animate) {
        if (!shown) return;
        shown = false;
        expanded = false;
        tight = false;
        winY = 0;
        main.removeCallbacks(tightenRun);
        openSpring.stop();
        queueSpring.stop();
        // Disparition : la pilule rentre dans la caméra avant que la fenêtre ne soit retirée.
        final View gone = host;
        final View pillGone = island;
        final Runnable remove = () -> {
            try {
                wm.removeView(gone);
            } catch (RuntimeException ignored) {   // déjà retirée
            }
        };
        pillGone.animate().cancel();
        if (!animate) {
            remove.run();   // on refait l'îlot : l'ancienne fenêtre part tout de suite, jamais de fantôme
        } else {
            // Filet de sécurité : si l'animation ne finit pas (fenêtre cachée, volet des notifications), la fenêtre part quand même.
            new android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(remove, 500);
        }
        pillGone.setPivotX(pillGone.getWidth() / 2f);
        pillGone.setPivotY(pillGone.getHeight() / 2f);
        pillGone.animate().alpha(0).scaleX(.55f).scaleY(.55f).setDuration(240)
                .setInterpolator(new android.view.animation.AccelerateInterpolator())
                .withEndAction(remove).start();
        pillBars.run(false);
        bars.run(false);
        main.removeCallbacks(tick);
    }

    void destroy() {
        main.removeCallbacksAndMessages(null);
        hide(false);
    }

    /** Premier essai avant que la fenêtre existe : l'écran sait où est le trou (sinon, on devine). */
    private void place() {
        Rect hole = null;
        try {
            DisplayCutout cut = ctx.getSystemService(android.hardware.display.DisplayManager.class)
                    .getDisplay(Display.DEFAULT_DISPLAY).getCutout();
            if (cut != null && !cut.getBoundingRects().isEmpty()) hole = cut.getBoundingRects().get(0);
        } catch (RuntimeException ignored) {
        }
        useHole(hole, 0);
    }

    /** Une fois la fenêtre posée : les marges de la fenêtre disent mieux où est la caméra (ou la barre d'état). */
    private void measureHole() {
        if (!shown) return;
        Rect hole = null;
        // Les coordonnées de l'écran (pas celles de la fenêtre, qui est plus étroite et décalée).
        try {
            DisplayCutout cut = ctx.getSystemService(android.hardware.display.DisplayManager.class)
                    .getDisplay(Display.DEFAULT_DISPLAY).getCutout();
            hole = nearestHole(cut);
        } catch (RuntimeException ignored) {
        }
        WindowInsets insets = host.getRootWindowInsets();
        int bar = insets == null ? 0 : insets.getInsets(WindowInsets.Type.statusBars()).top;
        if (hole == null && insets != null) {
            hole = nearestHole(insets.getDisplayCutout());
            if (hole != null) {
                int[] at = new int[2];
                host.getLocationOnScreen(at);
                hole.offset(at[0], at[1]);   // ces marges-là sont relatives à la fenêtre
            }
        }
        useHole(hole, bar);
        if (!expanded) fixWindow(false);
        setOpen(open);
    }

    /** Le trou le plus proche du haut et du milieu de l'écran. */
    private Rect nearestHole(DisplayCutout cut) {
        if (cut == null || cut.getBoundingRects().isEmpty()) return null;
        int screen = screenW();
        Rect best = null;
        for (Rect r : cut.getBoundingRects())
            if (r.top <= dp(12) && (best == null || Math.abs(r.centerX() - screen / 2) < Math.abs(best.centerX() - screen / 2))) best = new Rect(r);
        return best;
    }

    private void useHole(Rect hole, int statusBar) {
        int screen = screenW();
        if (hole != null) {
            cutoutTop = hole.top;
            cutoutBottom = hole.bottom;
            holeW = hole.width();
            holeDx = hole.centerX() - screen / 2;
        } else {
            // Pas de trou connu : au milieu de la barre d'état.
            int bar = statusBar > 0 ? statusBar : dp(24);
            cutoutTop = bar / 4;
            cutoutBottom = bar - bar / 4;
            holeW = 0;
            holeDx = 0;
        }
    }

    // --- Construction -------------------------------------------------------------------

    private int dp(float v) {
        return Math.round(v * density);
    }

    private void build() {
        host = new FrameLayout(ctx);
        host.setClipChildren(false);
        host.setClipToPadding(false);
        island = new FrameLayout(ctx) {
            // Un glissé surtout vertical (bas : « À suivre », haut : refermer) ne vole ni les boutons ni la barre.
            @Override public boolean onInterceptTouchEvent(MotionEvent e) {
                if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { downX = e.getRawX(); downY = e.getRawY(); downLocalY = e.getY(); }
                if (e.getActionMasked() == MotionEvent.ACTION_MOVE && expanded) {
                    float dx = e.getRawX() - downX, dy = e.getRawY() - downY;
                    // Dans la liste ouverte, c'est elle qui défile et qui balaie ses lignes.
                    if (pageT > 0.5f && downLocalY > box.getMeasuredHeight()) return false;
                    return Math.abs(dy) > dp(14) && Math.abs(dy) > Math.abs(dx) * 1.5f;
                }
                return false;
            }
        };
        island.setBackground(black(PILL_H / 2));
        island.setClipToOutline(true);
        island.setClipChildren(true);
        host.addView(island, new FrameLayout.LayoutParams(dp(PILL_W), dp(PILL_H), Gravity.TOP | Gravity.CENTER_HORIZONTAL));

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
        island.addView(pill, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        pill.setOnClickListener(v -> setExpanded(true));

        // Déplié : le lecteur.
        box = new LinearLayout(ctx);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setAlpha(0);
        box.setVisibility(View.INVISIBLE);
        FrameLayout.LayoutParams bl = new FrameLayout.LayoutParams(openW(), ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        island.addView(box, bl);

        upNext = new UpNext(ctx, new UpNext.Host() {
            @Override public void send(String type, JSONObject message) {
                // Même liste des deux côtés : quand c'est le téléphone qui joue, elle parle à son lecteur, pas au Mac.
                if (last != null && !last.mac) {
                    if (type.equals("queue_play")) PhoneWatch.playQueueItem(message.optString("key"));
                    return;
                }
                RemoteService.sendMac(type, message);
            }
            @Override public void art(String path, java.util.function.Consumer<Bitmap> done) {
                if (path.startsWith("pq:")) done.accept(PhoneWatch.queueArt(path.substring(3)));
                else RemoteService.fetchArt(path, done);
            }
            @Override public void typing(boolean on) { setTyping(on); }
            @Override public void resized() { queueResized(); }
        });
        queueBox = new LinearLayout(ctx);
        queueBox.addView(upNext.view, new LinearLayout.LayoutParams(-1, upNext.heightPx()));
        queueBox.setAlpha(0);
        queueBox.setVisibility(View.INVISIBLE);
        island.addView(queueBox, new FrameLayout.LayoutParams(openW(), ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.CENTER_HORIZONTAL));

        LinearLayout head = new LinearLayout(ctx);
        head.setOrientation(LinearLayout.HORIZONTAL);
        art = new ImageView(ctx);
        art.setScaleType(ImageView.ScaleType.CENTER_CROP);
        round(art, 14);
        head.addView(art, new LinearLayout.LayoutParams(dp(64), dp(64)));
        LinearLayout text = new LinearLayout(ctx);
        text.setOrientation(LinearLayout.VERTICAL);
        title = label(17, Typeface.create(Typeface.create("sans-serif-medium", Typeface.NORMAL), 700, false), Color.WHITE);   // gras, comme le Mac
        artist = label(14, Typeface.create("sans-serif-medium", Typeface.NORMAL), 0x99FFFFFF);
        tag = label(11, Typeface.DEFAULT_BOLD, 0xB0FFFFFF);
        tag.setPadding(dp(8), dp(1), dp(8), dp(2));
        GradientDrawable chip = new GradientDrawable();
        chip.setColor(0x1AFFFFFF);
        chip.setCornerRadius(dp(99));
        tag.setBackground(chip);
        tag.setOnClickListener(v -> switchSource());
        text.addView(title);
        text.addView(artist);
        LinearLayout.LayoutParams tl = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tl.topMargin = dp(7);
        // Étiquette de la source, et (quand ça joue sur le Mac) le bouton pour reprendre ici, sur le téléphone.
        LinearLayout tagRow = new LinearLayout(ctx);
        tagRow.setOrientation(LinearLayout.HORIZONTAL);
        tagRow.addView(tag);
        handoffB = label(11, Typeface.DEFAULT_BOLD, 0xFF000000);
        handoffB.setPadding(dp(8), dp(1), dp(8), dp(2));
        GradientDrawable chip2 = new GradientDrawable();
        chip2.setColor(0xE6FFFFFF);
        chip2.setCornerRadius(dp(99));
        handoffB.setBackground(chip2);
        handoffB.setText("Reprendre ici");
        handoffB.setOnClickListener(v -> handoff());
        LinearLayout.LayoutParams hl = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        hl.leftMargin = dp(6);
        tagRow.addView(handoffB, hl);
        text.addView(tagRow, tl);
        LinearLayout.LayoutParams textLp = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1);
        textLp.leftMargin = dp(12);
        head.addView(text, textLp);
        // Comme sur le Mac : l'étoile et les barres sur la même ligne, en haut à droite, à hauteur du titre.
        LinearLayout side = new LinearLayout(ctx);
        side.setOrientation(LinearLayout.HORIZONTAL);
        side.setGravity(Gravity.CENTER_VERTICAL);
        copyB = button("sym_doc_on_doc", 13, v -> copy());
        star = button("sym_star", 14, v -> command("favorite"));
        side.addView(copyB, new LinearLayout.LayoutParams(dp(34), dp(28)));
        side.addView(star, new LinearLayout.LayoutParams(dp(34), dp(28)));
        bars = new BarsView(ctx);
        LinearLayout.LayoutParams barsLp = new LinearLayout.LayoutParams(dp(22), dp(14));
        barsLp.leftMargin = dp(2);
        side.addView(bars, barsLp);
        LinearLayout.LayoutParams sl = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(28));
        sl.leftMargin = dp(4);
        sl.topMargin = -dp(2);
        head.addView(side, sl);
        box.addView(head);

        LinearLayout time = new LinearLayout(ctx);
        time.setGravity(Gravity.CENTER_VERTICAL);
        left = label(12, Typeface.create(Typeface.create("sans-serif-medium", Typeface.NORMAL), 600, false), 0x99FFFFFF);
        right = label(12, Typeface.create(Typeface.create("sans-serif-medium", Typeface.NORMAL), 600, false), 0x99FFFFFF);
        left.setTypeface(Typeface.create(Typeface.MONOSPACE, 600, false));
        right.setTypeface(Typeface.create(Typeface.MONOSPACE, 600, false));
        right.setGravity(Gravity.END);
        progress = new ProgressView(ctx);
        progress.onSeek = this::seek;
        time.addView(left, new LinearLayout.LayoutParams(dp(40), ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams pl = new LinearLayout.LayoutParams(0, dp(14), 1);
        pl.leftMargin = dp(6);
        pl.rightMargin = dp(6);
        time.addView(progress, pl);
        time.addView(right, new LinearLayout.LayoutParams(dp(44), ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams tm = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tm.topMargin = dp(18);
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
        cm.topMargin = dp(10);
        box.addView(controls, cm);
        box.setPadding(dp(SIDE), 0, dp(SIDE), dp(24));

        // Un toucher à côté referme ; un glissé vers le haut aussi.
        host.setOnTouchListener((v, e) -> {
            if (e.getAction() == MotionEvent.ACTION_OUTSIDE && expanded && !typing) setExpanded(false);
            // Un toucher dans la fenêtre mais à côté de l'îlot referme aussi (pas seulement le glissé vers le haut).
            if (e.getAction() == MotionEvent.ACTION_DOWN && expanded) {
                int[] at = new int[2];
                island.getLocationOnScreen(at);
                boolean inside = e.getRawX() >= at[0] && e.getRawX() <= at[0] + island.getWidth()
                        && e.getRawY() >= at[1] && e.getRawY() <= at[1] + island.getHeight();
                if (!inside) { if (typing) upNext.hideKeyboard(); else setExpanded(false); }
            }
            return false;
        });
        island.setOnTouchListener(new View.OnTouchListener() {
            @Override public boolean onTouch(View v, MotionEvent e) {
                if (!expanded) return false;
                if (e.getAction() == MotionEvent.ACTION_DOWN) { downX = e.getRawX(); downY = e.getRawY(); }
                if (e.getAction() == MotionEvent.ACTION_UP) {
                    float dx = e.getRawX() - downX, dy = e.getRawY() - downY;
                    boolean vertical = Math.abs(dy) > Math.abs(dx);
                    if (vertical && dy > dp(36) && pagesOn() && page == 0) setPage(1);         // vers le bas : « À suivre »
                    else if (vertical && -dy > dp(36)) { if (page == 1) setPage(0); else setExpanded(false); }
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
        // Le ressort du Mac (`Theme.hover` : 0,3 s, rebond) : on s'enfonce vite, on revient en rebondissant.
        v.setOnTouchListener((view, e) -> {
            if (e.getAction() == MotionEvent.ACTION_DOWN)
                view.animate().cancel();
            if (e.getAction() == MotionEvent.ACTION_DOWN)
                view.animate().scaleX(Tokens.PRESS).scaleY(Tokens.PRESS).setDuration(90).setInterpolator(new android.view.animation.DecelerateInterpolator()).start();
            if (e.getAction() == MotionEvent.ACTION_UP || e.getAction() == MotionEvent.ACTION_CANCEL)
                view.animate().scaleX(1).scaleY(1).setDuration(320).setInterpolator(new android.view.animation.OvershootInterpolator(4.5f)).start();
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
        handoffB.setVisibility(now.mac && now.playing && handoffState == 0 ? View.VISIBLE : View.GONE);
        showSourceIcon(now);
        feedQueue(now);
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

    /**
     * Le ressort du Mac (`Theme.open` : réponse 0,42 s, amortissement 0,76 ; `Theme.close` : 0,36 s, 0,9),
     * joué à la main à chaque image : léger rebond à l'ouverture, arrêt net à la fermeture.
     */
    private final class Spring implements Choreographer.FrameCallback {
        float x, v, target;
        private float response = .42f, damping = .76f;
        private long lastNanos;
        private boolean running;
        private final java.util.function.Consumer<Float> frame;
        Runnable done = () -> { };

        Spring(java.util.function.Consumer<Float> frame) { this.frame = frame; }

        void to(float value, float response, float damping, Runnable end) {
            target = value;
            this.response = response;
            this.damping = damping;
            done = end == null ? () -> { } : end;
            if (running) return;
            running = true;
            lastNanos = 0;
            Choreographer.getInstance().postFrameCallback(this);
        }

        void stop() {
            running = false;
            Choreographer.getInstance().removeFrameCallback(this);
        }

        @Override public void doFrame(long nanos) {
            if (!running) return;
            if (lastNanos == 0) lastNanos = nanos;
            float dt = Math.min((nanos - lastNanos) / 1e9f, 0.032f);
            lastNanos = nanos;
            float k = (float) Math.pow(2 * Math.PI / response, 2), c = 2 * damping * (float) Math.sqrt(k);
            int steps = 4;
            for (int i = 0; i < steps; i++) {
                float h = dt / steps;
                v += (-k * (x - target) - c * v) * h;
                x += v * h;
            }
            if (Math.abs(x - target) < 0.0015f && Math.abs(v) < 0.02f) {
                x = target;
                v = 0;
                running = false;
                frame.accept(x);
                done.run();
                return;
            }
            frame.accept(x);
            Choreographer.getInstance().postFrameCallback(this);
        }
    }

    private final Spring openSpring = new Spring(t -> setOpen(t));
    private final Spring queueSpring = new Spring(t -> { pageT = t; setOpen(open); });

    private void setExpanded(boolean value) {
        if (expanded == value || !shown) return;
        loosen();
        expanded = value;
        // Déplié, l'écran reste allumé (sinon il s'éteint au bout de quelques secondes, même sur l'écran verrouillé).
        host.setKeepScreenOn(value);
        if (!value) {
            page = 0;
            upNext.reset();
            setTyping(false);
            queueSpring.to(0, .36f, .9f, null);
        } else if (last != null && last.mac) {
            RemoteService.sendMac("queue_get", new JSONObject());
        }
        Now now = current();
        if (value) {
            box.setVisibility(View.VISIBLE);
            // La fenêtre prend sa taille pleine UNE fois, avant l'animation : redimensionner une fenêtre
            // à chaque image est ce qui rendait l'ouverture saccadée.
            fixWindow(true);
        }
        if (now != null) draw(now);
        openSpring.to(value ? 1 : 0, value ? .42f : .36f, value ? .76f : .9f, () -> {
            if (!expanded) {
                box.setVisibility(View.INVISIBLE);
                fixWindow(false);
            } else {
                settle();
            }
            Now n = current();
            if (n != null) draw(n);
            refresh();
        });
    }

    // Fenêtre « serrée » : une fois l'îlot posé, la fenêtre ne couvre plus que lui. Sinon elle avale les touchers
    // autour (barre d'état, côtés, dessous) : on ne pourrait plus tirer le volet des notifications ni faire défiler
    // ce qu'il y a derrière. Pendant une animation, on la rend large (loosen) puis on la resserre (settle).
    private int winY;        // px : haut de la fenêtre quand elle est serrée
    private boolean tight;
    private final Runnable tightenRun = this::tighten;

    private void loosen() {
        main.removeCallbacks(tightenRun);
        if (!tight) return;
        tight = false;
        winY = 0;
        fixWindow(true);
        setOpen(open);
    }

    /** À appeler après un changement : resserre la fenêtre quand tout s'est calmé. */
    private void settle() {
        main.removeCallbacks(tightenRun);
        main.postDelayed(tightenRun, 500);
    }

    private void tighten() {
        if (!expanded || tight || params == null || !shown) return;
        tight = true;
        winY = Math.max(expandedTop() - dp(6), 0);
        fixWindow(true);
        setOpen(open);
    }

    /** Pleine taille (ouvert ou en cours d'ouverture) ou juste la pilule. */
    private void fixWindow(boolean full) {
        if (params == null || !shown) return;
        if (!full) { tight = false; winY = 0; }
        params.y = winY;
        int edge = dp(14);
        // Fenêtre toujours centrée sur l'écran ; fermée, juste assez large pour la pilule décalée vers la caméra.
        int shift = Math.abs(pillShift());
        params.width = full ? openW() + 2 * edge
                : Math.min(pillW() + 2 * shift + 2 * edge, screenW());
        if (full && tight) {
            // Serrée : de juste au-dessus de l'îlot à juste sous lui (la liste seulement si elle est sortie).
            int content = boxHeight() + (page == 1 ? upNext.heightPx() + dp(14) : 0);
            params.height = (expandedTop() - winY) + content + dp(10);
        } else {
            params.height = full ? expandedTop() + boxHeight() + upNext.heightPx() + dp(40) + edge : WindowManager.LayoutParams.WRAP_CONTENT;
        }
        try {
            wm.updateViewLayout(host, params);
        } catch (RuntimeException ignored) {
        }
    }

    /** Hauteur de la pilule repliée. */
    private int pillH() {
        return dp(PILL_H);   // hauteur fixe (30 dp), centrée sur la caméra
    }

    /** Décalage horizontal de la pilule repliée vers la caméra, sans sortir de l'écran. */
    private int pillShift() {
        int screen = screenW();
        int room = Math.max((screen - pillW()) / 2, 0);
        return Math.max(-room, Math.min(room, Math.round(holeDx + dp(nudgeX))));
    }

    /** Où commence la pilule (et l'îlot ouvert) : centrée sur la caméra, plus le réglage. */
    private int collapsedTop() {
        return Math.max(Math.round((cutoutTop + cutoutBottom) / 2f - pillH() / 2f + dp(nudgeY)), 0);
    }

    /** La liste a changé de hauteur : on la redimensionne et on replace l'îlot. */
    private void queueResized() {
        if (upNext == null || queueBox == null) return;
        ViewGroup.LayoutParams lp = upNext.view.getLayoutParams();
        lp.height = upNext.heightPx();
        upNext.view.setLayoutParams(lp);
        if (expanded) { loosen(); fixWindow(true); settle(); }
        setOpen(open);
    }

    /** Où commence l'îlot ouvert : juste sous la caméra, pour ne pas laisser un grand vide au-dessus du titre. */
    private int expandedTop() {
        return Math.max(collapsedTop(), cutoutBottom + dp(6));
    }

    private int topPad() { return dp(SIDE); }   // en haut, la même marge que sur les côtés

    private int boxHeight() {
        box.setPadding(dp(SIDE), topPad(), dp(SIDE), dp(SIDE));
        box.measure(View.MeasureSpec.makeMeasureSpec(openW(), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
        return box.getMeasuredHeight();
    }

    /** Une image de l'animation : taille, coins, fondu. `t` dépasse 1 un instant (le rebond du ressort). */
    private void setOpen(float t) {
        open = t;
        float tc = Math.min(Math.max(t, 0), 1);
        int boxH = boxHeight(), queueH = upNext.heightPx() + dp(14);
        float q = Math.min(Math.max(pageT, 0), 1.05f);
        float content = boxH + queueH * q;
        int pillW = pillW(), openW = openW();
        float w = pillW + (openW - pillW) * Math.max(t, 0);
        float h = pillH() + (content - pillH()) * Math.max(t, 0);
        float radius = pillH() / 2f + (Math.min(dp(44), h / 2f) - pillH() / 2f) * tc;   // coins du Mac (42)
        // Replié : à la hauteur de la caméra ; déplié : en haut de l'écran.
        int collapsedTop = collapsedTop();
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) island.getLayoutParams();
        lp.width = Math.round(w);
        lp.height = Math.round(h);
        lp.topMargin = Math.max(Math.round(collapsedTop + (expandedTop() - collapsedTop) * Math.min(Math.max(tc, 0), 1)) - winY, 0);   // déplié : juste sous la caméra
        island.setLayoutParams(lp);
        // Replié : décalé vers le trou de la caméra (et le calibrage) ; déplié : au milieu de l'écran.
        int shift = Math.round(pillShift() * (1 - tc));
        host.setPadding(0, 0, 0, 0);
        island.setTranslationX(shift);
        ((GradientDrawable) island.getBackground()).setCornerRadius(radius);
        island.invalidateOutline();
        pill.setAlpha(1 - Math.min(tc * 2.2f, 1));
        pill.setVisibility(tc > 0.45f ? View.INVISIBLE : View.VISIBLE);
        // Le contenu arrive en grandissant un peu, comme sur le Mac.
        float shownAlpha = Math.max((tc - 0.3f) / 0.7f, 0);
        box.setAlpha(shownAlpha);
        box.setPivotX(openW / 2f);
        box.setPivotY(0);
        float grow = 0.92f + 0.08f * tc;
        box.setScaleX(grow);
        box.setScaleY(grow);
        FrameLayout.LayoutParams ql = (FrameLayout.LayoutParams) queueBox.getLayoutParams();
        if (ql.topMargin != boxH) { ql.topMargin = boxH; queueBox.setLayoutParams(ql); }
        queueBox.setPadding(dp(SIDE), 0, dp(SIDE), dp(14));
        queueBox.setAlpha(shownAlpha * Math.min(q, 1));
        queueBox.setVisibility(q > 0.02f && tc > 0.4f ? View.VISIBLE : View.INVISIBLE);
    }

    // --- « À suivre » : un glissé vers le bas sous le lecteur -------------------------------------

    /** La liste « À suivre » n'existe que pour le Mac. */
    private boolean pagesOn() {
        return last != null && (!last.mac || RemoteService.linked());
    }

    /** 1 : la liste sort sous le lecteur ; 0 : elle rentre. */
    private void setPage(int value) {
        if (value == page || !expanded) return;
        loosen();
        page = value;
        if (value == 0) upNext.hideKeyboard();
        queueSpring.to(value, value == 1 ? .42f : .36f, value == 1 ? .76f : .9f, this::settle);
        if (value == 1 && last != null && last.mac) RemoteService.sendMac("queue_get", new JSONObject());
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
    void queueMessage(JSONObject m) { lastQueue = m; if (upNext != null && (last == null || last.mac)) upNext.queue(m); }

    private Boolean queueFeed;   // de quelle source vient la liste affichée (Mac : vrai)

    /** La liste suit la source montrée : celle du Mac, ou la file du lecteur du téléphone. */
    private void feedQueue(Now now) {
        if (upNext == null) return;
        boolean changed = queueFeed == null || queueFeed != now.mac;
        queueFeed = now.mac;
        if (now.mac) { if (changed && lastQueue != null) upNext.queue(lastQueue); }   // Mac : c'est lui qui envoie
        else feedPhoneQueue(changed);
    }

    private String phoneSig = "";

    /** La file du téléphone : on ne refait la liste que si elle a vraiment changé (sinon un balayage en cours se perdrait). */
    private void feedPhoneQueue(boolean force) {
        JSONObject q = PhoneWatch.queueJson();
        String sig = q.toString();
        if (!force && sig.equals(phoneSig)) return;
        phoneSig = sig;
        upNext.queue(q);
    }
    void searchMessage(JSONObject m) { if (upNext != null) upNext.found(m); }
    void addedMessage(JSONObject m) { if (upNext != null) upNext.added(m); }

    // --- Actions ------------------------------------------------------------------------

    private void command(String action) {
        Now now = last;
        if (now == null) return;
        final boolean wasPlaying = now.playing;
        if (action.equals("toggle")) {
            // Réponse tout de suite : l'icône et la barre changent avant que le lecteur ne réponde.
            now.position = now.now();
            now.at = SystemClock.elapsedRealtime();
            now.playing = !now.playing;
            draw(now);
        }
        if (now.mac) {
            RemoteService.macCommand(action, null);
            return;
        }
        if (action.equals("favorite") && now.favorite != null) { now.favorite = !now.favorite; draw(now); }
        PhoneWatch.control(ctx, action, wasPlaying);
        if (action.equals("shuffle") || action.equals("repeat")) phoneChanged();   // l'état supposé a changé
    }

    // --- Reprendre ici : la musique du Mac continue dans Apple Music du téléphone ----------------------

    private static final String APPLE_MUSIC = "com.apple.android.music";
    private int handoffState;   // 0 : rien en cours, 1 : on attend qu'Apple Music joue

    /**
     * Demande à Apple Music (téléphone) de jouer le même titre, se cale sur la même seconde, puis met le Mac
     * en pause. Le Mac continue de jouer tant qu'Apple Music n'a pas démarré : pas de silence si ça échoue.
     */
    private void handoff() {
        final Now from = last;
        if (from == null || !from.mac || handoffState != 0) return;
        handoffState = 1;
        handoffB.setVisibility(View.GONE);
        toast("Apple Music : recherche de « " + from.title + " »…");
        final String query = (from.title + " " + from.artist).trim();
        android.os.Bundle extras = new android.os.Bundle();
        extras.putString(android.provider.MediaStore.EXTRA_MEDIA_FOCUS, "vnd.android.cursor.item/audio");
        extras.putString(android.provider.MediaStore.EXTRA_MEDIA_TITLE, from.title);
        extras.putString(android.provider.MediaStore.EXTRA_MEDIA_ARTIST, from.artist);
        MediaController apple = PhoneWatch.controllerFor(APPLE_MUSIC);
        try {
            if (apple != null) {
                apple.getTransportControls().playFromSearch(query, extras);   // Apple Music déjà ouvert : sans changer d'écran
            } else {
                android.content.Intent i = new android.content.Intent(android.provider.MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH);
                i.setPackage(APPLE_MUSIC);
                i.putExtras(extras);
                i.putExtra(android.app.SearchManager.QUERY, query);
                i.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK);
                ctx.startActivity(i);
            }
        } catch (RuntimeException e) {
            handoffState = 0;
            toast("Apple Music n'a pas pu être lancé (est-il installé ?)");
            refresh();
            return;
        }
        final long started = SystemClock.elapsedRealtime();
        final Runnable[] poll = new Runnable[1];
        poll[0] = () -> {
            MediaController c = PhoneWatch.controllerFor(APPLE_MUSIC);
            android.media.MediaMetadata m = c == null ? null : c.getMetadata();
            android.media.session.PlaybackState st = c == null ? null : c.getPlaybackState();
            String t = m == null ? "" : String.valueOf(m.getString(android.media.MediaMetadata.METADATA_KEY_TITLE));
            boolean playing = st != null && st.getState() == android.media.session.PlaybackState.STATE_PLAYING;
            if (playing && sameTitle(t, from.title)) {
                // C'est le bon titre : même seconde que le Mac (+ le temps passé), puis le Mac se tait.
                c.getTransportControls().seekTo(from.now());
                RemoteService.macCommand("pause", null);
                focusMac = false;
                focusPausedAt = SystemClock.elapsedRealtime();
                handoffState = 0;
                refresh();
            } else if (SystemClock.elapsedRealtime() - started > 15000) {
                handoffState = 0;
                // On garde de quoi comprendre ce qui s'est passé (visible dans les réglages, sous « Mises à jour »).
                String seen = c == null ? "aucune session Apple Music sur le téléphone"
                        : "Apple Music " + (playing ? "joue" : "ne joue pas") + " « " + t + " »";
                ctx.getSharedPreferences("island", Context.MODE_PRIVATE).edit()
                        .putString("crash.note", "Reprendre ici : cherché « " + query + " » ; " + seen).apply();
                toast("Apple Music n'a pas lancé ce titre : le Mac continue.");
                refresh();
            } else {
                main.postDelayed(poll[0], 400);
            }
        };
        main.postDelayed(poll[0], 800);
    }

    /** Même titre malgré les « (feat. …) », « - Single », accents et majuscules. */
    private static String plain(String t) {
        String x = java.text.Normalizer.normalize(t == null ? "" : t, java.text.Normalizer.Form.NFD).replaceAll("\\p{M}", "").toLowerCase();
        x = x.replaceAll("\\(.*?\\)|\\[.*?\\]", " ").replaceAll("\\s+-\\s+.*$", " ");
        return x.replaceAll("[^a-z0-9]+", " ").trim();
    }

    private static boolean sameTitle(String a, String b) {
        String x = plain(a), y = plain(b);
        return !x.isEmpty() && !y.isEmpty() && (x.contains(y) || y.contains(x));
    }

    private void toast(String text) {
        android.widget.Toast.makeText(ctx, text, android.widget.Toast.LENGTH_SHORT).show();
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
        now.position = ms;   // la barre reste où on l'a lâchée en attendant la réponse du lecteur
        now.at = SystemClock.elapsedRealtime();
        seekTarget = ms;
        seekAt = now.at;
        seekUntil = now.at + 2500;
        seekOnMac = now.mac;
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

    /**
     * Les barres qui dansent (décoratif) : 5 barres de 2,5 dp, comme sur le Mac. Chaque barre est une vue
     * dont l'échelle est animée par le système (sur le processeur graphique, sans que l'appli ne redessine
     * rien) : c'est le « Core Animation » d'Android, et ça reste fluide.
     */
    private final class BarsView extends FrameLayout {
        private final View[] bars = new View[5];
        private final android.animation.ObjectAnimator[] waves = new android.animation.ObjectAnimator[5];
        private boolean running;

        BarsView(Context c) {
            super(c);
            setClipChildren(false);
            for (int i = 0; i < 5; i++) {
                View b = new View(c);
                GradientDrawable d = new GradientDrawable();
                d.setCornerRadius(dp(1.25f));
                d.setColor(Color.WHITE);
                b.setBackground(d);
                b.setPivotY(dp(7));
                b.setScaleY(0.2f);
                b.setLayerType(View.LAYER_TYPE_HARDWARE, null);
                FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(dp(2.5f), dp(14));
                lp.leftMargin = Math.round(dp(1.25f) + i * dp(4.5f));
                addView(b, lp);
                bars[i] = b;
            }
        }

        void setLook(int[] colors) {
            for (int i = 0; i < 5; i++)
                ((GradientDrawable) bars[i].getBackground()).setColor(mix(colors[0], colors[colors.length - 1], i / 4f));
        }

        void run(boolean on) {
            if (on == running) return;
            running = on;
            for (int i = 0; i < 5; i++) {
                if (waves[i] != null) { waves[i].cancel(); waves[i] = null; }
                if (!on) { bars[i].setScaleY(0.2f); continue; }
                android.animation.ObjectAnimator a = android.animation.ObjectAnimator.ofFloat(bars[i], View.SCALE_Y, 0.25f, 1f);
                a.setDuration(320 + ((i * 3) % 5) * 70);
                a.setRepeatCount(android.animation.ValueAnimator.INFINITE);
                a.setRepeatMode(android.animation.ValueAnimator.REVERSE);
                a.setInterpolator(new android.view.animation.AccelerateDecelerateInterpolator());
                a.setCurrentPlayTime((i * 90) % 320);
                a.start();
                waves[i] = a;
            }
        }

        @Override protected void onDetachedFromWindow() { run(false); super.onDetachedFromWindow(); }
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
