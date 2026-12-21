package app.aurare.island;

import android.os.Build;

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

/** L'îlot, étage 5 : la construction des vues (lecteur, boutons, gestes). */
abstract class IslandViews extends IslandVolume {
    IslandViews(Context context, Context window) { super(context, window); }


    // --- Construction -------------------------------------------------------------------

    int dp(float v) {
        return Math.round(v * density);
    }

    void build() {
        dockHidden = false;
        swap = null;
        backCallback = null;        // une nouvelle fenêtre : le geste retour sera réécouté
        host = new FrameLayout(ctx) {
            // Avant Android 13, le retour arrive comme une touche.
            @Override public boolean dispatchKeyEvent(android.view.KeyEvent e) {
                if (e.getKeyCode() != android.view.KeyEvent.KEYCODE_BACK || !expanded) return super.dispatchKeyEvent(e);
                if (e.getAction() == android.view.KeyEvent.ACTION_UP) setExpanded(false);
                return true;
            }
            
        };
        host.setClipChildren(false);
        host.setClipToPadding(false);
        island = new FrameLayout(ctx) {
            // Un glissé surtout vertical (bas : « À suivre », haut : refermer) ne vole ni les boutons ni la barre.
            @Override public boolean onInterceptTouchEvent(MotionEvent e) {
                if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { downX = e.getRawX(); downY = e.getRawY(); downLocalY = e.getY(); }
                if (e.getActionMasked() == MotionEvent.ACTION_MOVE && expanded && notif == null) {
                    float dx = e.getRawX() - downX, dy = e.getRawY() - downY;
                    // Dans la liste ouverte, c'est elle qui défile et qui balaie ses lignes.
                    if (pageT > 0.5f && downLocalY > box.getMeasuredHeight()) return false;
                    boolean away = card != null && card.away();
                    // Sur les notifications ou l'agenda, monter et descendre fait défiler leur liste.
                    if (Math.abs(dy) > dp(14) && Math.abs(dy) > Math.abs(dx) * 1.5f) return !away;
                    // De côté : le lecteur glisse, même parti d'un bouton. Jamais parti de la barre de lecture.
                    return page == 0 && card.paging() && Math.abs(dx) > dp(16) && Math.abs(dx) > Math.abs(dy) * 1.5f && (away || !onProgress());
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
        gauge = new VolumeGauge(ctx);
        gauge.setVisibility(View.INVISIBLE);
        pill.addView(gauge, new FrameLayout.LayoutParams(-1, -1));
        liveView = new LiveView(ctx);
        liveView.setVisibility(View.INVISIBLE);
        liveItem = null;
        pill.addView(liveView, new FrameLayout.LayoutParams(-1, -1));
        island.addView(pill, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        pill.setOnClickListener(v -> {
            // La pilule montre un minuteur, un trajet, la torche… : l'îlot s'ouvre sur son aperçu. Sinon, sur le lecteur.
            Live.Item shownLive = liveItem;
            if (shownLive != null && shownLive.kind != null && shownLive.kind != LiveRules.Kind.MIC && shownLive.kind != LiveRules.Kind.CAMERA) card.show(shownLive);
            else if (last != null && last.live) return;
            if (expanded && open < 0.05f) expanded = false;     // état resté de travers : un toucher doit toujours ouvrir
            setExpanded(true);
        });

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
                    PhoneQueue.handle(type, message, upNext::found);
                    return;
                }
                RemoteService.sendMac(type, message);
            }
            @Override public void art(String path, java.util.function.Consumer<Bitmap> done) {
                if (path.startsWith("pq:")) PhoneWatch.queueArt(ctx, path.substring(3), done);
                else if (path.startsWith("https://")) PhoneWatch.webArt(ctx, path, done);
                else RemoteService.fetchArt(path, done);
            }
            @Override public void typing(boolean on) { setTyping(on); }
            @Override public void resized() { queueResized(); }
            @Override public void launching(boolean on) { showLaunching(on); }
        });
        queueBox = new LinearLayout(ctx);
        queueBox.setClipChildren(false);         // le noir des lignes de la liste déborde dans les marges
        queueBox.setClipToPadding(false);
        queueBox.addView(upNext.view, new LinearLayout.LayoutParams(-1, upNext.heightPx()));
        agenda = new AgendaView(ctx);
        if (lastAgenda != null) agenda.set(lastAgenda);
        agenda.opened = () -> setExpanded(false);
        drop = new DropZone(ctx, island, box);
        queueBox.setAlpha(0);
        queueBox.setVisibility(View.INVISIBLE);
        island.addView(queueBox, new FrameLayout.LayoutParams(openW(), ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.CENTER_HORIZONTAL));

        head = new LinearLayout(ctx);
        head.setClipChildren(false);        // la pochette qui se rétrécit part de plus grand que sa ligne : sans ça, ses coins étaient rognés
        head.setOrientation(LinearLayout.HORIZONTAL);
        art = new ImageView(ctx);
        art.setScaleType(ImageView.ScaleType.CENTER_CROP);
        round(art, 14);
        head.addView(art, new LinearLayout.LayoutParams(dp(64), dp(64)));
        LinearLayout text = new LinearLayout(ctx);
        text.setOrientation(LinearLayout.VERTICAL);
        title = label(17, Type.of(ctx, 700), Color.WHITE);   // gras, comme le Mac
        artist = label(14, Type.of(ctx, 500), 0x99FFFFFF);
        tag = label(11, Type.of(ctx, 600), 0xB0FFFFFF);
        tag.setPadding(0, dp(1), dp(8), dp(2));
        tag.setMaxWidth(dp(130));       // la puce « Reprendre ici » doit toujours rester visible à côté
        // Comme sur le Mac : la pochette et le titre ouvrent l'album (ou la playlist), le nom ouvre l'artiste.
        art.setOnClickListener(v -> toggleBigCover());      // le titre, lui, ouvre l'album
        title.setOnClickListener(v -> openPage(false));
        artist.setOnClickListener(v -> openPage(true));
        LinearLayout names = new LinearLayout(ctx);
        names.setOrientation(LinearLayout.VERTICAL);
        // En largeur « selon le texte » : sinon un nouveau titre gardait la largeur du précédent, coupé par des « … ».
        names.addView(title, new LinearLayout.LayoutParams(-2, -2));
        names.addView(artist, new LinearLayout.LayoutParams(-2, -2));
        this.names = names;
        FrameLayout nameBox = new FrameLayout(ctx);
        nameBox.addView(names, new FrameLayout.LayoutParams(-2, -2));
        shimmer = new LaunchShimmer(ctx);
        nameBox.addView(shimmer, new FrameLayout.LayoutParams(-1, dp(38), Gravity.CENTER_VERTICAL));
        text.addView(nameBox, new LinearLayout.LayoutParams(-1, -2));
        LinearLayout.LayoutParams tl = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tl.topMargin = dp(7);
        // Étiquette de la source, et (quand ça joue sur le Mac) le bouton pour reprendre ici, sur le téléphone.
        LinearLayout tagRow = new LinearLayout(ctx);
        tagRow.setOrientation(LinearLayout.HORIZONTAL);
        // L'icône de l'app qui joue, toujours devant la qualité (comme sur le Mac).
        tagIcon = new ImageView(ctx);
        LinearLayout.LayoutParams il = new LinearLayout.LayoutParams(dp(14), dp(14));
        il.gravity = Gravity.CENTER_VERTICAL;
        il.rightMargin = dp(5);
        tagRow.addView(tagIcon, il);
        LinearLayout.LayoutParams gl = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        gl.gravity = Gravity.CENTER_VERTICAL;
        tagRow.addView(tag, gl);
        outTag = label(10, Type.of(ctx, 500), 0x66FFFFFF);
        outTag.setSingleLine(true);
        outTag.setEllipsize(android.text.TextUtils.TruncateAt.END);
        outTag.setMaxWidth(dp(120));
        LinearLayout.LayoutParams ol = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        ol.gravity = Gravity.CENTER_VERTICAL;
        tagRow.addView(outTag, ol);
        handoffB = label(11, Type.of(ctx, 600), 0xFF000000);
        handoffB.setPadding(dp(8), dp(1), dp(8), dp(2));
        GradientDrawable chip2 = new GradientDrawable();
        chip2.setColor(0xE6FFFFFF);
        chip2.setCornerRadius(dp(99));
        handoffB.setBackground(chip2);
        handoffB.setOnClickListener(v -> { if (fileUri != null) openFile(); else if (fileCancel != null) fileCancel.run(); else fileClose(); });
        LinearLayout.LayoutParams hl = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        hl.leftMargin = dp(6);
        tagRow.addView(handoffB, hl);
        FrameLayout tagBox = new FrameLayout(ctx);
        tagBox.addView(tagRow, new FrameLayout.LayoutParams(-2, -2));
        inlineGauge = new VolumeGauge(ctx);
        inlineGauge.wide = true;
        inlineGauge.setVisibility(View.INVISIBLE);
        tagBox.addView(inlineGauge, new FrameLayout.LayoutParams(dp(98), dp(16)));
        tagLine = tagRow;
        text.addView(tagBox, tl);
        LinearLayout.LayoutParams textLp = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1);
        textLp.leftMargin = dp(12);
        head.addView(text, textLp);
        headText = text;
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
        headSide = side;
        bigWrap = new FrameLayout(ctx);             // la pochette agrandie, au-dessus du titre
        bigWrap.setClipChildren(false);
        bigWrap.setPadding(0, 0, 0, dp(12));
        bigWrap.setVisibility(View.GONE);
        box.addView(bigWrap);
        box.addView(head);

        LinearLayout time = new LinearLayout(ctx);
        time.setGravity(Gravity.CENTER_VERTICAL);
        left = label(12, Type.of(ctx, 600), 0x99FFFFFF);
        right = label(12, Type.of(ctx, 600), 0x99FFFFFF);
        left.setFontFeatureSettings("tnum");
        right.setFontFeatureSettings("tnum");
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
        timeRow = time;

        controls = new LinearLayout(ctx);
        controls.setGravity(Gravity.CENTER);
        shuffleB = button("sym_shuffle", 14, v -> command("shuffle"));
        prevB = button("sym_backward_fill", 18, v -> command("previous"));
        playB = button("sym_pause_fill", 26, v -> command("toggle"));
        nextB = button("sym_forward_fill", 18, v -> command("next"));
        repeatB = button("sym_repeat", 14, v -> command("repeat"));
        for (View v : new View[]{shuffleB, prevB, playB, nextB, repeatB}) {
            LinearLayout.LayoutParams cl = new LinearLayout.LayoutParams(dp(34), dp(30));
            cl.leftMargin = cl.rightMargin = dp(3);
            controls.addView(v, cl);
        }
        deviceB = button("sym_laptopcomputer_and_iphone", 13, v -> { if (deviceMenu != null) closeDevices(); else openDevices(); });
        FrameLayout controlsRow = new FrameLayout(ctx);
        controlsRow.setClipChildren(false);
        controlsRow.addView(controls, new FrameLayout.LayoutParams(-1, -2));
        FrameLayout.LayoutParams dv = new FrameLayout.LayoutParams(dp(34), dp(30), Gravity.END | Gravity.CENTER_VERTICAL);
        controlsRow.addView(deviceB, dv);
        earsB = button("sym_airpods", 14, v -> { if (deviceMenu != null) closeDevices(); else openEars(); });
        earsB.setVisibility(View.GONE);
        controlsRow.addView(earsB, new FrameLayout.LayoutParams(dp(34), dp(30), Gravity.START | Gravity.CENTER_VERTICAL));
        LinearLayout.LayoutParams cm = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cm.topMargin = dp(10);
        box.setClipChildren(false);
        box.addView(controlsRow, cm);
        controlsBar = controlsRow;
        box.setPadding(dp(SIDE), 0, dp(SIDE), dp(24));

        // Un toucher à côté referme ; un glissé vers le haut aussi.
        host.setOnTouchListener((v, e) -> {
            // Sans ça, le doigt levé du geste qui vient de fermer était pris pour un toucher sur la pilule : il rouvrait.
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN) swallowing = false;
            else if (swallowing) return true;
            // Fermé, la fenêtre déborde un peu de la pilule : un doigt posé juste à côté l'ouvre aussi
            // (sinon ce toucher était avalé sans rien faire, ni ici ni dans l'app derrière).
            if (!expanded && notif == null && fileNow == null) {
                if (e.getAction() == MotionEvent.ACTION_UP) pill.performClick();
                return e.getAction() != MotionEvent.ACTION_OUTSIDE;
            }
            if (e.getAction() == MotionEvent.ACTION_OUTSIDE && expanded && !typing && !asideOn) setExpanded(false);
            // Un toucher dans la fenêtre mais à côté de l'îlot referme aussi (pas seulement le glissé vers le haut).
            if (e.getAction() == MotionEvent.ACTION_DOWN && expanded) {
                int[] at = new int[2];
                island.getLocationOnScreen(at);
                boolean inside = e.getRawX() >= at[0] && e.getRawX() <= at[0] + island.getWidth()
                        && e.getRawY() >= at[1] && e.getRawY() <= at[1] + island.getHeight();
                if (!inside && notif == null) {
                    swallowing = true;
                    if (typing) upNext.hideKeyboard(); else setExpanded(false);
                    return true;
                }
            }
            return false;
        });
        island.setOnTouchListener(new View.OnTouchListener() {
            @Override public boolean onTouch(View v, MotionEvent e) {
                if (!expanded) return false;
                int action = e.getActionMasked();
                if (action == MotionEvent.ACTION_DOWN) { downX = e.getRawX(); downY = e.getRawY(); sliding = false; }
                float dx = e.getRawX() - downX, dy = e.getRawY() - downY;
                // De côté, le lecteur suit le doigt : notifications à gauche, agenda à droite, dans la même bulle.
                // Plusieurs aperçus : le glissé de côté les fait défiler, comme pour les notifications.
                if (action == MotionEvent.ACTION_MOVE && !cardSliding && card.paging() && page == 0 && notif == null && !drop.on()
                        && Math.abs(dx) > dp(12) && Math.abs(dx) > Math.abs(dy) * 1.5f && (card.away() || !onProgress())) {
                    cardSliding = true;
                    card.begin(openW());
                }
                if (cardSliding) {
                    if (action == MotionEvent.ACTION_MOVE) card.drag(dx);
                    if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
                        cardSliding = false;
                        card.release(action == MotionEvent.ACTION_UP ? dx : 0);
                    }
                    return true;
                }
                if (action == MotionEvent.ACTION_UP) {
                    // Pas de pages (rien d'activé) : glisser de côté sur le lecteur change de titre, comme sur le Mac.
                    if (!card.paging() && page == 0 && notif == null && !drop.on() && last != null && !last.file && !onProgress()
                            && Math.abs(dx) > dp(60) && Math.abs(dx) > Math.abs(dy) * 1.5f) {
                        command(dx < 0 ? "next" : "previous");
                        return true;
                    }
                    boolean vertical = Math.abs(dy) > Math.abs(dx);
                    if (vertical && dy > dp(36) && pagesOn() && page == 0 && !card.away() && !drop.on()) setPage(1);   // vers le bas : « À suivre »
                    else if (vertical && -dy > dp(36)) { if (page == 1) setPage(0); else setExpanded(false); }
                }
                return true;
            }
        });
        card = new LiveCard(ctx, island, box, agenda.view, () -> last != null && !last.live && !last.file && !last.title.isEmpty(), () -> setExpanded(false), () -> { if (shown) setOpen(open); });
        if (lastQueue != null) upNext.queue(lastQueue);
        setOpen(0);
    }

    boolean onProgress() {
        if (progress == null || !progress.isShown()) return false;
        int[] at = new int[2];
        progress.getLocationOnScreen(at);
        return downY > at[1] - dp(16) && downY < at[1] + progress.getHeight() + dp(16);
    }

    void openPage(boolean artistPage) {
        if (!expanded || last == null || last.file || last.title.isEmpty()) return;
        if (PhoneHandoff.openPage(ctx, last, artistPage)) setExpanded(false);
    }

    GradientDrawable black(float radiusDp) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(Color.BLACK);
        d.setCornerRadius(dp(radiusDp));
        return d;
    }

    void round(View view, float radiusDp) {
        view.setClipToOutline(true);
        view.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View v, Outline outline) {
                outline.setRoundRect(0, 0, v.getWidth(), v.getHeight(), dp(radiusDp));
            }
        });
    }

    TextView label(float sp, Typeface face, int color) {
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
    ImageView button(String icon, float size, View.OnClickListener click) {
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
    void setIcon(ImageView v, String name, float size) {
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

    int[] colors(Now now) {
        switch (barStyle) {
            case "mono": return new int[]{0xFFD9D9D9};
            case "gradient": return new int[]{now.tint, 0xFFF29966};
            default: return new int[]{now.tint};
        }
    }

    void shapeArt(boolean wide) {
        artWide = wide;
        boolean big = art.getParent() == bigWrap;
        size(pillArt, wide ? 22 : 20, wide ? 13 : 20);
        size(art, big ? (wide ? (int) (OPEN_W - 2 * SIDE) : 200) : wide ? 96 : 64, big ? (wide ? (int) ((OPEN_W - 2 * SIDE) * 9 / 16) : 200) : wide ? 54 : 64);
        artR = big ? 22 : wide ? 12 : 14;
        round(art, artR);
    }

    /** Un toucher sur la pochette : elle grandit au milieu du lecteur (la fenêtre aussi), un second la rend. */
    void toggleBigCover() {
        if (!expanded || page != 0 || card != null && card.away() || last == null || last.art == null) return;      // sans vraie image (logo d'app), pas de zoom      // pas sur une page de notifications, d'agenda ou d'activité
        // Morphing : on note où est chaque morceau, on pose la nouvelle mise en page, puis le ressort de l'îlot
        // ramène chacun de son ancienne place à la nouvelle (la pochette grandit depuis sa place, le reste glisse).
        final View[] all = morphViews();
        final int[][] from = new int[all.length][2];
        for (int i = 0; i < all.length; i++) all[i].getLocationOnScreen(from[i]);
        final float aw = Math.max(art.getWidth(), 1), ah = Math.max(art.getHeight(), 1);
        int oldH = boxHeight();
        final float oldR = artR;
        bigSpring.stop();
        clearMorph();
        bigCover = !bigCover;
        placeBigCover();
        morphFromR = oldR;
        morphDelta = oldH - boxHeight();        // la hauteur part de l'ancienne et rejoint la nouvelle
        morphT = 1;
        morphing = true;
        bigSpring.x = 1;
        bigSpring.v = 0;
        queueResized();
        box.getViewTreeObserver().addOnPreDrawListener(new android.view.ViewTreeObserver.OnPreDrawListener() {
            @Override public boolean onPreDraw() {
                box.getViewTreeObserver().removeOnPreDrawListener(this);
                int[] at = new int[2];
                for (int i = 0; i < all.length; i++) {
                    all[i].getLocationOnScreen(at);
                    morphDx[i] = from[i][0] - at[0];
                    morphDy[i] = from[i][1] - at[1];
                }
                artSx = aw / Math.max(art.getWidth(), 1);
                artSy = ah / Math.max(art.getHeight(), 1);
                art.setPivotX(0);
                art.setPivotY(0);
                applyMorph(1);
                bigSpring.to(0, .42f, .76f, () -> { clearMorph(); if (last != null && shown) draw(last); });     // le même ressort que l'ouverture
                return true;
            }
        });
    }

    View[] morphViews() { return new View[]{art, headText, headSide, timeRow, controlsBar}; }

    /** Une image du morphing : `t` va de 1 (ancienne mise en page) à 0 (la nouvelle), un peu en dessous au rebond. */
    void applyMorph(float t) {
        morphT = t;
        if (!morphing) return;
        View[] all = morphViews();
        for (int i = 0; i < all.length; i++) {
            all[i].setTranslationX(morphDx[i] * t);
            all[i].setTranslationY(morphDy[i] * t);
        }
        float scale = 1 + (artSx - 1) * t;
        art.setScaleX(scale);
        art.setScaleY(1 + (artSy - 1) * t);
        // Les coins : le rayon qu'on voit va de l'ancien au nouveau ; le zoom multiplie celui du dessin, on le divise donc.
        round(art, (artR + (morphFromR - artR) * t) / Math.max(scale, .05f));
        if (shown) setOpen(open);
    }

    void clearMorph() {
        morphing = false;
        morphT = 0;
        morphDelta = 0;
        for (View v : morphViews()) { v.setTranslationX(0); v.setTranslationY(0); }
        art.resetPivot();
        art.setScaleX(1);
        art.setScaleY(1);
        round(art, artR);
        if (shown && island != null) setOpen(open);
    }

    void applyBigCover() {
        placeBigCover();
        if (expanded) queueResized();
    }

    /** Pose la pochette en haut (agrandie) ou à gauche du titre, sans toucher à la fenêtre. */
    void placeBigCover() {
        boolean on = bigCover;
        if (on == (art.getParent() == bigWrap)) return;
        ((ViewGroup) art.getParent()).removeView(art);
        LinearLayout.LayoutParams text = (LinearLayout.LayoutParams) headText.getLayoutParams();
        if (on) {
            bigWrap.addView(art, new FrameLayout.LayoutParams(dp(64), dp(64), Gravity.CENTER_HORIZONTAL));
            bigWrap.setVisibility(View.VISIBLE);
            text.leftMargin = 0;
        } else {
            head.addView(art, 0, new LinearLayout.LayoutParams(dp(64), dp(64)));
            bigWrap.setVisibility(View.GONE);
            text.leftMargin = dp(12);
        }
        headText.setLayoutParams(text);
        shapeArt(artWide);
    }

    void size(View view, int w, int h) {
        ViewGroup.LayoutParams lp = view.getLayoutParams();
        if (lp.width == dp(w) && lp.height == dp(h)) return;
        lp.width = dp(w);
        lp.height = dp(h);
        view.setLayoutParams(lp);
    }

    /** Un mix ou un album se prépare : le titre et l'artiste laissent la place à une lumière qui coule. */
    void showLaunching(boolean on) {
        names.animate().alpha(on ? 0 : 1).setDuration(350).start();
        shimmer.animate().cancel();
        if (on) {
            shimmer.setVisibility(View.VISIBLE);
            shimmer.invalidate();
            shimmer.animate().alpha(1).setDuration(350).withEndAction(null).start();
        } else shimmer.animate().alpha(0).setDuration(350).withEndAction(() -> shimmer.setVisibility(View.INVISIBLE)).start();
    }
}
