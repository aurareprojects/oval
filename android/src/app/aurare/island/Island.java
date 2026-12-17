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
interface Seek { void to(float fraction, boolean done); }

final class Island {
    // Tailles, en dp (l'allure du Mac, remise à l'échelle du téléphone).
    private static final float PILL_W = 196, PILL_H = 30, OPEN_W = 340, SIDE = 22;   // SIDE : la même marge à gauche, à droite et en haut
    private static final long IDLE_MS = SourceChooser.IDLE_MS;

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
    private ImageView tagIcon;
    private ImageView deviceB;          // « sur quel appareil », ancré à droite des commandes
    private View deviceMenu;            // son menu, quand il est ouvert
    private ProgressView progress;
    private ImageView shuffleB, prevB, playB, nextB, repeatB, copyB;
    private WindowManager.LayoutParams params;
    private float open;                 // 0 replié, 1 déplié (pendant l'animation, entre les deux)
    private int cutoutTop, cutoutBottom;     // px : le trou de la caméra (ou la barre d'état, faute de trou)
    private int holeW, holeDx;               // px : sa largeur et son écart au milieu de l'écran
    private float nudgeX, nudgeY, nudgeW, nudgeH;    // dp : calibrage réglé par Andy dans les réglages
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
        Tr.init(context);
        CrashLog.install(context);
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
        nudgeH = prefs.getFloat("nudge.h", 0);
    }

    /** Le calibrage a changé (réglages) : on relit et on replace. */
    void recalibrate() {
        android.content.SharedPreferences prefs = ctx.getSharedPreferences("island", Context.MODE_PRIVATE);
        nudgeX = prefs.getFloat("nudge.x", 0);
        nudgeY = prefs.getFloat("nudge.y", 0);
        nudgeW = prefs.getFloat("nudge.w", 0);
        nudgeH = prefs.getFloat("nudge.h", 0);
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
            calibration.artist = Tr.t("Réglage de la position");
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
        tellMac(next);
        holdSeek(next);
        transition(false, phone, next);
        phone = next;
        if (last != null && !last.mac && upNext != null) feedPhoneQueue(false);
        refresh();
    }

    /** Dit au Mac ce que joue le téléphone : au changement de titre ou de lecture/pause, et après un saut dans le titre. */
    private String phoneKey = "", artSent = "";
    private long toldPosition, toldAt;
    void forgetPhoneKey() { phoneKey = ""; artSent = ""; }
    void tellMac(Now now) {
        String key = now == null ? "" : now.title + "|" + now.playing + "|" + now.app + "|" + now.duration + "|" + now.badge;
        long t = SystemClock.elapsedRealtime();
        boolean jumped = now != null && Math.abs(now.now() - (toldPosition + (now.playing ? t - toldAt : 0))) > 2500;
        if (!key.equals(phoneKey) || jumped) {
            phoneKey = key;
            toldPosition = now == null ? 0 : now.now();
            toldAt = t;
            try {
            if (now != null) appToMac = now.app;
                RemoteService.sendMac("phone_state", new JSONObject().put("playing", now != null && now.playing)
                        .put("title", now == null ? "" : now.title).put("artist", now == null ? "" : now.artist)
                        .put("position", toldPosition / 1000.0).put("duration", now == null ? 0 : now.duration / 1000.0)
                        .put("app", now == null ? "" : now.app).put("badge", now == null ? "" : now.badge));
            } catch (Exception ignored) { }
        }
        if (now == null || now.art == null || now.title.equals(artSent) || !RemoteService.linked()) return;
        artSent = now.title;
        try {
            RemoteService.sendMac("phone_art", new JSONObject().put("title", now.title).put("data", jpeg(now.art, 320, 78)));
        } catch (Exception ignored) { }
    }

    /** Une pochette réduite, en JPEG base64, pour l'envoyer au Mac. */
    private static String jpeg(android.graphics.Bitmap art, int max, int quality) {
        float k = Math.min(1f, max / (float) Math.max(art.getWidth(), art.getHeight()));
        android.graphics.Bitmap small = android.graphics.Bitmap.createScaledBitmap(art,
                Math.max(1, Math.round(art.getWidth() * k)), Math.max(1, Math.round(art.getHeight() * k)), true);
        java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
        small.compress(android.graphics.Bitmap.CompressFormat.JPEG, quality, bytes);
        return android.util.Base64.encodeToString(bytes.toByteArray(), android.util.Base64.NO_WRAP);
    }

    // --- « À suivre » du Mac, quand c'est ce téléphone qui joue ----------------------------------

    private String macQueueSig = "";
    private final java.util.Map<String, String> macQueueArt = new java.util.HashMap<>();

    void macQueue(JSONObject m) {
        String op = m.optString("op");
        if (op.equals("queue_get")) { tellMacQueue(m.optBoolean("force")); return; }
        PhoneQueue.handle(op, m, found -> RemoteService.sendMac("phone_search", found));
        // L'app met un instant à refaire sa file.
        for (int delay : new int[]{700, 2200}) main.postDelayed(() -> tellMacQueue(false), delay);
    }

    private void tellMacQueue(boolean force) {
        try {
            JSONObject queue = PhoneWatch.queueJson();
            org.json.JSONArray all = queue.optJSONArray("items"), items = new org.json.JSONArray();
            for (int i = 0; all != null && i < Math.min(all.length(), 40); i++) {
                JSONObject row = all.getJSONObject(i);
                JSONObject out = new JSONObject().put("key", row.optString("key")).put("title", row.optString("title"))
                        .put("artist", row.optString("artist")).put("manual", row.optBoolean("manual"));
                String art = row.optString("art");
                if (art.startsWith("pq:")) {
                    String known = macQueueArt.get(art);
                    if (known == null) {
                        if (macQueueArt.size() > 300) macQueueArt.clear();
                        macQueueArt.put(art, "");
                        PhoneWatch.queueArt(ctx, art.substring(3), bitmap -> {
                            if (bitmap == null) return;
                            macQueueArt.put(art, jpeg(bitmap, 96, 70));
                            main.post(() -> tellMacQueue(false));
                        });
                    } else if (!known.isEmpty()) out.put("data", known);
                }
                items.put(out);
            }
            JSONObject message = new JSONObject().put("items", items).put("canPlay", queue.optBoolean("canPlay")).put("canMove", queue.optBoolean("canMove"));
            String sig = message.toString();
            if (!force && sig.equals(macQueueSig)) return;
            macQueueSig = sig;
            RemoteService.sendMac("phone_queue_state", message);
        } catch (Exception ignored) {
        }
    }

    /** Un bouton du lecteur, pressé sur le Mac alors que c'est le téléphone qui joue. */
    void macAsks(String action, double value) {
        if (action.equals("volume")) {
            RemoteService.volumeFromMac(ctx, (int) Math.signum(value));
        } else if (action.equals("seek")) {
            android.media.session.MediaController c = PhoneWatch.phoneController();
            if (c != null && (appToMac.isEmpty() || appToMac.equals(c.getPackageName()))) c.getTransportControls().seekTo((long) (value * 1000));
        } else if (action.equals("toggle") || action.equals("next") || action.equals("previous")) {
            Now now = PhoneWatch.phoneNow();
            if (action.equals("toggle") && (now == null || !now.playing)) RemoteService.makeAudible(ctx);
            PhoneWatch.control(ctx, appToMac, action, now != null && now.playing && now.app.equals(appToMac.isEmpty() ? now.app : appToMac));
        }
    }

    /** L'app du téléphone que le Mac est en train de montrer : ses boutons ne visent qu'elle. */
    private String appToMac = "";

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
    private final SourceChooser source = new SourceChooser();

    /** Une source se met à jour : on note si elle vient de démarrer ou de se mettre en pause. */
    private void transition(boolean onMac, Now before, Now after) {
        source.transition(onMac, before != null && before.playing, after != null && after.playing, SystemClock.elapsedRealtime());
    }

    /** Ce qu'on montre (les règles sont dans SourceChooser ; ici seulement le mode calibrage). */
    private Now current() {
        if (fileNow != null) return fileNow;
        SourceChooser.Pick p = source.pick(mac != null, mac != null && mac.playing, phone != null, phone != null && phone.playing,
                expanded, pausedSince, SystemClock.elapsedRealtime());
        if (p == SourceChooser.Pick.MAC) return mac;
        if (p == SourceChooser.Pick.PHONE) return phone;
        if (p == SourceChooser.Pick.KEEP) {
            Now kept = last != null && !last.file && last.mac == source.focusIsMac() ? last : LastPlayed.load(ctx);
            if (kept != null && kept.mac == source.focusIsMac()) {
                if (!kept.remembered && kept.playing) { LastPlayed.save(ctx, kept); kept = LastPlayed.load(ctx); }
                return kept;
            }
            return mac != null ? mac : phone;
        }
        if (calibrating && mac == null && phone == null) return calibrationNow();
        // Tout est en pause depuis un moment, ou plus rien n'est ouvert : l'îlot garde le dernier morceau.
        if (mac != null || phone != null) return source.focusIsMac() ? (mac != null ? mac : phone) : (phone != null ? phone : mac);
        return LastPlayed.load(ctx);
    }

    private Now last;

    private String liveArtKey = "", liveArtData = "";
    /** Ce qui joue, pour la pilule en haut des réglages (voir remote.js) : la même cover et les mêmes couleurs que l'îlot. */
    synchronized String liveJson() {
        Now now = last;
        if (now == null || now.file || now.title.isEmpty()) return "null";
        String key = now.title + "|" + now.artist + "|" + (now.art == null ? 0 : System.identityHashCode(now.art));
        if (!key.equals(liveArtKey)) {
            liveArtKey = key;
            liveArtData = "";
            if (now.art != null && !now.art.isRecycled()) {
                int h = 96, w = Math.max(1, Math.round(h * now.art.getWidth() / (float) now.art.getHeight()));
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                Bitmap.createScaledBitmap(now.art, w, h, true).compress(Bitmap.CompressFormat.JPEG, 80, out);
                liveArtData = "data:image/jpeg;base64," + android.util.Base64.encodeToString(out.toByteArray(), android.util.Base64.NO_WRAP);
            }
        }
        try {
            org.json.JSONArray tints = new org.json.JSONArray();
            for (int c : colors(now)) tints.put(String.format("#%06x", c & 0xFFFFFF));
            return new JSONObject().put("playing", now.playing && !now.remembered).put("art", liveArtData)
                    .put("wide", isWide(now)).put("colors", tints).put("wave", wave).toString();
        } catch (org.json.JSONException e) {
            return "null";
        }
    }
    private LinearLayout controls;

    // --- Fichier reçu du Mac : la pilule s'ouvre « en mode fichier » (même carte, sans commandes) ---------

    private Now fileNow;
    private final Runnable fileEnd = () -> { fileNow = null; refresh(); };

    /** Un fichier circule : nom, octets passés sur total (la barre), et ce qu'on en dit (« Reçu du Mac »…). */
    void fileState(String name, long bytes, long total, String status) {
        if (fileNow == null) {
            fileNow = new Now();
            fileNow.file = true;
            fileNow.mac = true;
            fileNow.tint = 0xFFB4B1C2;
        }
        fileUri = null;
        main.removeCallbacks(fileEnd);
        main.removeCallbacks(fileCount);
        main.removeCallbacks(fileStall);
        main.postDelayed(fileStall, 25000);       // plus rien n'avance : on le dit, la carte ne reste jamais coincée
        fileNow.title = name;
        fileNow.duration = total;
        fileNow.position = bytes;
        fileNow.at = SystemClock.elapsedRealtime();
        fileNow.artist = total > 0 ? status + " · " + (int) (100f * bytes / total) + " %" : status;
        fileNow.playing = false;
        refresh();
        if (!expanded) main.postDelayed(() -> { if (fileNow != null && !expanded) setExpanded(true); }, 600);
    }

    private android.net.Uri fileUri;

    /** Ce que fait « Annuler » (posé par RemoteService pour le transfert en cours). */
    Runnable fileCancel;
    private final Runnable fileStall = () -> { if (fileNow != null && fileUri == null) fileDone(fileNow.title, false, "", null, null); };

    /** Annulé : la carte disparaît tout de suite. */
    void fileClose() {
        main.removeCallbacks(fileStall);
        main.removeCallbacks(fileEnd);
        main.removeCallbacks(fileCount);
        fileNow = null;
        fileCancel = null;
        refresh();
    }

    private String fileMime;

    /** Fini (ou raté) : on le dit (avec « Ouvrir » pour un fichier reçu), puis la pilule retrouve la musique. */
    void fileDone(String name, boolean ok, String text, android.net.Uri uri, String mime) {
        if (ok && uri != null && fileNow != null) {
            // Arrivé : la pilule s'ouvre sur un aperçu du fichier, qu'il y ait de la musique ou non.
            Now card = fileNow;
            fileNow = null;
            fileUri = uri;
            fileMime = mime;
            if (FilePreview.show(this, ctx, name, uri, mime, this::openFile)) {
                main.removeCallbacks(fileStall);
                main.removeCallbacks(fileEnd);
                fileCancel = null;
                return;
            }
            fileNow = card;
        }
        long total = fileNow == null ? 0 : fileNow.duration;
        fileState(name, ok ? total : 0, total, text);
        fileNow.artist = ok ? text : Tr.t("N'est pas arrivé");
        if (!ok) fileNow.position = 0;
        main.removeCallbacks(fileStall);
        fileCancel = null;
        fileUri = ok ? uri : null;
        fileMime = mime;
        draw(fileNow);
        main.removeCallbacks(fileCount);
        fileEndAt = SystemClock.elapsedRealtime() + (uri != null ? 8000 : 4000);
        fileText = fileNow.artist;
        fileCount.run();
    }

    private long fileEndAt;
    private String fileText = "";
    /** Fini : « … · 3 s », puis la carte s'en va. */
    private final Runnable fileCount = new Runnable() {
        @Override public void run() {
            if (fileNow == null || fileCancel != null) return;
            long left = fileEndAt - SystemClock.elapsedRealtime();
            if (left <= 0) { fileEnd.run(); return; }
            fileNow.artist = fileText + " · " + (left + 999) / 1000 + " s";
            draw(fileNow);
            main.postDelayed(this, 250);
        }
    };

    /** « Ouvrir » : le fichier reçu s'ouvre dans l'appli du téléphone qui sait le lire. */
    private void openFile() {
        if (fileUri == null) return;
        try {
            ctx.startActivity(new android.content.Intent(android.content.Intent.ACTION_VIEW)
                    .setDataAndType(fileUri, fileMime == null || fileMime.isEmpty() ? "*/*" : fileMime)
                    .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK | android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION));
        } catch (RuntimeException e) {
            toast(Tr.t("Aucune appli pour ouvrir ce fichier"));
        }
    }

    void relabel() { refresh(); }

    private void refresh() {
        if (notif != null && shown) return;      // la carte d'abord ; on relira après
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
        if (!now.file && !calibrating) LastPlayed.save(ctx, now);
        if (!shown) show();
        draw(now);
        main.removeCallbacks(idle);
        // Une relecture après la pause, pour changer de source s'il le faut ; rien ne tourne ensuite.
        boolean justPaused = !playing && SystemClock.elapsedRealtime() - pausedSince < IDLE_MS;
        if (justPaused || (playing && !now.playing)) main.postDelayed(idle, IDLE_MS + 200);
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
        tagIcon.setVisibility(icon == null || now.file ? View.GONE : View.VISIBLE);
        if (icon != null) tagIcon.setImageDrawable(icon.getConstantState() == null ? icon : icon.getConstantState().newDrawable().mutate());
        tag.setCompoundDrawablesRelative(null, null, null, null);
        tag.setPadding(0, dp(1), dp(8), dp(2));
    }

    /** Volet des notifications ouvert : l'îlot s'efface (et ne reçoit plus les touchers) puis revient. */
    void setCovered(boolean covered) {
        shadeCovered = covered;
        applyCovered();
    }

    /**
     * Le panneau de volume du système s'affiche. La fenêtre du service d'accessibilité est au-dessus de lui : le temps
     * qu'il soit là, l'îlot passe dans une fenêtre ordinaire, qu'Android range sous le panneau. Rien n'est découpé ni
     * fermé. Sans l'autorisation « par-dessus les autres apps », l'îlot s'efface le temps du panneau.
     */
    void aside(long ms) {
        if (!shown || host == null || !(expanded || notif != null)) return;   // la petite pilule ne le gêne pas
        main.removeCallbacks(asideEnd);
        main.postDelayed(asideEnd, ms);
        panelGone = 0;
        if (asideOn) return;
        asideOn = true;
        if (windowContext != ctx && Settings.canDrawOverlays(ctx)) under = moveWindow(true);
        applyCovered();
    }

    private boolean shadeCovered, asideOn, under;

    // --- Le volume dans la pilule ---------------------------------------------------------

    // --- Dans l'appli Mirror : la pilule va se poser sous le logo (la page la dessine), la vraie s'efface --------

    private boolean docked, dockHidden;

    void dock(boolean on) {
        docked = on;
        applyDock();
    }

    private void applyDock() {
        if (island == null) return;
        boolean hide = docked && !expanded && open < 0.05f && notif == null;
        if (hide == dockHidden) return;
        dockHidden = hide;
        island.animate().cancel();
        island.animate().alpha(hide ? 0f : 1f).scaleX(1).scaleY(1).setDuration(0).start();
    }

    /** Où est la pilule repliée, en dp depuis le haut gauche de l'écran : centre, largeur, hauteur. */
    String pillSpot() {
        float cx = screenW() / 2f + pillShift();
        return String.format(java.util.Locale.ROOT, "{\"x\":%.1f,\"y\":%.1f,\"w\":%.1f,\"h\":%.1f}",
                cx / density, (collapsedTop() + pillH() / 2f) / density, pillW() / density, pillH() / density);
    }

    private VolumeGauge gauge, inlineGauge;
    private View tagLine;
    private DropZone drop;
    /** Ce que l'îlot montre en ce moment : les boutons de volume le suivent. */
    Now showing() { return last; }
    private final Runnable gaugeEnd = () -> {
        if (gauge == null) return;
        gauge.animate().alpha(0).setDuration(180).withEndAction(() -> gauge.setVisibility(View.INVISIBLE)).start();
        if (inlineGauge != null) {
            inlineGauge.animate().alpha(0).setDuration(180).withEndAction(() -> inlineGauge.setVisibility(View.INVISIBLE)).start();
            tagLine.animate().alpha(1).setDuration(180).start();
        }
        pillArt.animate().alpha(1).setDuration(180).start();
        pillBars.animate().alpha(1).setDuration(180).start();
    };

    /** L'îlot est fermé, seul et à l'écran : il peut montrer le volume à la place du panneau d'Android. */
    boolean canGauge() {
        if (!shown || host == null || gauge == null || notif != null || shadeCovered || asideOn) return false;
        if (!expanded) return open < 0.05f;
        // Ouvert sur le lecteur : la jauge prend la place de la qualité. Sur les notifs ou l'agenda, celle d'Android.
        return open > 0.9f && inlineGauge != null && !pager.away() && !drop.on() && fileNow == null;
    }

    void gauge(float level, boolean paused) {
        if (expanded) {
            if (inlineGauge == null) return;
            inlineGauge.set(level, paused);
            inlineGauge.animate().cancel();
            if (inlineGauge.getVisibility() != View.VISIBLE) { inlineGauge.setAlpha(0); inlineGauge.setVisibility(View.VISIBLE); }
            inlineGauge.animate().alpha(1).withEndAction(null).setDuration(140).start();
            tagLine.animate().cancel();
            tagLine.animate().alpha(0).setDuration(140).start();
            main.removeCallbacks(gaugeEnd);
            main.postDelayed(gaugeEnd, 1500);
            return;
        }
        gauge.set(level, paused);
        gauge.animate().cancel();
        if (gauge.getVisibility() != View.VISIBLE) { gauge.setAlpha(0); gauge.setVisibility(View.VISIBLE); }
        gauge.animate().alpha(1).withEndAction(null).setDuration(140).start();
        pillArt.animate().cancel();
        pillBars.animate().cancel();
        pillArt.setAlpha(0f);
        pillBars.setAlpha(0f);
        main.removeCallbacks(gaugeEnd);
        main.postDelayed(gaugeEnd, 1500);
    }

    /**
     * Refait la fenêtre de l'îlot sous (ou de nouveau au-dessus) des fenêtres du système, avec les mêmes vues. Android
     * oblige à la retirer puis à la reposer, et entre les deux il n'y a rien à l'écran (l'îlot clignotait) : une photo
     * de l'îlot est posée par-dessus le temps de l'échange, et retirée une fois la nouvelle fenêtre dessinée.
     */
    private boolean moveWindow(boolean below) {
        finishMove();
        if (below && !Settings.canDrawOverlays(ctx)) return false;
        moveTo = () -> {
            int before = params.type;
            try {
                wm.removeViewImmediate(host);
            } catch (RuntimeException e) {
                return;
            }
            params.type = below ? WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY : WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY;
            params.token = null;      // chaque sorte de fenêtre reçoit le sien
            try {
                (below ? ctx.getSystemService(WindowManager.class) : wm).addView(host, params);
            } catch (RuntimeException e) {
                params.type = before;
                params.token = null;
                try { (below ? wm : ctx.getSystemService(WindowManager.class)).addView(host, params); } catch (RuntimeException ignored) { }
                under = false;
                applyCovered();
            }
        };
        ghost = photograph();
        if (ghost == null) finishMove();
        else main.postDelayed(moveRun, 80);      // le temps que la photo soit à l'écran
        return true;
    }

    private Runnable moveTo;
    private View ghost;
    private final Runnable moveRun = this::finishMove;
    private final Runnable ghostRun = this::dropGhost;

    /** Fait l'échange en attente, s'il y en a un. */
    private void finishMove() {
        main.removeCallbacks(moveRun);
        Runnable move = moveTo;
        moveTo = null;
        if (move == null) return;
        move.run();
        main.removeCallbacks(ghostRun);
        main.postDelayed(ghostRun, 220);         // le temps que la nouvelle fenêtre soit dessinée
    }

    private void dropGhost() {
        main.removeCallbacks(ghostRun);
        if (ghost == null) return;
        try { wm.removeViewImmediate(ghost); } catch (RuntimeException ignored) { }
        ghost = null;
    }

    /** Une image faite à la main ne découpe pas les coins arrondis : on remet le noir de l'îlot aux coins de la pochette. */
    private void squareOff(android.graphics.Canvas c, View v, float radiusDp) {
        if (v == null || !v.isShown() || !expanded) return;
        int[] at = new int[2], from = new int[2];
        v.getLocationInWindow(at);
        host.getLocationInWindow(from);
        float x = at[0] - from[0], y = at[1] - from[1], w = v.getWidth() * v.getScaleX(), h = v.getHeight() * v.getScaleY();
        float r = dp(radiusDp) * v.getScaleX();
        android.graphics.Path corners = new android.graphics.Path();
        corners.setFillType(android.graphics.Path.FillType.EVEN_ODD);
        corners.addRect(x - 1, y - 1, x + w + 1, y + h + 1, android.graphics.Path.Direction.CW);
        corners.addRoundRect(x, y, x + w, y + h, r, r, android.graphics.Path.Direction.CW);
        android.graphics.Paint black = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
        black.setColor(0xFF000000);
        c.drawPath(corners, black);
    }

    /** L'îlot tel qu'il est, en image, dans une fenêtre à lui, exactement par-dessus. `null` : pas possible. */
    private View photograph() {
        dropGhost();
        int w = host.getWidth(), h = host.getHeight();
        if (w <= 0 || h <= 0) return null;
        try {
            Bitmap shot = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
            android.graphics.Canvas canvas = new android.graphics.Canvas(shot);
            host.draw(canvas);
            squareOff(canvas, art, 14);
            ImageView view = new ImageView(ctx);
            view.setImageBitmap(shot);
            WindowManager.LayoutParams p = new WindowManager.LayoutParams();
            p.copyFrom(params);
            p.type = windowContext != ctx ? WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY : params.type;
            p.token = null;
            p.width = w;
            p.height = h;
            p.flags |= WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE;
            p.flags &= ~WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM;
            p.windowAnimations = 0;
            p.setTitle("Mirror photo");
            noMoveAnimation(p);
            wm.addView(view, p);
            return view;
        } catch (RuntimeException e) {
            return null;
        }
    }

    private long panelGone;
    private final Runnable asideEnd = new Runnable() {
        @Override public void run() {
            // On ne remonte qu'une fois la barre de volume partie, glissé de sortie compris : sinon elle
            // repassait derrière l'îlot avant de s'en aller.
            long t = SystemClock.elapsedRealtime();
            IslandService service = IslandService.instance;
            if (service != null && service.volumePanelShown()) { panelGone = 0; main.postDelayed(this, 250); return; }
            if (panelGone == 0) { panelGone = t; main.postDelayed(this, 650); return; }
            panelGone = 0;
            back();
        }
    };

    private void back() {
        asideOn = false;
        if (under && shown && host != null) moveWindow(false);
        under = false;
        applyCovered();
    };

    private void applyCovered() {
        boolean covered = asideOn ? !under : shadeCovered;
        if (!shown || host == null || params == null) return;
        // Jamais « non touchable » sous le panneau de volume : Android rend alors la fenêtre transparente (80 %).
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
        if (shake != null) shake.watch(false);
        shown = false;
        expanded = false;
        asideOn = under = false;
        main.removeCallbacks(asideEnd);
        main.removeCallbacks(moveRun);
        moveTo = null;
        dropGhost();
        tight = false;
        winY = 0;
        main.removeCallbacks(tightenRun);
        openSpring.stop();
        queueSpring.stop();
        notifSpring.stop();
        notifSpring.x = notifSpring.v = 0;
        notifT = 0;
        notif = null;
        // La prochaine fenêtre repart de zéro : rien ne doit rester de celle-ci.
        openSpring.x = openSpring.v = 0;
        queueSpring.x = queueSpring.v = 0;
        open = 0;
        page = 0;
        pageT = 0;
        typing = false;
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
                    boolean away = pager != null && pager.away();
                    // Sur les notifications ou l'agenda, monter et descendre fait défiler leur liste.
                    if (Math.abs(dy) > dp(14) && Math.abs(dy) > Math.abs(dx) * 1.5f) return !away;
                    // De côté : le lecteur glisse, même parti d'un bouton. Jamais parti de la barre de lecture.
                    return page == 0 && Math.abs(dx) > dp(16) && Math.abs(dx) > Math.abs(dy) * 1.5f && (away || !onProgress());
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
        island.addView(pill, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        pill.setOnClickListener(v -> {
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
        notifs = new NotifsView(ctx);
        pager = new SidePager(ctx, island, box, notifs.view, agenda.view);
        notifs.opened = agenda.opened = () -> setExpanded(false);
        drop = new DropZone(ctx, island, box);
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
        title = label(17, Type.of(ctx, 700), Color.WHITE);   // gras, comme le Mac
        artist = label(14, Type.of(ctx, 500), 0x99FFFFFF);
        tag = label(11, Type.of(ctx, 600), 0xB0FFFFFF);
        tag.setPadding(0, dp(1), dp(8), dp(2));
        tag.setMaxWidth(dp(130));       // la puce « Reprendre ici » doit toujours rester visible à côté
        // Comme sur le Mac : la pochette et le titre ouvrent l'album (ou la playlist), le nom ouvre l'artiste.
        art.setOnClickListener(v -> openPage(false));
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
        LinearLayout.LayoutParams cm = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cm.topMargin = dp(10);
        box.setClipChildren(false);
        box.addView(controlsRow, cm);
        box.setPadding(dp(SIDE), 0, dp(SIDE), dp(24));

        // Un toucher à côté referme ; un glissé vers le haut aussi.
        host.setOnTouchListener((v, e) -> {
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
                if (!inside && notif == null) { if (typing) upNext.hideKeyboard(); else setExpanded(false); }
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
                if (action == MotionEvent.ACTION_MOVE && !sliding && page == 0 && notif == null && !drop.on()
                        && Math.abs(dx) > dp(12) && Math.abs(dx) > Math.abs(dy) * 1.5f && (pager.away() || !onProgress())) {
                    sliding = true;
                    notifs.refresh();
                    pager.begin(openW(), boxHeight(), topPad() - dp(4));
                }
                if (sliding) {
                    if (action == MotionEvent.ACTION_MOVE) pager.drag(dx);
                    if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
                        sliding = false;
                        pager.release(action == MotionEvent.ACTION_UP ? dx : 0);
                    }
                    return true;
                }
                if (action == MotionEvent.ACTION_UP) {
                    boolean vertical = Math.abs(dy) > Math.abs(dx);
                    if (vertical && dy > dp(36) && pagesOn() && page == 0 && !pager.away() && !drop.on()) setPage(1);   // vers le bas : « À suivre »
                    else if (vertical && -dy > dp(36)) { if (page == 1) setPage(0); else setExpanded(false); }
                }
                return true;
            }
        });
        if (lastQueue != null) upNext.queue(lastQueue);
        setOpen(0);
    }

    private SidePager pager;
    private boolean sliding;

    private boolean onProgress() {
        if (progress == null || !progress.isShown()) return false;
        int[] at = new int[2];
        progress.getLocationOnScreen(at);
        return downY > at[1] - dp(16) && downY < at[1] + progress.getHeight() + dp(16);
    }

    private void openPage(boolean artistPage) {
        if (!expanded || last == null || last.file || last.title.isEmpty()) return;
        if (PhoneQueue.openPage(ctx, last, artistPage)) setExpanded(false);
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

    private CoverSwap swap;

    /** Une miniature de vidéo (16/9) : même règle et mêmes tailles que sur le Mac (IslandModel.isWide, IslandView). */
    static boolean isWide(Now now) {
        return now.art != null && !now.file && now.art.getWidth() > now.art.getHeight() * 1.3f;
    }

    private void shapeArt(boolean wide) {
        size(pillArt, wide ? 22 : 20, wide ? 13 : 20);
        size(art, wide ? 96 : 64, wide ? 54 : 64);
        round(art, wide ? 12 : 14);
    }

    private void size(View view, int w, int h) {
        ViewGroup.LayoutParams lp = view.getLayoutParams();
        if (lp.width == dp(w) && lp.height == dp(h)) return;
        lp.width = dp(w);
        lp.height = dp(h);
        view.setLayoutParams(lp);
    }

    private View names;
    private LaunchShimmer shimmer;

    /** Un mix ou un album se prépare : le titre et l'artiste laissent la place à une lumière qui coule. */
    private void showLaunching(boolean on) {
        names.animate().alpha(on ? 0 : 1).setDuration(350).start();
        shimmer.animate().cancel();
        if (on) {
            shimmer.setVisibility(View.VISIBLE);
            shimmer.invalidate();
            shimmer.animate().alpha(1).setDuration(350).withEndAction(null).start();
        } else shimmer.animate().alpha(0).setDuration(350).withEndAction(() -> shimmer.setVisibility(View.INVISIBLE)).start();
    }

    private void draw(Now now) {
        if (!now.file && !now.remembered) upNext.heard(now.title, now.artist, now.app);
        if (swap == null) swap = new CoverSwap(new View[]{art, pillArt}, new View[]{bars, pillBars});
        swap.update(now.mac + "|" + (now.coverOf.isEmpty() ? now.title : now.coverOf), () -> { if (shown && last != null) draw(last); });
        boolean hold = swap.holding;
        int[] colors = colors(now);
        if (!hold) {
            pillArt.setImageBitmap(now.art);
            art.setImageBitmap(now.art);
            shapeArt(isWide(now));
        }
        float rest = now.playing || now.file ? 1f : .92f;      // en pause, la pochette se retire un peu (comme sur le Mac)
        if (art.getScaleX() != rest) art.animate().scaleX(rest).scaleY(rest).setDuration(300).start();
        if (now.art == null) {
            pillArt.setBackgroundColor(0x1FFFFFFF);
            art.setBackgroundColor(0x1FFFFFFF);
        }
        upNext.look(colors);
        if (!hold) {
            pillBars.setLook(colors);
            bars.setLook(colors);
        }
        pillBars.setVisibility(wave ? View.VISIBLE : View.INVISIBLE);
        pillBars.run(now.playing && wave && !expanded);
        bars.run(now.playing && expanded);
        title.setText(now.title);
        artist.setText(now.artist);
        // Qualité et sortie du son (Lossless · MacBook Pro) ; sans l'info, on dit seulement où ça joue.
        String where = "";      // la sortie du son n'est plus montrée (comme sur le Mac)
        String grade = now.badge.equals("hires") ? "Hi-Res Lossless" : now.badge.equals("lossless") ? "Lossless" : now.badge.equals("atmos") ? "Dolby Atmos" : now.badge.equals("hifi") ? "HiFi" : now.badge.startsWith("kbps:") ? now.badge.substring(5) : "";
        String line = !grade.isEmpty() ? grade : where;      // comme sur le Mac : la qualité seule ; sinon, où ça sort
        tag.setText(line.isEmpty() && now.mac ? Tr.t("Sur le Mac") : line);
        handoffB.setVisibility(View.GONE);
        // Le bouton « sur quel appareil » : quand il y a les deux, le Mac et ce téléphone.
        deviceB.setVisibility(!now.file && !now.remembered && RemoteService.linked() ? View.VISIBLE : View.GONE);
        showSourceIcon(now);
        // Deezer : « HiFi » dans un petit cadre, sans l'icône de l'app ; « 320 kbit/s » en texte seul (comme sur le Mac).
        if (now.badge.equals("hifi")) {
            tag.setCompoundDrawablesRelative(null, null, null, null);
            GradientDrawable frame = new GradientDrawable();
            frame.setCornerRadius(dp(3.5f));
            frame.setStroke(dp(1), 0x8CFFFFFF);
            tag.setBackground(frame);
            tag.setTextSize(TypedValue.COMPLEX_UNIT_SP, 9);
            tag.setTextColor(0x8CFFFFFF);
            tag.setPadding(dp(4), dp(1.5f), dp(4), dp(1.5f));
        } else {
            tag.setBackground(null);
            tag.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
            tag.setTextColor(0xB0FFFFFF);
            if (now.badge.startsWith("kbps:")) tag.setCompoundDrawablesRelative(null, null, null, null);
        }
        // Qualité connue : la vague Apple Lossless remplace l'icône de l'app, à gauche du texte (comme sur le Mac).
        if (!grade.isEmpty() && !now.badge.equals("hifi") && !now.badge.startsWith("kbps:")) {
            Drawable wave = ctx.getDrawable(R.drawable.lossless_wave);
            wave.setBounds(0, 0, dp(15), dp(9));
            tag.setCompoundDrawablesRelative(wave, null, null, null);
            tag.setCompoundDrawablePadding(dp(5));
            tag.setPadding(0, dp(1), dp(8), dp(2));
        }
        title.setEllipsize(now.file ? android.text.TextUtils.TruncateAt.MIDDLE : android.text.TextUtils.TruncateAt.END);
        if (now.file) {          // un fichier : ni commandes, ni liste ; son icône ; « Ouvrir » s'il est arrivé
            art.setImageResource(R.drawable.file_glyph);
            pillArt.setImageResource(R.drawable.file_glyph);
            art.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
            tag.setText(Tr.t("Fichier"));
            boolean running = fileCancel != null;
            handoffB.setText(Tr.t(fileUri != null ? "Ouvrir" : running ? "Annuler" : "Fermer"));
            handoffB.setVisibility(View.VISIBLE);
            controls.setVisibility(View.INVISIBLE);
            star.setVisibility(View.GONE);
            copyB.setVisibility(View.GONE);
            progress.setLook(colors);
            updateTimes(now);
            return;
        }
        controls.setVisibility(View.VISIBLE);
        art.setScaleType(ImageView.ScaleType.CENTER_CROP);
        feedQueue(now);
        star.setVisibility(showFavorite && now.favorite != null ? View.VISIBLE : View.GONE);
        if (now.favorite != null) {
            boolean deezer = now.mac ? "com.deezer.deezer-desktop".equals(now.appBundle) : "deezer.android.app".equals(now.app);
            if (deezer) {                       // le coeur de Deezer, comme sur le Mac
                star.setImageResource(now.favorite ? R.drawable.heart_fill : R.drawable.heart_line);
                star.setPadding(dp(8.5f), dp(6.5f), dp(8.5f), dp(6.5f));
                star.setColorFilter(now.favorite ? 0xFFA238FF : Color.WHITE);
            } else {
                setIcon(star, now.favorite ? "sym_star_fill" : "sym_star", 14);
                star.setColorFilter(Color.WHITE);
            }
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
        if (now.file) {          // octets reçus / total, en Mo
            left.setText(String.format(java.util.Locale.US, "%.1f", now.position / 1e6));
            right.setText(now.duration > 0 ? String.format(java.util.Locale.US, "%.1f Mo", now.duration / 1e6) : "");
            progress.setFraction(now.duration > 0 ? now.position / (float) now.duration : 0);
            return;
        }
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

    // --- Notification : l'îlot lui-même se morphe en carte, puis redevient ce qu'il était -----------------

    private View notif;                 // le contenu de la carte, posé dans l'îlot
    private float notifT;               // 0 : l'îlot normal, 1 : la carte
    private int notifH;                 // px : hauteur de la carte
    private final Spring notifSpring = new Spring(t -> { notifT = t; if (shown) setOpen(open); });

    private int notifW() { return screenW() - dp(16); }

    /** Faux : l'îlot n'est pas à l'écran (la carte s'affichera dans sa propre fenêtre). */
    boolean showNotif(View content) {
        if (!shown || island == null || shadeCovered || asideOn || fileNow != null) return false;
        if (notif != null) island.removeView(notif);
        if (expanded) setExpanded(false);
        notif = content;
        content.setAlpha(0);
        island.addView(content, new FrameLayout.LayoutParams(notifW(), ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        notifResized();
        notifSpring.to(1, .46f, .78f, null);
        return true;
    }

    /** La carte a changé de hauteur (champ de réponse). */
    void notifResized() {
        if (notif == null) return;
        notif.measure(View.MeasureSpec.makeMeasureSpec(notifW(), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
        notifH = notif.getMeasuredHeight();
        fixWindow(true);
        setOpen(open);
    }

    void notifTyping(boolean on) { setTyping(on); }

    /** La personne vient d'ouvrir Deezer ou Apple Music : si rien ne joue, l'îlot passe sur cette app. */
    void appOpened(String pkg) {
        if ((mac != null && mac.playing) || (phone != null && phone.playing)) return;
        if (!PhoneWatch.prefer(pkg)) return;
        source.focus(false, SystemClock.elapsedRealtime());
        pausedSince = SystemClock.elapsedRealtime();
        phoneChanged();
    }

    /** L'îlot est ouvert : on s'en sert, une notification attendra qu'il se referme. */
    boolean inUse() { return shown && expanded; }

    /** Haut de la carte : ce qu'il faut laisser à la caméra. */
    int notifTopPad() { return Math.max(cutoutBottom - collapsedTop() + dp(4), dp(14)); }

    void endNotif(View content) {
        if (notif != content || notif == null) return;
        setTyping(false);
        notifSpring.to(0, .38f, .92f, () -> {
            if (notif != content) return;
            if (island != null) island.removeView(content);
            notif = null;
            if (!shown) return;
            fixWindow(expanded);
            setOpen(open);
            if (expanded) settle();
            refresh();
        });
    }

    // --- Dépliage -----------------------------------------------------------------------


    private final Spring openSpring = new Spring(t -> setOpen(t));
    private final Spring queueSpring = new Spring(t -> { pageT = t; setOpen(open); });

    private Shake shake;

    /** Secoué, îlot ouvert : le lecteur laisse sa place à « Envoyer au Mac ». */
    private void showDrop() {
        if (!expanded || notif != null) return;
        if (drop.on()) { drop.hide(); return; }
        if (typing) upNext.hideKeyboard();
        closeDevices();
        if (page == 1) setPage(0);
        pager.reset();
        drop.show(openW(), boxHeight(), topPad(), dp(SIDE), () -> setExpanded(false));
    }

    private void setExpanded(boolean value) {
        if (expanded == value || !shown) return;
        loosen();
        expanded = value;
        // Déplié, l'écran reste allumé (sinon il s'éteint au bout de quelques secondes, même sur l'écran verrouillé).
        host.setKeepScreenOn(value);
        focus();
        if (shake == null) shake = new Shake(ctx, host, this::showDrop);
        shake.watch(value);
        if (!value) {
            main.removeCallbacks(gaugeEnd);
            gaugeEnd.run();
        }
        if (!value) {
            page = 0;
            closeDevices();
            upNext.reset();
            setTyping(false);
            queueSpring.to(0, .36f, .9f, null);
        } else if (upNext.resumeSearch() && pagesOn()) {
            host.post(() -> setPage(1));
        }
        if (value && last != null && last.mac) {
            RemoteService.sendMac("queue_get", new JSONObject());
        }
        if (value) RemoteService.nudge();      // on va s'en servir : la liaison est-elle bien vivante ?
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
                drop.reset();
                pager.reset();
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
        if (notif != null) { full = true; tight = false; winY = 0; }
        if (!full) { tight = false; winY = 0; }
        params.y = winY;
        int edge = dp(14);
        // Fenêtre toujours centrée sur l'écran ; fermée, juste assez large pour la pilule décalée vers la caméra.
        int shift = Math.abs(pillShift());
        params.width = full ? openW() + 2 * edge
                : Math.min(pillW() + 2 * shift + 2 * edge, screenW());
        if (full && tight) {
            // Serrée : de juste au-dessus de l'îlot à juste sous lui (la liste seulement si elle est sortie).
            int content = boxHeight() + (page == 1 ? listHeight() + dp(14) : 0);
            params.height = (expandedTop() - winY) + content + dp(10);
        } else {
            params.height = full ? expandedTop() + boxHeight() + listHeight() + dp(40) + edge : WindowManager.LayoutParams.WRAP_CONTENT;
        }
        if (notif != null) {
            params.width = screenW();
            params.height = Math.max(collapsedTop() + notifH, expanded ? params.height : 0) + dp(48);
        }
        try {
            wm.updateViewLayout(host, params);
        } catch (RuntimeException ignored) {
        }
    }

    /** Hauteur de la pilule repliée. */
    private int pillH() {
        return dp(PILL_H + Math.max(-10, Math.min(14, nudgeH)));   // 30 dp, plus le réglage, centrée sur la caméra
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
    /** La hauteur sous le lecteur : celle de la liste, et de la place pour quelques notifications quand on les lit. */
    private int listHeight() { return upNext.heightPx(); }

    private void queueResized() {
        if (upNext == null || queueBox == null) return;
        ViewGroup.LayoutParams lp = upNext.view.getLayoutParams();
        lp.height = listHeight();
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
        applyDock();
        float tc = Math.min(Math.max(t, 0), 1);
        int boxH = boxHeight(), queueH = listHeight() + dp(14);
        float q = Math.min(Math.max(pageT, 0), 1.05f);
        float content = boxH + queueH * q;
        int pillW = pillW(), openW = openW();
        float w = pillW + (openW - pillW) * Math.max(t, 0);
        float h = pillH() + (content - pillH()) * Math.max(t, 0);
        float radius = pillH() / 2f + (Math.min(dp(44), h / 2f) - pillH() / 2f) * tc;   // coins du Mac (42)
        // Replié : à la hauteur de la caméra ; déplié : en haut de l'écran.
        int collapsedTop = collapsedTop();
        float nt = notif == null ? 0 : Math.max(notifT, 0), ntc = Math.min(nt, 1);
        float top = collapsedTop + (expandedTop() - collapsedTop) * Math.min(Math.max(tc, 0), 1);
        if (nt > 0) {                                   // de ce qu'il est maintenant vers la carte
            w += (notifW() - w) * nt;
            h += (notifH - h) * nt;
            radius += (dp(32) - radius) * ntc;
            top += (collapsedTop - top) * ntc;
        }
        if (notif != null) notif.setAlpha(Math.max((ntc - 0.4f) / 0.6f, 0));
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) island.getLayoutParams();
        lp.width = Math.round(w);
        lp.height = Math.round(h);
        lp.topMargin = Math.max(Math.round(top) - winY, 0);   // déplié : juste sous la caméra
        island.setLayoutParams(lp);
        // Replié : décalé vers le trou de la caméra (et le calibrage) ; déplié ou en carte : au milieu de l'écran.
        int shift = Math.round(pillShift() * (1 - tc) * (1 - ntc));
        host.setPadding(0, 0, 0, 0);
        island.setTranslationX(shift);
        ((GradientDrawable) island.getBackground()).setCornerRadius(radius);
        island.invalidateOutline();
        int artSide = Math.min(dp(20), pillH() - dp(7));
        if (pillArt.getLayoutParams().height != artSide) {
            pillArt.getLayoutParams().width = pillArt.getLayoutParams().height = artSide;
            pillArt.requestLayout();
        }
        pill.setAlpha((1 - Math.min(tc * 2.2f, 1)) * (1 - Math.min(ntc * 2.5f, 1)));
        pill.setVisibility(tc > 0.45f || ntc > 0.35f ? View.INVISIBLE : View.VISIBLE);
        // Le contenu arrive en grandissant un peu, comme sur le Mac.
        float shownAlpha = Math.max((tc - 0.3f) / 0.7f, 0) * (1 - Math.min(ntc * 2.5f, 1));
        box.setAlpha(shownAlpha * (1 - drop.amount()));
        drop.alpha(shownAlpha);
        if (nt > 0 && pager.away()) pager.reset();
        pager.alpha(shownAlpha);
        box.setPivotX(openW / 2f);
        box.setPivotY(0);
        float grow = (0.92f + 0.08f * tc) * (1 - 0.1f * drop.amount());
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
        focus();
    }

    /**
     * Déplié, la fenêtre prend le focus : c'est à elle qu'Android donne alors le geste retour (qui ferme l'îlot).
     * Sans clavier tant qu'on n'écrit pas, pour ne pas fermer celui de l'app en dessous.
     */
    private void focus() {
        if (params == null) return;
        int flags = params.flags & ~(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM);
        if (!expanded && !typing) flags |= WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE;
        else if (!typing) flags |= WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM;
        if (flags == params.flags) return;
        params.flags = flags;
        try {
            wm.updateViewLayout(host, params);
        } catch (RuntimeException ignored) {
        }
        listenBack();
    }

    private Object backCallback;

    private void listenBack() {
        if (android.os.Build.VERSION.SDK_INT < 33 || backCallback != null) return;
        android.window.OnBackInvokedDispatcher back = host.findOnBackInvokedDispatcher();
        if (back == null) return;
        android.window.OnBackInvokedCallback callback = () -> setExpanded(false);
        back.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback);
        backCallback = callback;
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
    /** Le titre du téléphone continue sur le Mac, à la même seconde ; le téléphone se met en pause. */
    private void toMac(Now now) {
        if (!RemoteService.linked()) { toast(Tr.t("Ordinateur injoignable")); return; }     // sinon on se tairait pour rien
        if (now.playing) PhoneWatch.control(ctx, "", "toggle", true);     // se taire d'abord : un seul appareil par compte
        try {
            RemoteService.sendMac("handoff_to_mac", new JSONObject().put("title", now.title).put("artist", now.artist)
                    .put("position", now.now() / 1000.0).put("app", now.app != null && now.app.endsWith(".youtube") ? "youtube" : PhoneQueue.DEEZER.equals(now.app) ? "deezer" : "apple"));
        } catch (org.json.JSONException ignored) {
            return;
        }
        toast(Tr.t("Le Mac cherche le titre…"));
    }

    /** Le Mac réclame ce que joue ce téléphone. */
    void pullToMac() {
        Now now = PhoneWatch.phoneNow();
        if (now != null) toMac(now);
    }

    // --- Sur quel appareil ça joue -------------------------------------------------------

    private void closeDevices() {
        final View menu = deviceMenu;
        deviceMenu = null;
        if (menu == null) return;
        menu.animate().alpha(0).scaleX(.92f).scaleY(.92f).setDuration(140).withEndAction(() -> {
            if (menu.getParent() instanceof ViewGroup) ((ViewGroup) menu.getParent()).removeView(menu);
        }).start();
    }

    private void openDevices() {
        final Now now = last;
        if (now == null || island == null) return;
        LinearLayout card = new LinearLayout(ctx);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(6), dp(6), dp(6), dp(6));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(0xFF1C1C1E);
        bg.setCornerRadius(dp(16));
        card.setBackground(bg);
        card.setClickable(true);
        String playing = now.title + " · " + Tr.t("en cours"), here = Tr.t("Continuer ici, à") + " " + format(now.now());
        card.addView(deviceRow("sym_laptopcomputer", "Ce Mac", now.mac ? playing : here, now.mac, () -> { if (!now.mac) toMac(now); }));
        card.addView(deviceRow("sym_iphone", "Ce téléphone", now.mac ? here : playing, !now.mac, () -> {
            // C'est le Mac qui mène : il se tait, identifie le titre, puis répond par `handoff_to_phone`.
            if (now.mac) RemoteService.sendMac("handoff_ask", new JSONObject());
        }));
        // Au-dessus des commandes, calé à droite.
        android.graphics.Rect at = new android.graphics.Rect(0, 0, deviceB.getWidth(), deviceB.getHeight());
        island.offsetDescendantRectToMyCoords(deviceB, at);
        int w = dp(236), h = dp(2 * 44 + 12);
        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(w, h, Gravity.TOP | Gravity.START);
        lp.leftMargin = Math.max(at.right - w, dp(6));
        lp.topMargin = Math.max(at.top - h - dp(4), dp(6));
        island.addView(card, lp);
        card.setAlpha(0);
        card.setScaleX(.92f);
        card.setScaleY(.92f);
        card.setPivotX(w);
        card.setPivotY(h);
        card.animate().alpha(1).scaleX(1).scaleY(1).setDuration(260).setInterpolator(new android.view.animation.OvershootInterpolator(1.3f)).start();
        deviceMenu = card;
    }

    private View deviceRow(String symbol, String name, String detail, boolean on, Runnable action) {
        LinearLayout row = new LinearLayout(ctx);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(10), 0, dp(10), 0);
        if (on) {
            GradientDrawable bg = new GradientDrawable();
            bg.setColor(0x12FFFFFF);
            bg.setCornerRadius(dp(11));
            row.setBackground(bg);
        }
        ImageView icon = new ImageView(ctx);
        setIcon(icon, symbol, 14);
        icon.setPadding(0, 0, 0, 0);
        icon.setScaleType(ImageView.ScaleType.FIT_CENTER);
        row.addView(icon, new LinearLayout.LayoutParams(dp(23), dp(16)));
        LinearLayout names = new LinearLayout(ctx);
        names.setOrientation(LinearLayout.VERTICAL);
        TextView a = label(13, Type.of(ctx, 500), Color.WHITE);
        a.setText(Tr.t(name));
        TextView b = label(11, Type.of(ctx, 400), 0x8CFFFFFF);
        b.setText(detail);
        names.addView(a);
        names.addView(b);
        LinearLayout.LayoutParams nl = new LinearLayout.LayoutParams(0, -2, 1);
        nl.leftMargin = dp(10);
        row.addView(names, nl);
        if (on) {
            ImageView check = new ImageView(ctx);
            check.setImageDrawable(new UpNext.GlyphDrawable(UpNext.GlyphDrawable.CHECK, Color.WHITE, density));
            row.addView(check, new LinearLayout.LayoutParams(dp(20), dp(20)));
        }
        row.setOnClickListener(v -> { closeDevices(); action.run(); });
        row.setLayoutParams(new LinearLayout.LayoutParams(-1, dp(44)));
        return row;
    }

    private AgendaView agenda;
    private org.json.JSONArray lastAgenda;
    private NotifsView notifs;
    void notifsChanged() { if (notifs != null) notifs.refresh(); }
    void agendaMessage(JSONObject m) {
        lastAgenda = m.optJSONArray("events");
        if (agenda != null) main.post(() -> agenda.set(lastAgenda));
    }

    void searchText(String q) { main.post(() -> { if (upNext != null) upNext.typedElsewhere(q); }); }
    void searchMessage(JSONObject m) { if (upNext != null) upNext.found(m); }
    void addedMessage(JSONObject m) { if (upNext != null) upNext.added(m); }

    // --- Actions ------------------------------------------------------------------------

    private void command(String action) {
        Now now = last;
        if (now == null) return;
        if (!now.mac && action.equals("toggle") && !now.playing) RemoteService.makeAudible(ctx);
        if (now.remembered) {
            if (action.equals("toggle") || action.equals("next") || action.equals("previous")) LastPlayed.play(ctx, now);
            return;
        }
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
        PhoneWatch.control(ctx, now.app, action, wasPlaying);
        if (action.equals("shuffle") || action.equals("repeat")) phoneChanged();   // l'état supposé a changé
        // Le shuffle refait l'ordre de « À suivre » : on relit la liste du téléphone un instant après.
        if (action.equals("shuffle")) for (int d : new int[]{1000, 2500}) main.postDelayed(() -> { if (shown && last != null && !last.mac) feedPhoneQueue(true); }, d);
    }

    private void toast(String text) {
        android.widget.Toast.makeText(ctx, text, android.widget.Toast.LENGTH_SHORT).show();
    }

    private void seek(float fraction, boolean done) {
        Now now = last;
        if (now == null || now.duration <= 0 || now.remembered) return;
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



}
