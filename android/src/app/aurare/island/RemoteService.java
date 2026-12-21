package app.aurare.island;

import android.content.Context;

import android.os.Build;

import android.app.*;
import android.content.*;
import android.content.pm.ServiceInfo;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.AudioAttributes;
import android.media.MediaMetadata;
import android.media.VolumeProvider;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.*;
import android.util.Base64;
import java.util.concurrent.*;
import org.json.JSONObject;

/**
 * Tourne en arrière-plan : tient la liaison avec le Mac et la présente à Android
 * comme un lecteur « distant ». C'est ce qui donne le lecteur dans les
 * notifications (et la Now Bar) et les boutons de volume sur le volume du Mac.
 */
public class RemoteService extends Service {
    private static final String CHANNEL = "lecture";
    private static final int STEPS = 10;
    /** Pas relié au Mac : les boutons de volume restent au téléphone. */
    static volatile boolean macIdle = true;

    private static volatile RemoteService instance;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService sender = Executors.newSingleThreadExecutor();
    /** Les pochettes ont leurs propres fils : sur celui des commandes, un clic de volume attendait derrière elles. */
    private final ExecutorService images = Executors.newFixedThreadPool(3);
    private final ScheduledExecutorService pinger = Executors.newSingleThreadScheduledExecutor();
    private volatile Link link;
    private volatile boolean running;
    private Thread thread;

    private Island island;
    private Now macNow;
    private MediaSession session;
    private VolumeProvider volume;
    private String title = "Connexion au Mac…", artist = "", artworkId = "";
    private Bitmap artwork;
    private long duration, position;
    private boolean playing;
    private int commandId;
    private MicWatch mic;

    /** Dernier message reçu du Mac : un ping part toutes les PING_S secondes, donc un long silence = liaison morte. */
    private volatile long heard;
    private static final int PING_S = 12;
    private static final long PROBE_MS = 3500;
    /** Réveille la boucle de liaison quand elle attend avant de réessayer. */
    private final Object retry = new Object();
    private boolean retryNow;
    private long volumeSetAt = -10_000;
    private int volumeWanted;
    private double macVolume = -1;       // le dernier volume annoncé par le Mac
    /** Une coupure de quelques secondes ne se voit pas : on ne déclare le Mac perdu qu'après ce délai. */
    private static final long LOST_AFTER_MS = 8000;
    private boolean losing;
    private final Runnable lost = () -> {
        losing = false;
        title = "Mac injoignable";
        artist = "Nouvel essai…";
        artwork = null;
        artworkId = "";
        playing = false;
        macNow = null;
        island.macChanged(null);
        hold(false);
        publish();
    };

    /**
     * On va se servir de la liaison (îlot ouvert, bouton, écran rallumé) : si on attendait pour réessayer,
     * on réessaie tout de suite ; si on se croit relié mais que le Mac ne répond pas à un ping, on coupe et on rebranche.
     */
    static void nudge() {
        RemoteService service = instance;
        if (service != null) service.probe();
    }

    private void probe() {
        Link l = link;
        if (l == null) {
            synchronized (retry) { retryNow = true; retry.notifyAll(); }
            return;
        }
        long asked = SystemClock.elapsedRealtime();
        if (asked - heard < 2000) return;
        send("ping", new JSONObject());
        main.postDelayed(() -> { if (link == l && heard < asked) l.close(); }, PROBE_MS);
    }

    private final BroadcastReceiver wake = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) { probe(); }
    };
    private final android.net.ConnectivityManager.NetworkCallback network = new android.net.ConnectivityManager.NetworkCallback() {
        @Override public void onAvailable(android.net.Network n) { probe(); }
    };

    /** Réglages : le calibrage de l'îlot a changé. */
    static void recalibrate() {
        RemoteService service = instance;
        if (service != null) service.main.post(() -> service.island.recalibrate());
    }

    /** Réglages ouverts ou fermés : l'îlot de calibrage apparaît ou part. */
    static void dock(boolean on) {
        RemoteService service = instance;
        if (service != null) service.main.post(() -> service.island.dock(on));
    }

    static void calibrating(boolean on) {
        Island.calibrating = on;
        RemoteService service = instance;
        if (service != null) service.main.post(() -> service.island.calibrationChanged());
    }

    /** Le service d'accessibilité vient ou part : l'îlot est refait avec la bonne fenêtre. */
    static void islandContextChanged() {
        RemoteService service = instance;
        if (service == null) return;
        service.main.post(() -> {
            service.island.destroy();
            service.island = new Island(service, IslandService.instance);
            service.island.macChanged(service.macNow);
            service.island.phoneChanged();
        });
    }

    /** Le volet des notifications s'ouvre ou se ferme : l'îlot s'efface ou revient. */
    static void islandCovered(boolean covered) {
        RemoteService service = instance;
        if (service != null) service.main.post(() -> service.island.setCovered(covered));
    }

    /** L'îlot demande une action au Mac (lecture, suivant, position…). */
    private static int parseTint(String hex) {
        try { return hex.length() == 7 ? 0xFF000000 | Integer.parseInt(hex.substring(1), 16) : 0; } catch (NumberFormatException e) { return 0; }
    }

    /** L'îlot à l'écran, pour ce qui veut s'y afficher (les notifications). */
    static Island islandNow() {
        RemoteService service = instance;
        return service == null ? null : service.island;
    }

    /** Ce que le Mac demande pour une notification du téléphone (effacer, répondre). */
    private void notifMessage(String type, JSONObject m) {
        main.post(() -> {
            if (type.equals("notif_remove")) NotifCard.removeFromMac(this, m.optJSONArray("keys"));
            else NotifCard.replyFromMac(this, m.optString("key"), m.optString("text"));
        });
    }

    static void relabel() {
        RemoteService service = instance;
        if (service != null) service.main.post(service.island::relabel);
    }

    static void macCommand(String action, Double value) {
        RemoteService service = instance;
        if (service != null) service.main.post(() -> service.command(action, value));
    }

    /** Un message de l'îlot pour le Mac (file d'attente, recherche…). */
    static void sendMac(String type, JSONObject message) {
        RemoteService service = instance;
        if (service != null) service.send(type, message);
    }

    /** Une pochette de la file : servie par le Mac en https (empreinte vérifiée), `/art/<id>?k=<jeton>`. */
    static void fetchArt(String art, java.util.function.Consumer<Bitmap> done) { fetch("/art/" + art, done); }

    /** L'icône de l'app qui joue sur le Mac (Musique, Dia…). */
    static void fetchAppIcon(String bundle, java.util.function.Consumer<Bitmap> done) { fetch("/appicon/" + bundle, done); }

    private static void fetch(String route, java.util.function.Consumer<Bitmap> done) {
        RemoteService service = instance;
        if (service == null || service.images.isShutdown()) return;
        service.images.execute(() -> {
            Bitmap bitmap = null;
            try {
                SharedPreferences prefs = service.getSharedPreferences("island", MODE_PRIVATE);
                String host = prefs.getString("host", null), token = prefs.getString("token", null);
                if (host != null && token != null && !route.startsWith("/art/http")) {
                    java.net.URL url = new java.net.URL("https://" + host + ":" + Link.PAGE_PORT + route
                            + "?k=" + java.net.URLEncoder.encode(token, "UTF-8"));
                    javax.net.ssl.HttpsURLConnection c = (javax.net.ssl.HttpsURLConnection) url.openConnection();
                    c.setSSLSocketFactory(new Pin(prefs.getString("key", "")).sockets());
                    c.setHostnameVerifier((name, session) -> true);   // l'empreinte de la clé fait foi
                    c.setConnectTimeout(5000);
                    c.setReadTimeout(8000);
                    try (java.io.InputStream in = c.getInputStream()) {
                        bitmap = BitmapFactory.decodeStream(in);
                    }
                }
            } catch (Exception ignored) {
            }
            Bitmap result = bitmap;
            service.main.post(() -> done.accept(result));
        });
    }

    /** Le Mac propose un fichier : on le télécharge en arrière-plan, la pilule montre l'avancement. */
    /** Le nom que la personne a donné à son téléphone (« Galaxy S25 d'Andy »), sinon le modèle. */
    static String deviceName(Context c) {
        String n = null;
        try { n = android.provider.Settings.Global.getString(c.getContentResolver(), "device_name"); } catch (RuntimeException ignored) { }
        return n == null || n.trim().isEmpty() ? android.os.Build.MODEL : n.trim();
    }

    private void receiveFile(JSONObject offer) {
        final String id = offer.optString("id"), name = offer.optString("name", "fichier"), mime = offer.optString("mime");
        final long size = offer.optLong("size");
        main.post(() -> { island.fileCancel = () -> { FileReceiver.cancel(id); island.fileClose(); }; island.fileState(name, 0, size, Tr.t("Reçu du Mac")); });
        transfers.execute(() -> FileReceiver.receive(this, id, name, size, mime, new FileReceiver.Listener() {
            @Override public void progress(String i, String n, long bytes, long total) {
                main.post(() -> island.fileState(n, bytes, total, Tr.t("Reçu du Mac")));
                try { send("file_status", new JSONObject().put("id", i).put("state", "receiving").put("bytes", bytes)); } catch (org.json.JSONException ignored) { }
            }
            @Override public void finished(String i, String n, boolean ok, android.net.Uri uri, String m) {
                boolean stopped = !ok && FileReceiver.wasCancelled(i);
                if (!stopped) main.post(() -> island.fileDone(n, ok, Tr.t("Enregistré dans Téléchargements"), uri, m));
                try { send("file_status", new JSONObject().put("id", i).put("state", ok ? "done" : stopped ? "cancelled" : "failed")); } catch (org.json.JSONException ignored) { }
            }
        }));
    }

    private final java.util.concurrent.ExecutorService transfers = java.util.concurrent.Executors.newSingleThreadExecutor();

    /** « Partager » → Mirror : des fichiers pour le Mac (voir ShareActivity). */
    static void upload(java.util.List<android.net.Uri> uris) {
        RemoteService service = instance;
        if (service == null) return;
        service.main.post(() -> service.island.fileCancel = () -> { FileSender.cancel(); service.island.fileClose(); });
        for (android.net.Uri uri : uris) {
            service.transfers.execute(() -> FileSender.send(service, uri, new FileSender.Listener() {
                @Override public void progress(String n, long bytes, long total) {
                    service.main.post(() -> service.island.fileState(n, bytes, total, Tr.t("Envoi au Mac")));
                }
                @Override public void finished(String n, boolean ok) {
                    service.main.post(() -> service.island.fileDone(n, ok, Tr.t("Envoyé au Mac"), null, null));
                }
            }));
        }
    }

    /** Une app du téléphone a changé : l'îlot relit. */
    static void phoneChanged() {
        RemoteService service = instance;
        if (service != null) service.main.post(() -> service.island.phoneChanged());
    }

    /** Relié au Mac ? */
    static boolean demoOn;      // essai sans Mac (voir demo)

    static boolean linked() {
        RemoteService service = instance;
        return demoOn || (service != null && service.link != null);
    }

    /** Le Mac s'est mis à jour ? On le lui demande toutes les 3 minutes, sans attendre que Mirror soit ouverte. */
    private final Runnable updates = new Runnable() {
        @Override public void run() {
            android.content.SharedPreferences p = getSharedPreferences("island", MODE_PRIVATE);
            Updater.check(getApplicationContext(), p.getString("host", ""), p.getString("key", ""));
            main.postDelayed(this, 3 * 60_000);
        }
    };

    private final android.content.BroadcastReceiver louder = new android.content.BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) {
            int stream = intent.getIntExtra("android.media.EXTRA_VOLUME_STREAM_TYPE", -1);
            if (stream != android.media.AudioManager.STREAM_MUSIC || island == null) return;
            int now = intent.getIntExtra("android.media.EXTRA_VOLUME_STREAM_VALUE", -1);
            if (now == intent.getIntExtra("android.media.EXTRA_PREV_VOLUME_STREAM_VALUE", now)) return;
            island.aside(2500);
            Now shown = island.showing();
            if (now >= 0 && shown != null && !shown.mac && !shown.file) {
                int max = getSystemService(android.media.AudioManager.class).getStreamMaxVolume(stream);
                try { send("phone_volume", new JSONObject().put("value", now / (double) max)); } catch (Exception ignored) { }
            }
        }
    };

    @Override public void onCreate() {
        super.onCreate();
        instance = this;
        main.postDelayed(updates, 20_000);
        Updater.watchCrashes(this);
        island = new Island(this, IslandService.instance);
        Live.sync(this);
        mic = new MicWatch(this, main);
        main.post(() -> island.calibrationChanged());   // les réglages étaient peut-être déjà ouverts
        NotificationChannel channel = new NotificationChannel(CHANNEL, "Lecture sur le Mac", NotificationManager.IMPORTANCE_LOW);
        getSystemService(NotificationManager.class).createNotificationChannel(channel);

        session = new MediaSession(this, "Mirror");
        session.setSessionActivity(PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class),
                PendingIntent.FLAG_IMMUTABLE));
        session.setCallback(new MediaSession.Callback() {
            @Override public void onPlay() { command("play", null); }
            @Override public void onPause() { command("pause", null); }
            @Override public void onSkipToNext() { command("next", null); }
            @Override public void onSkipToPrevious() { command("previous", null); }
            @Override public void onSeekTo(long ms) { command("seek", ms / 1000.0); }
            @Override public void onStop() { stopSelf(); }
        });
        // Volume « distant » : les boutons du téléphone règlent le Mac.
        volume = new VolumeProvider(VolumeProvider.VOLUME_CONTROL_ABSOLUTE, STEPS, STEPS / 2) {
            @Override public void onSetVolumeTo(int value) { setVolume(value); }
            @Override public void onAdjustVolume(int direction) {
                if (island != null) main.post(() -> island.aside(2500));   // le panneau de volume s'affiche : l'îlot lui laisse la place
                android.media.AudioManager audio = getSystemService(android.media.AudioManager.class);
                if (direction != 0 && phoneSounding(audio)) { audio.adjustStreamVolume(android.media.AudioManager.STREAM_MUSIC, Integer.signum(direction), android.media.AudioManager.FLAG_SHOW_UI); return; }
                if (direction != 0) setVolume(getCurrentVolume() + Integer.signum(direction));
            }
        };
        session.setActive(true);
        // Les boutons de volume quand c'est le téléphone qui joue : même chose.
        IntentFilter loud = new IntentFilter("android.media.VOLUME_CHANGED_ACTION");
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(louder, loud, Context.RECEIVER_EXPORTED);
        else registerReceiver(louder, loud);
        IntentFilter screen = new IntentFilter(Intent.ACTION_SCREEN_ON);
        screen.addAction(Intent.ACTION_USER_PRESENT);
        registerReceiver(wake, screen);
        try { getSystemService(android.net.ConnectivityManager.class).registerDefaultNetworkCallback(network); } catch (RuntimeException ignored) { }
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        try {
            startForeground(1, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
        } catch (RuntimeException refused) {
            // Relancé par Android en arrière-plan, sans le droit de l'être : on s'arrête proprement,
            // le service d'accessibilité (ou l'ouverture de Mirror) nous rallumera.
            stopSelf();
            return START_NOT_STICKY;
        }
        String action = intent == null ? null : intent.getAction();
        if ("quit".equals(action)) {
            stopSelf();
            return START_NOT_STICKY;
        }
        if ("demo".equals(action)) { demo(intent); return START_NOT_STICKY; }
        if ("volumeUp".equals(action)) adjust(1);
        if ("volumeDown".equals(action)) adjust(-1);
        if (!running) {
            running = true;
            thread = new Thread(this::run, "island-link");
            thread.start();
            pinger.scheduleWithFixedDelay(() -> {
                send("ping", new JSONObject());
                main.post(() -> mic.remind());          // une reconnexion en plein vocal
            }, PING_S, PING_S, TimeUnit.SECONDS);
        }
        return START_STICKY;
    }

    /** Par la session : Android montre alors sa propre jauge, celle du Mac. */
    private void adjust(int way) {
        session.getController().adjustVolume(way, android.media.AudioManager.FLAG_SHOW_UI);
    }

    @Override public void onDestroy() {
        running = false;
        Live.stop();
        if (link != null) link.close();
        if (thread != null) thread.interrupt();
        pinger.shutdownNow();
        sender.shutdownNow();
        images.shutdownNow();
        main.removeCallbacks(lost);
        mic.stop();
        try { try { unregisterReceiver(louder); } catch (RuntimeException ignored) { }
        unregisterReceiver(wake); } catch (RuntimeException ignored) { }
        try { getSystemService(android.net.ConnectivityManager.class).unregisterNetworkCallback(network); } catch (RuntimeException ignored) { }
        macIdle = true;
        if (instance == this) instance = null;
        island.destroy();
        session.release();
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent intent) { return null; }

    // --- Liaison ---------------------------------------------------------

    private void run() {
        long delay = 1000;
        while (running) {
            SharedPreferences prefs = getSharedPreferences("island", MODE_PRIVATE);
            String host = prefs.getString("host", null), token = prefs.getString("token", null);
            if (host == null || token == null) break;
            Pin trust = new Pin(prefs.getString("key", ""));
            final boolean[] announced = new boolean[1];
            try (Link l = new Link(host, trust)) {
                link = l;
                // Appairé avant les empreintes : on retient celle de ce Mac.
                if (!prefs.contains("key")) prefs.edit().putString("key", trust.seen).apply();
                l.send(new JSONObject().put("type", "auth").put("token", token).put("name", deviceName(this)));
                while (running) {
                    JSONObject message = l.read();
                    if ("error".equals(message.optString("type")) && "unauthorized".equals(message.optString("code"))) {
                        prefs.edit().remove("token").apply();
                        running = false;
                    }
                    delay = 1000;
                    heard = SystemClock.elapsedRealtime();
                    if (!announced[0] && "state".equals(message.optString("type"))) {
                        announced[0] = true;
                        macVolume = -1;
                        main.post(() -> {
                            main.removeCallbacks(lost);
                            losing = false;
                            // Un volume réglé pendant la coupure : on le redit au Mac.
                            if (SystemClock.elapsedRealtime() - volumeSetAt < LOST_AFTER_MS) { volumeSetAt = SystemClock.elapsedRealtime(); command("volume", volumeWanted / (double) STEPS); }
                            island.forgetPhoneKey();
                            island.phoneChanged();
                        });
                    }   // à la connexion : dire au Mac ce que joue le téléphone
                    main.post(() -> receive(message));
                }
            } catch (Exception e) {
                if (!running) break;
                main.post(() -> {
                    if (losing) return;      // le compte à rebours court déjà
                    losing = true;
                    main.postDelayed(lost, macNow == null ? 0 : LOST_AFTER_MS);
                });
            }
            link = null;
            try {
                synchronized (retry) {
                    if (!retryNow) retry.wait(delay);
                    retryNow = false;
                }
            } catch (InterruptedException e) {
                break;
            }
            delay = Math.min(delay * 2, 10000);
        }
        if (getSharedPreferences("island", MODE_PRIVATE).getString("token", null) == null) main.post(this::stopSelf);
    }

    private void send(String type, JSONObject message) {
        if (sender.isShutdown()) return;
        sender.execute(() -> {
            Link l = link;
            if (l == null) return;
            try {
                l.send(message.put("type", type));
            } catch (Exception e) {
                l.close(); // la boucle de lecture se reconnecte
            }
        });
    }

    private void command(String action, Double value) {
        probe();
        try {
            JSONObject message = new JSONObject().put("id", ++commandId).put("action", action);
            if (value != null) message.put("value", (double) value);
            send("command", message);
        } catch (Exception ignored) {
        }
    }

    /** L'app du téléphone mise en pause parce que son volume est arrivé à zéro : remonter la relance. */
    private static String zeroApp;

    /**
     * Un bouton de volume, pris par le service d'accessibilité : on règle ce qu'Android aurait réglé (la musique du
     * téléphone si elle joue, sinon le Mac relié) et l'îlot montre la jauge. Faux : ce n'est pas à nous, le bouton reste au système.
     */
    static boolean volumeKey(Context context, int way) {
        Island island = islandNow();
        RemoteService service = instance;
        if (service == null || island == null || !island.canGauge()) return false;
        if (!context.getSystemService(android.os.PowerManager.class).isInteractive()
                || context.getSystemService(android.app.KeyguardManager.class).isKeyguardLocked()) return false;
        android.media.AudioManager audio = context.getSystemService(android.media.AudioManager.class);
        if (audio.getMode() != android.media.AudioManager.MODE_NORMAL) return false;
        int music = android.media.AudioManager.STREAM_MUSIC;
        // On suit ce que l'îlot montre. Pas « est-ce que du son joue ? » : Android répond oui encore un moment après une pause,
        // et les boutons partaient sur le téléphone alors que la musique était sur le Mac.
        Now shown = island.showing();
        // Le lecteur du téléphone est celui qu'on voit, même en pause : le volume reste à nous (sinon la barre d'Android reprenait la main).
        boolean here = shown != null && !shown.mac && !shown.remembered;
        if (!here && macIdle) {
            if (!audio.isMusicActive() && zeroApp == null) return false;
            here = true;
        }
        if (here) {
            phoneStep(audio, island, way);
            return true;
        }
        if (macIdle) return false;
        // Le Mac joue, mais une app du téléphone fait du son en ce moment (Insta, un jeu) : les boutons sont pour elle,
        // et rien n'est mis en pause, ni ici ni sur le Mac.
        if (phoneSounding(audio)) {
            int music2 = android.media.AudioManager.STREAM_MUSIC;
            island.gauge(tenthStep(audio, music2, way) / 10f, false);
            return true;
        }
        service.setVolume(service.volume.getCurrentVolume() + way);
        island.gauge(service.volumeWanted / (float) STEPS, service.title != null && !service.title.isEmpty());
        return true;
    }

    /** On lance la lecture de ce téléphone avec sa musique à zéro : elle jouerait sans qu'on entende rien. Elle remonte à 10 %. */
    static void makeAudible(Context context) {
        android.media.AudioManager audio = context.getSystemService(android.media.AudioManager.class);
        int music = android.media.AudioManager.STREAM_MUSIC;
        if (audio.getStreamVolume(music) > 0) return;
        zeroApp = null;
        audio.adjustStreamVolume(music, android.media.AudioManager.ADJUST_UNMUTE, 0);
        audio.setStreamVolume(music, Math.max(1, Math.round(audio.getStreamMaxVolume(music) * .1f)), 0);
    }

    /** Une app fait du son sur ce téléphone, là, maintenant (avec ou sans lecteur déclaré). Une app en pause n'y est plus. */
    private static boolean phoneSounding(android.media.AudioManager audio) {
        for (android.media.AudioPlaybackConfiguration playing : audio.getActivePlaybackConfigurations()) {
            int usage = playing.getAudioAttributes().getUsage();
            if (usage == AudioAttributes.USAGE_MEDIA || usage == AudioAttributes.USAGE_GAME) return true;
        }
        return false;
    }

    /** Une touche de volume du Mac pendant que c'est ce téléphone qu'on écoute. */
    static void volumeFromMac(Context context, int way) {
        Island island = islandNow();
        if (island != null && way != 0) phoneStep(context.getSystemService(android.media.AudioManager.class), island, way);
    }

    /** Un cran du volume de la musique du téléphone : en pause à zéro, ça repart en remontant. */
    private static void phoneStep(android.media.AudioManager audio, Island island, int way) {
            int music = android.media.AudioManager.STREAM_MUSIC;
            android.media.session.MediaController c = zeroApp == null ? PhoneWatch.phoneController() : zeroApp.isEmpty() ? null : PhoneWatch.controllerFor(zeroApp);
            int tenth = tenthStep(audio, music, way);
            int now = audio.getStreamVolume(music);
            boolean playing = c != null && c.getPlaybackState() != null && c.getPlaybackState().getState() == PlaybackState.STATE_PLAYING;
            if (now == 0 && playing) { zeroApp = c.getPackageName(); c.getTransportControls().pause(); }
            else if (now == 0 && zeroApp == null && audio.isMusicActive()) { zeroApp = ""; mediaKey(audio, android.view.KeyEvent.KEYCODE_MEDIA_PAUSE); }   // une app sans lecteur déclaré : comme un casque
            else if (now > 0 && zeroApp != null) {
                if (zeroApp.isEmpty()) mediaKey(audio, android.view.KeyEvent.KEYCODE_MEDIA_PLAY);
                else if (c != null && !playing) c.getTransportControls().play();
                zeroApp = null;
            }
            if (island.canGauge()) island.gauge(tenth / 10f, zeroApp != null);
    }

    /** Le volume du téléphone va de 10 % en 10 %, comme sur le Mac (Android n'a que 15 crans : 6,7 % chacun). Rend le nouveau dixième (0 à 10). */
    private static int tenthStep(android.media.AudioManager audio, int stream, int way) {
        int max = audio.getStreamMaxVolume(stream);
        double now = audio.getStreamVolume(stream) * 10.0 / max;
        int tenth = way > 0 ? (int) Math.floor(now + 0.01) + 1 : (int) Math.ceil(now - 0.01) - 1;
        tenth = Math.max(0, Math.min(10, tenth));
        int before = audio.getStreamVolume(stream);
        int target = (int) (way > 0 ? Math.ceil(tenth * max / 10.0) : Math.floor(tenth * max / 10.0));
        if (target == before && tenth > 0 && tenth < 10) target += way > 0 ? 1 : -1;      // jamais deux pressions pour un cran
        audio.setStreamVolume(stream, Math.max(0, Math.min(max, target)), 0);
        return tenth;
    }

    private static void mediaKey(android.media.AudioManager audio, int code) {
        audio.dispatchMediaKeyEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_DOWN, code));
        audio.dispatchMediaKeyEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_UP, code));
    }

    private void setVolume(int value) {
        int step = Math.max(0, Math.min(STEPS, value));
        volume.setCurrentVolume(step);
        volumeWanted = step;
        volumeSetAt = SystemClock.elapsedRealtime();
        command("volume", step / (double) STEPS);
        publish();
    }

    // --- Affichage -------------------------------------------------------

    private void receive(JSONObject message) {
        switch (message.optString("type")) {
            case "state": {
                // Juste après un réglage d'ici, le Mac peut encore annoncer l'ancienne valeur : on ne recule pas.
                if (!message.isNull("volume") && SystemClock.elapsedRealtime() - volumeSetAt > 1200) volume.setCurrentVolume((int) Math.round(message.optDouble("volume") * STEPS));
                // Le volume bougé sur le Mac lui-même : l'îlot du téléphone le montre aussi.
                double heardVolume = message.isNull("volume") ? -1 : message.optDouble("volume");
                if (heardVolume >= 0 && macVolume >= 0 && Math.abs(heardVolume - macVolume) > 0.004
                        && SystemClock.elapsedRealtime() - volumeSetAt > 1200 && island.canGauge()
                        && island.showing() != null && island.showing().mac)
                    island.gauge((float) heardVolume, true);
                macVolume = heardVolume;
                JSONObject media = message.optJSONObject("media");
                // Reliés au Mac = télécommande : son volume se règle même sans rien en lecture.
                hold(!message.isNull("volume"));
                island.lookChanged(message.optJSONObject("look"));
                macToIsland(media);
                if (media == null) {
                    title = "Rien en lecture";
                    artist = "";
                    artwork = null;
                    artworkId = "";
                    duration = position = 0;
                    playing = false;
                } else {
                    title = media.optString("title");
                    artist = media.optString("artist");
                    duration = (long) (media.optDouble("duration", 0) * 1000);
                    position = (long) (media.optDouble("position", 0) * 1000);
                    playing = media.optDouble("rate", 0) > 0;
                    String id = media.optString("artworkId", "");
                    if (!id.equals(artworkId)) {
                        artworkId = id;
                        artwork = null;
                        if (!id.isEmpty()) {
                            try {
                                send("artwork_get", new JSONObject().put("artworkId", id));
                            } catch (Exception ignored) {
                            }
                        }
                    }
                }
                publish();
                break;
            }
            case "handoff_to_phone":
                if ("youtube".equals(message.optString("app"))) {
                    boolean opened = openYouTube(message.optString("id"), (long) message.optDouble("position", 0));
                    try {
                        send("handoff_result", new JSONObject().put("ok", opened));
                    } catch (Exception ignored) {
                    }
                    if (!opened) android.widget.Toast.makeText(this, Tr.t("Le titre n'a pas pu être lancé ici"), android.widget.Toast.LENGTH_SHORT).show();
                    break;
                }
                PhoneHandoff.takeOver(this, message.optString("title"), message.optString("artist"),
                        (long) (message.optDouble("position", 0) * 1000), message.optBoolean("playing", true), message.optString("app"), message.optString("id"), ok -> {
                            try {
                                send("handoff_result", new JSONObject().put("ok", (boolean) ok));
                            } catch (Exception ignored) {
                            }
                            if (!ok) android.widget.Toast.makeText(this, Tr.t("Le titre n'a pas pu être lancé ici"), android.widget.Toast.LENGTH_SHORT).show();
                        });
                break;
            case "handoff_pull": island.pullToMac(); break;
            case "phone_queue": island.macQueue(message); break;
            case "phone_command": island.macAsks(message.optString("action"), message.optDouble("value", 0)); break;
            case "file_offer": receiveFile(message); break;
            case "file_cancel": FileReceiver.cancel(message.optString("id")); break;
            case "queue": island.queueMessage(message); break;
            case "agenda": island.agendaMessage(message); break;
            case "mac_notif": NotifCard.fromMac(this, message); break;
            case "notif_remove": notifMessage("notif_remove", message); break;
            case "notif_reply": notifMessage("notif_reply", message); break;
            case "search": island.searchMessage(message); break;
            case "search_text": island.searchText(message.optString("q")); break;
            case "added": island.addedMessage(message); break;
            case "artwork":
                if (artworkId.equals(message.optString("artworkId"))) {
                    byte[] data = Base64.decode(message.optString("data"), Base64.DEFAULT);
                    artwork = BitmapFactory.decodeByteArray(data, 0, data.length);
                    if (macNow != null) {
                        macNow.art = artwork;
                        macNow.tint = macNow.macTint != 0 ? macNow.macTint : Now.tintOf(artwork);
                        island.macChanged(macNow);
                    }
                    publish();
                }
                break;
            default:
                break;
        }
    }

    /**
     * Pour le développement : montre l'îlot avec un faux titre, sans Mac
     * (`am start -n app.aurare.island/.MainActivity --es demo mac|phone [--ez playing false]`).
     */
    private void demo(Intent intent) {
        // `--es filedemo <nom>` (donné à MainActivity avec le demo) : montre un fichier à moitié reçu.
        if (intent.getStringExtra("filedemo") != null) {
            final String f = intent.getStringExtra("filedemo");
            main.postDelayed(() -> island.fileState(f, 3_400_000, 8_000_000, "Reçu du Mac"), 2500);
        }
        Now now = new Now();
        now.mac = "mac".equals(intent.getStringExtra("demo"));
        now.title = "My Only Vice";
        now.artist = "Justice, The Weeknd";
        now.duration = 300000;
        now.position = 134000;
        now.playing = intent.getBooleanExtra("playing", true);
        now.favorite = now.mac ? Boolean.FALSE : null;
        now.shuffle = now.mac ? Boolean.FALSE : null;
        now.repeat = now.mac ? 0 : -1;
        int artW = intent.getStringExtra("demo").endsWith("wide") ? 213 : 120;      // « phonewide » : une miniature de vidéo
        Bitmap bitmap = Bitmap.createBitmap(artW, 120, Bitmap.Config.ARGB_8888);
        android.graphics.Canvas canvas = new android.graphics.Canvas(bitmap);
        android.graphics.Paint paint = new android.graphics.Paint();
        paint.setShader(new android.graphics.LinearGradient(0, 0, 120, 120, 0xFFFF7A59, 0xFF7A2A8A, android.graphics.Shader.TileMode.CLAMP));
        canvas.drawRect(0, 0, artW, 120, paint);
        paint.setShader(null);
        paint.setColor(0xFFFFFFFF);
        if (artW > 120) canvas.drawCircle(artW / 2f, 60, 40, paint);      // un rond : s'il est ovale à l'écran, la cover est déformée
        now.art = bitmap;
        now.tint = Now.tintOf(bitmap);
        macNow = now;
        island.macChanged(now);
        demoOn = now.mac;
        if (now.mac) {
            try {
                org.json.JSONArray items = new org.json.JSONArray();
                String[][] songs = {{"Genesis", "Justice"}, {"Starboy", "The Weeknd"}, {"D.A.N.C.E.", "Justice"}, {"Blinding Lights", "The Weeknd"},
                        {"Stress", "Justice"}, {"Take My Breath", "The Weeknd"}};
                for (int i = 0; i < songs.length; i++)
                    items.put(new JSONObject().put("key", "k" + i).put("title", songs[i][0]).put("artist", songs[i][1]).put("art", "").put("manual", i == 1));
                island.queueMessage(new JSONObject().put("app", "Musique").put("current", "now").put("canAdd", true)
                        .put("canMove", true).put("canPlay", true).put("items", items));
            } catch (Exception ignored) {
            }
        }
    }

    /** Ce que dit le Mac, pour l'îlot flottant. */
    private void macToIsland(JSONObject media) {
        if (media == null) {
            macNow = null;
            island.macChanged(null);
            return;
        }
        Now now = new Now();
        now.mac = true;
        now.title = media.optString("title");
        now.artist = media.optString("artist");
        JSONObject app = media.optJSONObject("app");
        now.app = app == null ? "" : app.optString("name");
        now.appBundle = app == null ? "" : app.optString("bundle");
        now.duration = (long) (media.optDouble("duration", 0) * 1000);
        now.position = (long) (media.optDouble("position", 0) * 1000);
        now.playing = media.optDouble("rate", 0) > 0;
        now.badge = media.isNull("badge") ? "" : media.optString("badge");
        now.coverOf = media.isNull("cover") ? "" : media.optString("cover");
        now.platform = media.isNull("platform") ? "" : media.optString("platform");
        JSONObject origin = media.optJSONObject("from");
        if (origin != null) { now.fromKind = origin.optString("kind"); now.fromName = origin.optString("name"); now.fromPath = origin.optString("path"); }
        JSONObject pages = media.optJSONObject("pages");
        if (pages != null) { now.albumPath = pages.optString("album"); now.artistPath = pages.optString("artist"); }
        now.output = media.isNull("output") ? "" : media.optString("output");
        if (media.has("favorite") && !media.isNull("favorite")) now.favorite = media.optBoolean("favorite");
        if (media.has("shuffle") && !media.isNull("shuffle")) now.shuffle = media.optBoolean("shuffle");
        String repeat = media.isNull("repeat") ? "" : media.optString("repeat");
        now.repeat = repeat.isEmpty() ? -1 : repeat.equals("one") ? 2 : repeat.equals("all") ? 1 : 0;
        String id = media.optString("artworkId", "");
        now.artId = id;
        // La même pochette qu'avant : on la garde, sans la redemander.
        if (macNow != null && macNow.artId.equals(id) && macNow.art != null) {
            now.art = macNow.art;
            now.tint = macNow.tint;
        }
        // La pochette déjà reçue pour cet identifiant (elle n'est pas redemandée) : sans ça, un nouvel objet `Now` restait sans image.
        if (now.art == null && artwork != null && !id.isEmpty() && id.equals(artworkId)) {
            now.art = artwork;
            now.tint = Now.tintOf(artwork);
        }
        now.macTint = parseTint(media.optString("tint"));
        if (now.macTint != 0) now.tint = now.macTint;       // la couleur du Mac prime sur celle qu'on recalcule
        macNow = now;
        island.macChanged(now);
    }

    private boolean openYouTube(String id, long seconds) {
        if (!id.matches("[A-Za-z0-9_-]{6,20}")) return false;
        Intent open = new Intent(Intent.ACTION_VIEW, android.net.Uri.parse("https://www.youtube.com/watch?v=" + id + "&t=" + seconds + "s")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        android.content.Context from = IslandService.instance != null ? IslandService.instance : this;
        try {
            from.startActivity(new Intent(open).setPackage("com.google.android.youtube"));
            return true;
        } catch (RuntimeException noApp) {
            try { from.startActivity(open); return true; } catch (RuntimeException ignored) { return false; }
        }
    }

    /** Prend les boutons de volume tant qu'on est relié au Mac, sinon les rend au téléphone. */
    private void hold(boolean mac) {
        if (mac != macIdle) return;
        macIdle = !mac;
        if (mac) session.setPlaybackToRemote(volume);
        else session.setPlaybackToLocal(new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA).build());
    }

    private void publish() {
        MediaMetadata.Builder metadata = new MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, duration > 0 ? duration : -1);
        if (artwork != null) metadata.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, artwork);
        session.setMetadata(metadata.build());
        // Volume du Mac à zéro : la musique est en pause, mais Android rend alors les boutons
        // de volume au téléphone et on ne pourrait plus remonter. On se dit « en chargement ».
        int state = playing ? PlaybackState.STATE_PLAYING
                : volume.getCurrentVolume() == 0 ? PlaybackState.STATE_BUFFERING : PlaybackState.STATE_PAUSED;
        session.setPlaybackState(new PlaybackState.Builder()
                .setActions(PlaybackState.ACTION_PLAY | PlaybackState.ACTION_PAUSE | PlaybackState.ACTION_PLAY_PAUSE
                        | PlaybackState.ACTION_SKIP_TO_NEXT | PlaybackState.ACTION_SKIP_TO_PREVIOUS
                        | PlaybackState.ACTION_SEEK_TO)
                .setState(state, position, playing ? 1f : 0f)
                .addCustomAction("quit", "Fermer", android.R.drawable.ic_menu_close_clear_cancel)
                .build());
        getSystemService(NotificationManager.class).notify(1, notification());
    }

    private Notification notification() {
        PendingIntent open = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE);
        PendingIntent quit = PendingIntent.getService(this, 1, new Intent(this, RemoteService.class).setAction("quit"),
                PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Builder(this, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat)
                .setContentTitle(title)
                .setContentText(artist)
                .setLargeIcon(artwork)
                .setContentIntent(open)
                .setDeleteIntent(quit)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setOnlyAlertOnce(true)
                .setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken()))
                .build();
    }
}
