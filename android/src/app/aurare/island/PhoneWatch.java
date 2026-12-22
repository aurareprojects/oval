package app.aurare.island;

import android.content.ComponentName;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSession;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.os.Handler;
import android.os.Looper;
import android.service.notification.NotificationListenerService;
import java.util.*;

/**
 * Lit les lecteurs ouverts sur le téléphone (Apple Music, YouTube…) pour que l'îlot montre ce qui y joue
 * quand le Mac est éteint. Il faut l'accès aux notifications d'Android : c'est lui qui laisse les lire.
 */
public class PhoneWatch extends NotificationListenerService {
    private static PhoneWatch instance;

    /** Ce qu'ouvre la notification de cette app pour cette conversation, si elle est encore dans le volet. */
    static android.app.PendingIntent conversation(String pkg, String name) {
        PhoneWatch watch = instance;
        if (watch == null || pkg == null || name == null || name.trim().isEmpty()) return null;
        try {
            for (android.service.notification.StatusBarNotification sbn : watch.getActiveNotifications()) {
                if (!sbn.getPackageName().equals(pkg)) continue;
                android.os.Bundle e = sbn.getNotification().extras;
                for (String key : new String[]{"android.conversationTitle", "android.title"}) {
                    CharSequence title = e.getCharSequence(key);
                    if (title != null && title.toString().trim().equalsIgnoreCase(name.trim())) return sbn.getNotification().contentIntent;
                }
            }
        } catch (RuntimeException ignored) {
        }
        return null;
    }

    /** L'accès aux notifications, quand Android nous l'a ouvert (voir OneUi). */
    static NotificationListenerService listener() { return instance; }

    /** Les réglages ont changé (autres lecteurs permis ou non) : on relit les lecteurs ouverts. */
    static void refollow() {
        PhoneWatch watch = instance;
        if (watch == null || watch.manager == null) return;
        try { watch.follow(watch.manager.getActiveSessions(new ComponentName(watch, PhoneWatch.class))); } catch (RuntimeException ignored) { }
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final Map<String, MediaController.Callback> watching = new HashMap<>();
    private final Map<String, MediaController> controllers = new HashMap<>();
    private MediaSessionManager manager;

    /** Les appels, minuteurs, trajets déjà en cours quand l'îlot démarre (voir Live). */
    static void scanLive() {
        PhoneWatch watch = instance;
        if (watch == null) return;
        try { Live.scan(watch.getActiveNotifications()); } catch (RuntimeException ignored) { }
    }

    /** On change de réseau (Wi-Fi, 4G) : la qualité du morceau change avec lui, et l'app ne l'annonce pas toujours. */
    private final android.net.ConnectivityManager.NetworkCallback network = new android.net.ConnectivityManager.NetworkCallback() {
        private Boolean wifi;
        @Override public void onCapabilitiesChanged(android.net.Network n, android.net.NetworkCapabilities caps) {
            boolean now = caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI);
            if (wifi != null && wifi == now) return;
            wifi = now;
            main.post(() -> {
                for (int delay : new int[]{0, 2500, 8000, 20000}) main.postDelayed(PhoneWatch.this::changed, delay);
            });
        }
        @Override public void onLost(android.net.Network n) { wifi = null; }
    };
    private boolean networkWatched;

    private void watchNetwork(boolean on) {
        if (on == networkWatched) return;
        try {
            android.net.ConnectivityManager cm = getSystemService(android.net.ConnectivityManager.class);
            if (on) cm.registerDefaultNetworkCallback(network); else cm.unregisterNetworkCallback(network);
            networkWatched = on;
        } catch (RuntimeException ignored) {
        }
    }

    @Override public void onListenerConnected() {
        instance = this;
        watchNetwork(true);
        if (Experiments.live(this)) main.post(PhoneWatch::scanLive);
        manager = getSystemService(MediaSessionManager.class);
        ComponentName me = new ComponentName(this, PhoneWatch.class);
        manager.addOnActiveSessionsChangedListener(this::follow, me, main);
        follow(manager.getActiveSessions(me));
    }

    @Override public void onListenerDisconnected() {
        watchNetwork(false);
        stopWatching();
        PhoneQueue.sessions(this, Collections.emptyList());
        instance = null;
    }

    @Override public void onDestroy() {
        watchNetwork(false);
        stopWatching();
        if (instance == this) instance = null;
        super.onDestroy();
    }

    // Les notifications des autres apps, montrées dans l'îlot (voir NotifCard).
    @Override public void onNotificationPosted(android.service.notification.StatusBarNotification sbn, RankingMap map) {
        if (sbn != null && Experiments.anyNotificationUse(this)) main.post(() -> { OneUi.posted(this, sbn); Live.posted(sbn); NotifCard.posted(this, sbn, map); });
    }

    @Override public void onNotificationRemoved(android.service.notification.StatusBarNotification sbn) {
        if (Experiments.anyNotificationUse(this)) main.post(() -> { Live.removed(sbn); NotifCard.removed(sbn); });
    }

    @Override public void onNotificationRemoved(android.service.notification.StatusBarNotification sbn, RankingMap map, int reason) {
        if (sbn != null && Experiments.notifications(this)) main.post(() -> NotifCard.gone(this, sbn, reason));
        super.onNotificationRemoved(sbn, map, reason);
    }

    static void cancel(String key) {
        PhoneWatch watch = instance;
        if (watch == null) return;
        try { watch.cancelNotification(key); } catch (RuntimeException ignored) { }
    }

    private void stopWatching() {
        for (Map.Entry<String, MediaController> entry : controllers.entrySet())
            entry.getValue().unregisterCallback(watching.get(entry.getKey()));
        controllers.clear();
        watching.clear();
    }

    /** Toutes les apps qui jouent sur le téléphone (Oval mis à part) : l'îlot montre l'une d'elles. */
    private void follow(List<MediaController> list) {
        stopWatching();
        sessions.clear();
        if (list != null) {
            for (MediaController controller : list) {
                if (getPackageName().equals(controller.getPackageName())) continue;
                if (!Experiments.followed(this, controller.getPackageName())) continue;   // socle : les lecteurs de musique seulement
                sessions.add(controller);
                MediaController.Callback callback = new MediaController.Callback() {
                    @Override public void onPlaybackStateChanged(PlaybackState state) {
                        if (playing(state)) lastApp = controller.getPackageName();
                        PhoneQueue.changed(controller);
                        changed();
                    }
                    @Override public void onMetadataChanged(MediaMetadata metadata) { PhoneQueue.changed(controller); changed(); }
                    // Apple Music écrit la qualité ici, parfois après coup et sans autre nouvelle.
                    @Override public void onExtrasChanged(android.os.Bundle extras) { changed(); }
                    @Override public void onQueueChanged(List<MediaSession.QueueItem> queue) { PhoneQueue.changed(controller); changed(); }
                };
                controller.registerCallback(callback, main);
                controllers.put(controller.getPackageName(), controller);
                watching.put(controller.getPackageName(), callback);
            }
        }
        PhoneQueue.sessions(this, sessions);
        changed();
    }

    // --- Ce que joue le téléphone, pour l'îlot ---------------------------------------------

    private static final List<MediaController> sessions = new ArrayList<>();

    private void changed() {
        RemoteService.phoneChanged();
    }

    /** Le lecteur d'une app précise, s'il est ouvert sur le téléphone. */
    static MediaController controllerFor(String pkg) {
        for (MediaController c : sessions) if (pkg.equals(c.getPackageName())) return c;
        return null;
    }

    /** Un navigateur : ce qu'il joue ne se nomme pas (Instagram, une vidéo…), on ne le montre pas comme lecteur. */
    static boolean isBrowser(String pkg) {
        return pkg.equals("com.android.chrome") || pkg.equals("org.mozilla.firefox") || pkg.equals("com.sec.android.app.sbrowser")
                || pkg.equals("com.brave.browser") || pkg.equals("com.microsoft.emmx") || pkg.equals("com.opera.browser")
                || pkg.equals("com.kiwibrowser.browser") || pkg.equals("com.duckduckgo.mobile.android");
    }

    /** La dernière app qu'on a vue jouer : en pause, c'est toujours elle « le lecteur du téléphone ». */
    static String lastApp = "";

    /** Fait de cette app « le lecteur du téléphone », si elle a un morceau. Faux : elle n'en a pas. */
    static boolean prefer(String pkg) {
        MediaController c = controllerFor(pkg);
        if (c == null || c.getMetadata() == null) return false;
        lastApp = pkg;
        return true;
    }

    private static boolean playing(PlaybackState state) {
        return state != null && state.getState() == PlaybackState.STATE_PLAYING;
    }

    /**
     * L'app qui joue, sinon la dernière qui a joué. La première de la liste d'Android seulement si on n'a encore
     * rien vu jouer : avec Deezer et Apple Music ouverts, « lecture » relançait sinon l'une ou l'autre au hasard.
     */
    static MediaController phoneController() {
        MediaController first = null, last = null, mineEmpty = null;
        for (MediaController c : sessions) {
            if (isBrowser(c.getPackageName())) continue;      // un site dans un navigateur (Instagram…) n'est pas « le lecteur du téléphone »
            boolean mine = c.getPackageName().equals(lastApp);
            if (playing(c.getPlaybackState())) { if (mine) return c; if (last == null || !playing(last.getPlaybackState())) last = c; }
            else if (mine && c.getMetadata() != null && last == null) last = c;
            else if (mine && c.getMetadata() == null) mineEmpty = c;
            if (first == null && c.getMetadata() != null) first = c;
        }
        if (last != null && playing(last.getPlaybackState())) lastApp = last.getPackageName();
        if (last != null) return last;
        // Sans titre un instant (Deezer le fait) : c'est toujours elle. Passer à la suivante faisait alterner Deezer et Apple Music.
        if (mineEmpty != null) return mineEmpty;
        // L'ordre de la liste d'Android change tout seul : la première choisie est retenue.
        if (first != null) lastApp = first.getPackageName();
        return first;
    }

    /**
     * Commande le lecteur du téléphone. D'abord les commandes de transport ; si l'app ne déclare pas l'action
     * (certaines ne le font pas), on lui envoie la touche média, comme un casque. Un refus est noté dans les
     * réglages de Mirror (sous « Mises à jour »).
     */
    static void control(android.content.Context ctx, String app, String action, boolean playing) {
        // Le bouton vise l'app qu'on voyait. Si elle a fermé son lecteur (un message vocal mis en pause, par exemple),
        // on ne fait rien : « lecture » partait sinon vers l'app suivante, et relançait Apple Music.
        boolean named = app != null && !app.isEmpty();
        MediaController c = named ? controllerFor(app) : phoneController();
        if (c == null) return;
        try {
            PlaybackState st = c.getPlaybackState();
            long actions = st == null ? 0 : st.getActions();
            MediaController.TransportControls t = c.getTransportControls();
            if (action.equals("next") && PhoneQueue.next(c)) return;      // Deezer sans titre derrière : on lance le nôtre
            int key;
            boolean declared;
            switch (action) {
                case "next":
                    key = android.view.KeyEvent.KEYCODE_MEDIA_NEXT;
                    declared = (actions & PlaybackState.ACTION_SKIP_TO_NEXT) != 0;
                    if (declared) t.skipToNext();
                    break;
                case "previous":
                    key = android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS;
                    declared = (actions & PlaybackState.ACTION_SKIP_TO_PREVIOUS) != 0;
                    if (declared) t.skipToPrevious();
                    break;
                case "toggle":
                    key = playing ? android.view.KeyEvent.KEYCODE_MEDIA_PAUSE : android.view.KeyEvent.KEYCODE_MEDIA_PLAY;
                    declared = (actions & (playing ? PlaybackState.ACTION_PAUSE : PlaybackState.ACTION_PLAY)) != 0;
                    if (declared) { if (playing) t.pause(); else t.play(); }
                    break;
                default:
                    extra(ctx, action);
                    return;
            }
            if (!declared) {
                c.dispatchMediaButtonEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_DOWN, key));
                c.dispatchMediaButtonEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_UP, key));
            }
            // Vérification : si rien n'a bougé au bout d'un instant, on passe par le système (comme un casque),
            // et on note ce qui s'est passé dans les réglages de Mirror pour comprendre.
            final String pkg = c.getPackageName();
            final MediaMetadata beforeMeta = c.getMetadata();
            final String beforeTitle = beforeMeta == null ? "" : String.valueOf(beforeMeta.getString(MediaMetadata.METADATA_KEY_TITLE));
            final boolean beforePlaying = st != null && st.getState() == PlaybackState.STATE_PLAYING;
            final boolean wasDeclared = declared;
            final long beforeActions = actions;
            final int sysKey = key;
            new Handler(Looper.getMainLooper()).postDelayed(() -> {
                MediaController now = controllerFor(pkg);
                boolean moved;
                if (now == null) moved = true;
                else if (action.equals("toggle")) {
                    PlaybackState ns = now.getPlaybackState();
                    moved = (ns != null && ns.getState() == PlaybackState.STATE_PLAYING) != beforePlaying;
                } else {
                    MediaMetadata nm = now.getMetadata();
                    moved = nm == null || !beforeTitle.equals(String.valueOf(nm.getString(MediaMetadata.METADATA_KEY_TITLE)));
                }
                String note = action + " → " + pkg + " : actions=" + beforeActions + (wasDeclared ? " (transport)" : " (touche)") + customNames(st)
                        + (moved ? " : OK" : " : sans effet, repli système");
                ctx.getSharedPreferences("island", android.content.Context.MODE_PRIVATE).edit().putString("crash.note", note).apply();
                if (!moved && sysKey == android.view.KeyEvent.KEYCODE_MEDIA_PLAY) {
                    t.play();       // jamais la touche « lecture » du système : Android choisirait l'app
                } else if (!moved) {
                    android.media.AudioManager am = ctx.getSystemService(android.media.AudioManager.class);
                    am.dispatchMediaKeyEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_DOWN, sysKey));
                    am.dispatchMediaKeyEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_UP, sysKey));
                }
            }, 900);
        } catch (RuntimeException e) {
            ctx.getSharedPreferences("island", android.content.Context.MODE_PRIVATE).edit()
                    .putString("crash.note", "Commande " + action + " refusée par " + c.getPackageName() + " : " + e).apply();
        }
    }

    /** Les actions « mélange » et « répétition » déjà vues chez chaque app (`paquet#shuffle`). */
    private static final java.util.Set<String> seenActions = new java.util.HashSet<>();
    private static final java.util.regex.Pattern SHUFFLE = java.util.regex.Pattern.compile("shuffle|m[eé]lang|al[eé]atoire", java.util.regex.Pattern.CASE_INSENSITIVE);
    private static final java.util.regex.Pattern REPEAT = java.util.regex.Pattern.compile("repeat|r[eé]p[eé]t|boucle|loop", java.util.regex.Pattern.CASE_INSENSITIVE);
    /** Spotify (et Apple Music) : le « like » n'est pas une note cœur mais un bouton spécial (« Ajouter à la collection » / « Supprimer de la collection »), dont le NOM dit l'état. */
    private static final java.util.regex.Pattern LIKE = java.util.regex.Pattern.compile("favori|favorite|collection|librar|biblioth|\\blike|j'aime|enregistr|\\bsave", java.util.regex.Pattern.CASE_INSENSITIVE);
    private static final java.util.regex.Pattern UNLIKE = java.util.regex.Pattern.compile("supprim|remove|retir|unlike|ne plus|enlev|delete", java.util.regex.Pattern.CASE_INSENSITIVE);
    private static final Map<String, Integer> guess = new HashMap<>();   // état supposé du mélange / de la répétition

    private static PlaybackState.CustomAction customAction(PlaybackState st, java.util.regex.Pattern p) {
        if (st == null || st.getCustomActions() == null) return null;
        for (PlaybackState.CustomAction a : st.getCustomActions())
            if (p.matcher(String.valueOf(a.getName())).find() || p.matcher(String.valueOf(a.getAction())).find()) return a;
        return null;
    }

    /** Favori, mélange, répétition : ce que l'app sait faire (sinon rien ne se passe, et on le dit dans les réglages). */
    static void extra(android.content.Context ctx, String action) {
        MediaController c = phoneController();
        if (c == null) return;
        String pkg = c.getPackageName();
        try {
            MediaController.TransportControls t = c.getTransportControls();
            switch (action) {
                case "favorite": {
                    MediaMetadata m = c.getMetadata();
                    android.media.Rating r = m == null ? null : m.getRating(MediaMetadata.METADATA_KEY_USER_RATING);
                    PlaybackState.CustomAction like = r != null && r.getRatingStyle() == android.media.Rating.RATING_HEART ? null : customAction(c.getPlaybackState(), LIKE);
                    if (like != null) t.sendCustomAction(like, null);      // Spotify : le bouton de sa notification
                    else t.setRating(android.media.Rating.newHeartRating(r == null || !r.hasHeart()));
                    break;
                }
                case "shuffle": {
                    PlaybackState.CustomAction a = customAction(c.getPlaybackState(), SHUFFLE);
                    if (a != null) { t.sendCustomAction(a, null); guess.put(pkg + "#shuffle", 1 - guess.getOrDefault(pkg + "#shuffle", 0)); }
                    break;
                }
                case "repeat": {
                    PlaybackState.CustomAction a = customAction(c.getPlaybackState(), REPEAT);
                    if (a != null) { t.sendCustomAction(a, null); guess.put(pkg + "#repeat", (guess.getOrDefault(pkg + "#repeat", 0) + 1) % 3); }
                    break;
                }
                default: break;
            }
        } catch (RuntimeException e) {
            ctx.getSharedPreferences("island", android.content.Context.MODE_PRIVATE).edit()
                    .putString("crash.note", action + " refusé par " + pkg + " : " + e).apply();
        }
    }

    // --- La file de l'app du téléphone (même forme que celle du Mac, pour la même liste) -----------

    private static final Map<String, android.graphics.Bitmap> queueArt = new HashMap<>();

    /** Les pochettes que l'app ne donne que par une adresse (content:// ou https://), par identifiant. */
    private static final Map<String, android.net.Uri> queueUri = new HashMap<>();
    private static final java.util.concurrent.ExecutorService artLoader = java.util.concurrent.Executors.newFixedThreadPool(3);

    /** La pochette d'un titre de la file : tout de suite si l'app l'a donnée en image, sinon lue à son adresse. */
    static void queueArt(android.content.Context ctx, String id, java.util.function.Consumer<android.graphics.Bitmap> done) {
        android.graphics.Bitmap known = queueArt.get(id);
        if (known != null) { done.accept(known); return; }
        final android.net.Uri uri = queueUri.get(id);
        if (uri == null) { done.accept(null); return; }
        artLoader.execute(() -> {
            android.graphics.Bitmap bitmap = readArt(ctx, uri);
            new Handler(Looper.getMainLooper()).post(() -> done.accept(bitmap));
        });
    }

    private static android.graphics.Bitmap readArt(android.content.Context ctx, android.net.Uri uri) {
        String scheme = uri.getScheme();
        java.net.HttpURLConnection web = null;
        try {
            java.io.InputStream in;
            if ("https".equals(scheme)) {
                web = (java.net.HttpURLConnection) new java.net.URL(uri.toString()).openConnection();
                web.setConnectTimeout(6000);
                web.setReadTimeout(6000);
                in = web.getInputStream();
            } else if ("content".equals(scheme) || "android.resource".equals(scheme)) {
                in = ctx.getContentResolver().openInputStream(uri);
            } else return null;
            if (in == null) return null;
            java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
            try (java.io.InputStream stream = in) {
                byte[] buffer = new byte[16384];
                for (int n; (n = stream.read(buffer)) > 0; ) {
                    bytes.write(buffer, 0, n);
                    if (bytes.size() > 8_000_000) return null;
                }
            }
            byte[] data = bytes.toByteArray();
            android.graphics.BitmapFactory.Options options = new android.graphics.BitmapFactory.Options();
            options.inJustDecodeBounds = true;
            android.graphics.BitmapFactory.decodeByteArray(data, 0, data.length, options);
            options.inSampleSize = 1;
            while (Math.max(options.outWidth, options.outHeight) / options.inSampleSize > 512) options.inSampleSize *= 2;
            options.inJustDecodeBounds = false;
            return android.graphics.BitmapFactory.decodeByteArray(data, 0, data.length, options);
        } catch (Exception e) {
            return null;
        } finally {
            if (web != null) web.disconnect();
        }
    }

    /** « À suivre » du téléphone, dans la même forme que celle du Mac (voir PhoneQueue). */
    static org.json.JSONObject queueJson() {
        return PhoneQueue.json(phoneController(), queueArt, queueUri);
    }

    /** Une pochette donnée par une adresse web (les résultats de recherche). */
    static void webArt(android.content.Context ctx, String url, java.util.function.Consumer<android.graphics.Bitmap> done) {
        artLoader.execute(() -> {
            android.graphics.Bitmap bitmap = readArt(ctx, android.net.Uri.parse(url));
            new Handler(Looper.getMainLooper()).post(() -> done.accept(bitmap));
        });
    }

    /** Tout ce qu'Android sait du lecteur : à lire pour comprendre ce que l'app permet (réglages de Mirror). */
    static String diagnose() {
        MediaController c = phoneController();
        if (c == null) return "Aucun lecteur détecté sur le téléphone.";
        StringBuilder b = new StringBuilder("App : " + c.getPackageName() + "\n");
        PlaybackState st = c.getPlaybackState();
        if (st != null) {
            b.append("État : ").append(st.getState()).append(", position ").append(st.getPosition()).append(" ms, vitesse ").append(st.getPlaybackSpeed()).append("\n");
            long a = st.getActions();
            String[] names = {"stop", "pause", "play", "retour rapide", "précédent", "suivant", "avance rapide", "lire", "seek", "note", "lire par recherche"};
            long[] bits = {1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 2048};
            b.append("Actions :");
            for (int i = 0; i < bits.length; i++) if ((a & bits[i]) != 0) b.append(' ').append(names[i]).append(',');
            if ((a & (1L << 12)) != 0) b.append(" file,");
            if ((a & (1L << 18)) != 0) b.append(" mode répétition,");
            if ((a & (1L << 21)) != 0) b.append(" mode mélange,");
            b.append(" (brut ").append(a).append(")\n");
            b.append("Boutons spéciaux :");
            if (st.getCustomActions() != null) for (PlaybackState.CustomAction ca : st.getCustomActions()) b.append(" « ").append(ca.getName()).append(" » (").append(ca.getAction()).append("),");
            b.append("\n");
        }
        MediaMetadata m = c.getMetadata();
        if (m != null) {
            b.append("Durée : ").append(m.getLong(MediaMetadata.METADATA_KEY_DURATION)).append(" ms\n");
            b.append("Note : ");
            android.media.Rating r = m.getRating(MediaMetadata.METADATA_KEY_USER_RATING);
            b.append(r == null ? "aucune" : "style " + r.getRatingStyle() + (r.getRatingStyle() == android.media.Rating.RATING_HEART ? (r.hasHeart() ? " (cœur)" : " (pas de cœur)") : "")).append("\n");
            b.append("Clés :");
            for (String k : m.keySet()) b.append(' ').append(k.replace("android.media.metadata.", "")).append(',');
            b.append("\n");
        }
        for (int source = 0; source < 2; source++) {
            android.os.Bundle ex = source == 0 ? (st == null ? null : st.getExtras()) : c.getExtras();
            b.append(source == 0 ? "Infos de l’état :" : "Infos de la session :");
            if (ex == null) b.append(" aucune");
            else for (String k : ex.keySet()) b.append(' ').append(k.replace("com.apple.android.music.playback.playbackstate.PLAYBACK_STATE_EXTRA_", "")).append('=').append(String.valueOf(ex.get(k))).append(',');
            b.append("\n");
        }
        b.append("Badge retenu : ").append(lastBadge.isEmpty() ? "aucun" : lastBadge).append("\n");
        List<MediaSession.QueueItem> q = c.getQueue();
        b.append("File : ").append(q == null ? "non fournie" : q.size() + " titres").append("\n");
        if (q != null) {
            int images = 0, addresses = 0;
            String example = "";
            for (MediaSession.QueueItem item : q) {
                if (item.getDescription().getIconBitmap() != null) images++;
                else if (item.getDescription().getIconUri() != null) {
                    addresses++;
                    if (example.isEmpty()) example = " (" + item.getDescription().getIconUri().getScheme() + ")";
                }
            }
            b.append("Pochettes de la file : ").append(images).append(" en image, ").append(addresses).append(" par adresse").append(example)
                    .append(", ").append(q.size() - images - addresses).append(" sans rien\n");
        }
        return b.toString();
    }

    /** Les boutons spéciaux que l'app déclare (mélange, répétition…) : utile pour savoir ce qu'on peut commander. */
    private static String customNames(PlaybackState st) {
        if (st == null || st.getCustomActions() == null || st.getCustomActions().isEmpty()) return "";
        StringBuilder b = new StringBuilder(" ; boutons : ");
        for (PlaybackState.CustomAction a : st.getCustomActions()) b.append(a.getName()).append(" / ");
        return b.toString();
    }

    /** La qualité en cours, lue dans ce que l'app publie. Apple Music donne son codec ; Deezer ne dit rien. */
    /** La dernière qualité lue : montrée tant que l'app n'a pas encore dit celle du nouveau titre. */
    private static String lastBadge = "";

    private static String lastTrace = "";

    /** Pour comprendre un badge de qualité absent : ce que l'app publie, écrit dans le journal (une fois par changement). */
    private static void traceBadge(String what) {
        if (what.equals(lastTrace)) return;
        lastTrace = what;
        android.util.Log.i("MirrorBadge", what);
    }

    private static String badge(MediaController c) {
        if (PhoneQueue.DEEZER.equals(c.getPackageName())) {
            IslandService screen = IslandService.instance;     // lu sur l'écran de Deezer, voir IslandService
            return screen != null && screen.getSharedPreferences("island", android.content.Context.MODE_PRIVATE).getBoolean("deezer.hifi", false) ? "hifi" : "";
        }
        PlaybackState state = c.getPlaybackState();
        if (!PhoneQueue.APPLE.equals(c.getPackageName())) return "";
        // Apple Music écrit le codec tantôt dans l'état de lecture, tantôt dans les infos de la session : on prend celui qui l'a.
        android.os.Bundle extras = state == null ? null : state.getExtras();
        if (extras == null || !extras.containsKey("com.apple.android.music.playback.playbackstate.PLAYBACK_STATE_EXTRA_PLAYBACK_FORMAT_CODEC_MIME_TYPE"))
            extras = c.getExtras() != null ? c.getExtras() : extras;
        if (extras == null) { traceBadge("aucune info publiée"); return lastBadge; }
        String key = "com.apple.android.music.playback.playbackstate.PLAYBACK_STATE_EXTRA_PLAYBACK_FORMAT_";
        traceBadge("format : profondeur " + extras.getInt(key + "BIT_DEPTH") + " ; débit " + extras.getInt(key + "BIT_RATE") + " ; variante " + extras.get("com.apple.android.music.playback.playbackstate.PLAYBACK_STATE_EXTRA_AUDIO_VARIANT") + " ; codec : " + extras.getString(key + "CODEC_MIME_TYPE") + " / " + extras.getString(key + "CODECS") + " ; échantillonnage : " + extras.getInt(key + "SAMPLE_RATE"));
        try {
            String codec = (extras.getString(key + "CODEC_MIME_TYPE", "") + " " + extras.getString(key + "CODECS", "")).toLowerCase();
            if (codec.trim().isEmpty()) return lastBadge;
            // Apple Music annonce « mp4a-latm » (le conteneur) même pour de l'ALAC : le débit tranche (AAC ≤ 320 kb/s, Lossless ≥ 700 kb/s).
            int rate = extras.getInt(key + "SAMPLE_RATE"), bits = extras.getInt(key + "BIT_RATE"), depth = extras.getInt(key + "BIT_DEPTH");
            if (bits <= 0 && !codec.contains("alac")) return lastBadge;      // le débit n'est pas encore publié (-1) : on garde ce qui était montré, pas de clignotement
            if (bits >= 700000) return lastBadge = rate > 48000 || depth > 16 ? "hires" : "lossless";
            if (codec.contains("alac")) return lastBadge = extras.getInt(key + "SAMPLE_RATE") > 48000 ? "hires" : "lossless";
            if (codec.contains("eac3") || codec.contains("ec-3") || codec.contains("ec+3")) return lastBadge = "atmos";
        } catch (RuntimeException ignored) {
        }
        return lastBadge = "";
    }

    /** `null` : rien sur le téléphone. */
    static Now phoneNow() {
        MediaController c = phoneController();
        if (c == null || c.getMetadata() == null) return null;
        MediaMetadata m = c.getMetadata();
        String title = m.getString(MediaMetadata.METADATA_KEY_TITLE);
        if (title == null || title.isEmpty()) return null;
        PlaybackState state = c.getPlaybackState();
        Now now = new Now();
        now.mac = false;
        now.title = title;
        now.artist = m.getString(MediaMetadata.METADATA_KEY_ARTIST) == null ? "" : m.getString(MediaMetadata.METADATA_KEY_ARTIST);
        now.app = c.getPackageName();
        now.duration = Math.max(m.getLong(MediaMetadata.METADATA_KEY_DURATION), 0);
        if (state != null) {
            now.playing = state.getState() == PlaybackState.STATE_PLAYING;
            now.position = Math.max(state.getPosition(), 0);
            // Certaines apps ne datent pas leur position (0) : on compterait depuis l'allumage du téléphone (« 10 heures »).
            if (state.getLastPositionUpdateTime() > 0) now.at = state.getLastPositionUpdateTime();
        }
        // Coeur (favori) : seulement si l'app le déclare comme une note « cœur ».
        android.media.Rating rating = m.getRating(MediaMetadata.METADATA_KEY_USER_RATING);
        if (rating != null && rating.getRatingStyle() == android.media.Rating.RATING_HEART) now.favorite = rating.hasHeart();
        else {
            PlaybackState.CustomAction like = customAction(state, LIKE);
            if (like != null) now.favorite = UNLIKE.matcher(String.valueOf(like.getName())).find() || UNLIKE.matcher(String.valueOf(like.getAction())).find();
        }
        // Mélange et répétition : des boutons spéciaux de l'app, dont Android ne dit pas l'état (on le suit à la main).
        // Deezer ne déclare ces actions qu'en lecture : une fois vues, on les garde affichées en pause (la commande, elle, attend la lecture).
        String pkgName = c.getPackageName();
        if (customAction(state, SHUFFLE) != null) seenActions.add(pkgName + "#shuffle");
        if (customAction(state, REPEAT) != null) seenActions.add(pkgName + "#repeat");
        if (seenActions.contains(pkgName + "#shuffle")) now.shuffle = guess.getOrDefault(pkgName + "#shuffle", 0) == 1;
        if (seenActions.contains(pkgName + "#repeat")) now.repeat = guess.getOrDefault(pkgName + "#repeat", 0);
        now.badge = badge(c);
        // Spotify ne dit pas sa qualité à Android : si tu l'as réglée en sans perte, un réglage de Mirror affiche le mot.
        if (now.badge.isEmpty() && SpotifyWeb.PKG.equals(c.getPackageName()) && PhoneVolume.app != null && Experiments.prefs(PhoneVolume.app).getBoolean("spotifyLossless", false)) now.badge = "lossless";
        android.graphics.Bitmap art = m.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART);
        if (art == null) art = m.getBitmap(MediaMetadata.METADATA_KEY_ART);
        if (art == null) art = m.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON);
        now.art = art;
        now.tint = Now.tintOf(art);
        return now;
    }
}
