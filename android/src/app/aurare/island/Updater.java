package app.aurare.island;

import android.app.Activity;
import android.content.Context;
import android.app.PendingIntent;
import android.content.Intent;
import android.content.pm.PackageInstaller;
import android.os.Build;
import java.io.*;
import java.net.URL;
import javax.net.ssl.HttpsURLConnection;

/**
 * À l'ouverture : si le Mac propose une version plus récente de l'appli, on la
 * télécharge et Android l'installe (il peut demander une confirmation).
 * Android refuse tout paquet qui n'est pas signé avec la même clé que l'appli.
 */
final class Updater {
    static final String RESULT = "app.aurare.island.INSTALL";
    private static volatile boolean busy, loud;
    private static volatile long installAt;      // quand la dernière installation a été proposée
    private static int confirmedSession = -1;

    /** Le bouton des réglages : on repart de zéro même si une vérification précédente s'est bloquée. */
    static void force(Activity activity, String host, String key) {
        busy = false;
        loud = true;   // demandé à la main : on dit ce qui se passe
        check(activity, host, key);
    }

    static void check(Context activity, String host, String key) {
        if (!Edition.full(activity)) return;      // édition Play : c'est Google Play qui met à jour
        if (busy || host.isEmpty()) return;
        // Une installation attend la réponse de la personne : relancer une vérification refermerait sa fenêtre
        // (on abandonne les sessions en cours) et en rouvrirait une autre, d'où le clignotement. On attend 3 minutes.
        if (!loud && System.currentTimeMillis() - installAt < 3 * 60_000) return;
        busy = true;
        Pin pin = new Pin(key);
        new Thread(() -> {
            try {
                String base = "https://" + host + ":" + Link.PAGE_PORT;
                long latest = Long.parseLong(text(base + "/android.version", pin).trim());
                long mine = activity.getPackageManager().getPackageInfo(activity.getPackageName(), 0).getLongVersionCode();
                note(activity, "");      // plus de ligne « Mac : 80, téléphone : 80 » : la page dit seulement « À jour »
                if (latest > mine) {
                    if (activity instanceof Activity) onMain(() -> android.widget.Toast.makeText(activity, "Installation de la version " + latest + "…", android.widget.Toast.LENGTH_LONG).show());
                    install(activity, base + "/island.apk", pin);
                } else if (loud) {
                    onMain(() -> android.widget.Toast.makeText(activity, Tr.t("Déjà à jour (") + mine + ")", android.widget.Toast.LENGTH_SHORT).show());
                }
            } catch (Exception e) {
                // Mac éteint ou pas de paquet : on réessaiera à la prochaine ouverture (et on le dit dans les réglages).
                // Pas de Mac sur ce réseau (4G, Mac éteint) : normal, on ne garde pas de message d'erreur.
                boolean away = e instanceof java.net.SocketTimeoutException || e instanceof java.net.ConnectException
                        || e instanceof java.net.UnknownHostException || e instanceof java.net.NoRouteToHostException;
                note(activity, away ? "" : "Échec de la vérification : " + e);
                if (loud) onMain(() -> android.widget.Toast.makeText(activity, Tr.t("Mise à jour impossible : ") + e.getMessage(), android.widget.Toast.LENGTH_LONG).show());
            } finally {
                busy = false;
                loud = false;
            }
        }).start();
    }

    /** Garde la trace du dernier plantage (affichée dans les réglages) : sans elle, on ne sait pas ce qui s'est passé. */
    static void watchCrashes(Context context) {
        final Context app = context.getApplicationContext();
        final Thread.UncaughtExceptionHandler previous = Thread.getDefaultUncaughtExceptionHandler();
        if (previous instanceof Crashes) return;
        Thread.setDefaultUncaughtExceptionHandler(new Crashes(app, previous));
    }

    private static final class Crashes implements Thread.UncaughtExceptionHandler {
        private final Context app;
        private final Thread.UncaughtExceptionHandler previous;
        Crashes(Context app, Thread.UncaughtExceptionHandler previous) { this.app = app; this.previous = previous; }
        @Override public void uncaughtException(Thread thread, Throwable error) {
            try {
                StringBuilder text = new StringBuilder("Plantage : " + error);
                StackTraceElement[] trace = error.getStackTrace();
                for (int i = 0; i < Math.min(trace.length, 4); i++) text.append(" ← ").append(trace[i].getClassName().replace("app.aurare.island.", "")).append('.').append(trace[i].getMethodName()).append(':').append(trace[i].getLineNumber());
                app.getSharedPreferences("island", Context.MODE_PRIVATE).edit().putString("crash.note", text.toString()).commit();
            } catch (RuntimeException ignored) {
            }
            if (previous != null) previous.uncaughtException(thread, error);
        }
    }

    /** Garde la dernière nouvelle, affichée dans les réglages : sans elle, un échec est invisible. */
    static void note(Context context, String text) {
        context.getSharedPreferences("island", Context.MODE_PRIVATE).edit().putString("update.note", text).apply();
    }

    private static InputStream open(String url, Pin pin) throws IOException {
        HttpsURLConnection connection = (HttpsURLConnection) new URL(url).openConnection();
        // L'empreinte dit quel Mac c'est, mieux que son nom : voir Pin.
        connection.setSSLSocketFactory(pin.sockets());
        connection.setHostnameVerifier((name, session) -> true);
        connection.setConnectTimeout(5000);
        connection.setReadTimeout(15000);
        if (connection.getResponseCode() != 200) throw new IOException("introuvable");
        return connection.getInputStream();
    }

    private static String text(String url, Pin pin) throws IOException {
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(open(url, pin)))) {
            return reader.readLine();
        }
    }

    private static void onMain(Runnable work) {
        new android.os.Handler(android.os.Looper.getMainLooper()).post(work);
    }

    private static void install(Context activity, String url, Pin pin) throws IOException {
        PackageInstaller installer = activity.getPackageManager().getPackageInstaller();
        PackageInstaller.SessionParams params = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
        params.setAppPackageName(activity.getPackageName());
        if (Build.VERSION.SDK_INT >= 31) params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED);
        // Les sessions d'installation jamais terminées s'accumulent (Android en refuse plus de ~50 : « Too many active sessions ») : on les ferme.
        for (PackageInstaller.SessionInfo old : installer.getMySessions()) {
            try { installer.abandonSession(old.getSessionId()); } catch (RuntimeException ignored) { }
        }
        int id = installer.createSession(params);
        installAt = System.currentTimeMillis();
        try (PackageInstaller.Session session = installer.openSession(id)) {
            try (InputStream in = open(url, pin); OutputStream out = session.openWrite("island", 0, -1)) {
                byte[] buffer = new byte[65536];
                for (int n; (n = in.read(buffer)) > 0; ) out.write(buffer, 0, n);
                session.fsync(out);
            }
            // Ouverte : la réponse va à l'écran (qui montre la confirmation s'il en faut une). En fond : au récepteur.
            int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_MUTABLE;
            PendingIntent result = activity instanceof Activity
                    ? PendingIntent.getActivity(activity, 2, new Intent(activity, MainActivity.class).setAction(RESULT), flags)
                    : PendingIntent.getBroadcast(activity, 3, new Intent(activity, SystemReceiver.class).setAction(RESULT), flags);
            session.commit(result.getIntentSender());
        }
    }

    /** Android demande une confirmation : on l'affiche. */
    static boolean handle(Activity activity, Intent intent) {
        if (!RESULT.equals(intent.getAction())) return false;
        int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -1);
        note(activity, "Installation : état " + status + " " + intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE));
        if (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -1) == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            Intent confirm = intent.getParcelableExtra(Intent.EXTRA_INTENT);
            int session = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1);
            // Une seule fenêtre par session, même si Android renvoie plusieurs fois la même demande.
            if (confirm != null && session != confirmedSession) {
                confirmedSession = session;
                installAt = System.currentTimeMillis();
                activity.startActivity(confirm);
            }
        }
        return true;
    }
}
