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

/** L'îlot, étage 1 : ses champs, et la liste de ce que les étages du dessus fournissent. Index : docs/claude/android.md. */
abstract class IslandBase {
    // Tailles, en dp (l'allure du Mac, remise à l'échelle du téléphone).
    static final float PILL_W = 196, PILL_H = 30, OPEN_W = 340, SIDE = 22;   // SIDE : la même marge à gauche, à droite et en haut
    static final long IDLE_MS = SourceChooser.IDLE_MS;

    final Context ctx;
    final Context windowContext;      // le service d'accessibilité s'il est là (au-dessus de la barre d'état)
    final WindowManager wm;
    final Handler main = new Handler(Looper.getMainLooper());
    final float density;

    Now mac, phone;
    long pausedSince;
    boolean expanded, shown;
    /** L'îlot est en train de se refermer : sa fenêtre est encore grande, mais elle ne doit plus prendre aucun toucher. */
    boolean closing;
    long closingAt;          // depuis quand : une fermeture ne rend jamais la fenêtre intouchable plus d'une seconde
    String barStyle = "colored";
    boolean showFavorite = true, showShuffle = true, showRepeat = true, showCopy = false, wave = true;

    // Les vues.
    FrameLayout host, island, pill;
    LinearLayout box;
    ImageView pillArt, art, star;
    BarsView pillBars, bars;
    TextView title, artist, tag, left, right, handoffB;
    ImageView tagIcon;
    ImageView earsB;            // les écouteurs connectés et leur batterie, à l'opposé de « sur quel appareil »
    ImageView deviceB;          // « sur quel appareil », ancré à droite des commandes
    View deviceMenu;            // son menu, quand il est ouvert
    ProgressView progress;
    ImageView shuffleB, prevB, playB, nextB, repeatB, copyB;
    WindowManager.LayoutParams params;
    float open;                 // 0 replié, 1 déplié (pendant l'animation, entre les deux)
    int cutoutTop, cutoutBottom;     // px : le trou de la caméra (ou la barre d'état, faute de trou)
    int holeW, holeDx;               // px : sa largeur et son écart au milieu de l'écran
    float nudgeX, nudgeY, nudgeW, nudgeH;    // dp : calibrage réglé par Andy dans les réglages
    /** Réglages ouverts : l'îlot se montre avec un faux titre, pour qu'on puisse le caler sur la caméra. */
    static boolean calibrating;
    /** Le calendrier du Mac est allumé : la page « Agenda » n'existe que dans ce cas (réglage Expérimental). */
    static boolean calendarOn;
    // Page 2 (« À suivre », Mac seulement).
    UpNext upNext;
    LinearLayout queueBox;
    int page;                   // 0 lecteur, 1 « À suivre »
    float pageT;                // 0..1, pendant le glissement entre les deux
    boolean typing;
    float downX, downY, downLocalY;

    IslandBase(Context context, Context window) {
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
        nudgeX = prefs.getFloat("nudge.x", Experiments.nudge("x"));
        nudgeY = prefs.getFloat("nudge.y", Experiments.nudge("y"));
        nudgeW = prefs.getFloat("nudge.w", Experiments.nudge("w"));
        nudgeH = prefs.getFloat("nudge.h", Experiments.nudge("h"));
    }

    Now calibration;

    // --- Ce qui arrive ------------------------------------------------------------------

    /** Le Mac annonce son état (`null` : rien en lecture, ou plus relié). */
    // Position lâchée à la main : pendant 2,5 s on ne laisse pas une réponse tardive (ancienne position) faire sauter la barre.
    long seekTarget, seekAt, seekUntil;
    boolean seekOnMac;

    /** Dit au Mac ce que joue le téléphone : au changement de titre ou de lecture/pause, et après un saut dans le titre. */
    String phoneKey = "", artSent = "";
    long toldPosition, toldAt;

    // --- « À suivre » du Mac, quand c'est ce téléphone qui joue ----------------------------------

    String macQueueSig = "";
    final java.util.Map<String, String> macQueueArt = new java.util.HashMap<>();

    /** L'app du téléphone que le Mac est en train de montrer : ses boutons ne visent qu'elle. */
    String appToMac = "";

    // Source montrée : celle qui a démarré en dernier. Elle reste là même en pause (la personne ne veut pas
    // que l'îlot saute tout seul vers l'autre) ; seule une autre source qui DÉMARRE, ou un tap sur l'étiquette,
    // la change. Si la source choisie reste en pause plus de IDLE_MS, l'îlot passe à l'autre qui joue.
    final SourceChooser source = new SourceChooser();

    Now last;

    String liveArtKey = "", liveArtData = "";
    LinearLayout controls;
    /** Toucher la pochette l'agrandit au milieu du lecteur (titre et artiste dessous) ; la toucher encore la rend. */
    boolean bigCover, artWide;
    LinearLayout head, headText;
    TextView outTag;        // d'où sort le son, à droite de la qualité
    FrameLayout bigWrap;
    // Le morphing de la pochette : ce qui bouge (pochette, titre, barre, boutons), d'où ça part, et le ressort qui les ramène.
    View headSide, timeRow, controlsBar;
    float morphT, morphDelta, artSx = 1, artSy = 1, artR = 14, morphFromR = 14;      // artR : le rayon des coins de la pochette, en dp
    boolean morphing;
    final float[] morphDx = new float[5], morphDy = new float[5];
    final Spring bigSpring = new Spring(t -> applyMorph(t));

    // --- Fichier reçu du Mac : la pilule s'ouvre « en mode fichier » (même carte, sans commandes) ---------

    Now fileNow;
    final Runnable fileEnd = () -> { fileNow = null; refresh(); };

    android.net.Uri fileUri;

    /** Ce que fait « Annuler » (posé par RemoteService pour le transfert en cours). */
    Runnable fileCancel;
    final Runnable fileStall = () -> { if (fileNow != null && fileUri == null) fileDone(fileNow.title, false, "", null, null); };

    String fileMime;

    long fileEndAt;
    String fileText = "";
    /** Fini : « … · 3 s », puis la carte s'en va. */
    final Runnable fileCount = new Runnable() {
        @Override public void run() {
            if (fileNow == null || fileCancel != null) return;
            long left = fileEndAt - SystemClock.elapsedRealtime();
            if (left <= 0) { fileEnd.run(); return; }
            fileNow.artist = fileText + " · " + (left + 999) / 1000 + " s";
            draw(fileNow);
            main.postDelayed(this, 250);
        }
    };

    final Runnable idle = this::refresh;

    // --- L'icône de la source (Musique, Dia, Apple Music du téléphone…) devant « Sur le Mac » ---------

    final java.util.Map<String, Drawable> icons = new java.util.HashMap<>();
    final java.util.Set<String> asked = new java.util.HashSet<>();

    boolean shadeCovered, asideOn, under;

    // --- Le volume dans la pilule ---------------------------------------------------------

    // --- Dans l'appli Mirror : la pilule va se poser sous le logo (la page la dessine), la vraie s'efface --------

    boolean docked, dockHidden;

    VolumeGauge gauge, inlineGauge;
    View tagLine;
    DropZone drop;
    LiveCard card;              // l'aperçu d'un minuteur, d'un trajet, de la torche… à la place du lecteur
    LiveView liveView;
    Live.Item liveItem;
    Now liveNow;
    final Runnable gaugeEnd = () -> {
        if (gauge == null) return;
        gauge.animate().alpha(0).setDuration(180).withEndAction(() -> gauge.setVisibility(View.INVISIBLE)).start();
        if (liveView != null) liveView.animate().alpha(1).setDuration(180).start();
        if (inlineGauge != null) {
            inlineGauge.animate().alpha(0).setDuration(180).withEndAction(() -> inlineGauge.setVisibility(View.INVISIBLE)).start();
            tagLine.animate().alpha(1).setDuration(180).start();
        }
        pillArt.animate().alpha(1).setDuration(180).start();
        pillBars.animate().alpha(1).setDuration(180).start();
    };

    Runnable moveTo;
    View ghost;
    final Runnable moveRun = this::finishMove;
    final Runnable ghostRun = this::dropGhost;

    long panelGone;
    final Runnable asideEnd = new Runnable() {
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

    boolean sliding, cardSliding, ringing;

    CoverSwap swap;

    View names;
    LaunchShimmer shimmer;

    final Runnable tick = () -> {
        Now now = last;
        if (now == null || !expanded) return;
        if (!progress.dragging) updateTimes(now);
        if (now.playing) main.postDelayed(this.tickRef(), 250);
    };

    // --- Notification : l'îlot lui-même se morphe en carte, puis redevient ce qu'il était -----------------

    View notif;                 // le contenu de la carte, posé dans l'îlot
    float notifT;               // 0 : l'îlot normal, 1 : la carte
    int notifH;                 // px : hauteur de la carte
    final Spring notifSpring = new Spring(t -> { notifT = t; if (shown) setOpen(open); });

    // --- Dépliage -----------------------------------------------------------------------


    final Spring openSpring = new Spring(t -> setOpen(t));
    final Spring queueSpring = new Spring(t -> { pageT = t; setOpen(open); });

    Shake shake;

    // Fenêtre « serrée » : une fois l'îlot posé, la fenêtre ne couvre plus que lui. Sinon elle avale les touchers
    // autour (barre d'état, côtés, dessous) : on ne pourrait plus tirer le volet des notifications ni faire défiler
    // ce qu'il y a derrière. Pendant une animation, on la rend large (loosen) puis on la resserre (settle).
    int winY;        // px : haut de la fenêtre quand elle est serrée
    boolean tight;
    final Runnable tightenRun = this::tighten;

    Object backCallback;
    /** Le geste en cours a refermé l'îlot (ou le clavier) : il est avalé jusqu'au doigt levé. */
    boolean swallowing;
    android.content.BroadcastReceiver homeWatch;

    // Ces messages arrivent dès la connexion, avant que l'îlot ait été construit (pas d'autorisation, ou
    // rien en lecture) : on les retient et on les donne à la page une fois construite.
    JSONObject lastQueue;

    Boolean queueFeed;   // de quelle source vient la liste affichée (Mac : vrai)

    String phoneSig = "";

    AgendaView agenda;
    org.json.JSONArray lastAgenda;

    // --- Les petites vues ---------------------------------------------------------------




    /** Une miniature de vidéo (16/9) : même règle et mêmes tailles que sur le Mac (IslandModel.isWide, IslandView). */
    static boolean isWide(Now now) {
        return now.art != null && !now.file && now.art.getWidth() > now.art.getHeight() * 1.3f;
    }

    static String format(long ms) {
        long s = Math.max(ms, 0) / 1000;
        return String.format(java.util.Locale.US, "%d:%02d", s / 60, s % 60);
    }

    // --- Ce que les étages du dessus fournissent -------------------------------

    abstract void fileDone(String name, boolean ok, String text, android.net.Uri uri, String mime);
    abstract void refresh();
    abstract void gauge(float level, boolean paused);
    abstract void finishMove();
    abstract void dropGhost();
    abstract void back();
    abstract void hide();
    abstract void hide(boolean animate);
    abstract void place();
    abstract void measureHole();
    abstract int dp(float v);
    abstract void build();
    abstract GradientDrawable black(float radiusDp);
    abstract void round(View view, float radiusDp);
    abstract int[] colors(Now now);
    abstract void size(View view, int w, int h);
    abstract void draw(Now now);
    abstract void updateTimes(Now now);
    abstract Runnable tickRef();
    abstract void setExpanded(boolean value);
    abstract void applyBigCover();
    abstract void placeBigCover();
    abstract void applyMorph(float t);
    abstract void loosen();
    abstract void settle();
    abstract void tighten();
    abstract void fixWindow(boolean full);
    abstract int pillH();
    abstract int pillShift();
    abstract int collapsedTop();
    abstract void queueResized();
    abstract int topPad();
    abstract int boxHeight();
    abstract void setOpen(float t);
    abstract boolean pagesOn();
    abstract void setPage(int value);
    abstract void setTyping(boolean on);
    abstract void focus();
    abstract void watchHome(boolean on);
    abstract int touchFlag(int flags, boolean covered);
    abstract void feedQueue(Now now);
    abstract void feedPhoneQueue(boolean force);
    abstract void closeDevices();
    abstract void openDevices();
    abstract void openEars();
    abstract void command(String action);
    abstract void toast(String text);
    abstract void seek(float fraction, boolean done);
    abstract void copy();
}
