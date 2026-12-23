package app.aurare.island;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Handler;
import android.os.Looper;
import java.util.ArrayDeque;

/**
 * Retrouver le Mac quand son adresse a changé (la box en donne une autre après une coupure ou un redémarrage).
 *
 * Le téléphone ne retient que l'adresse tapée ou scannée à l'appairage ; sans ça, la liaison est perdue en silence.
 * Le Mac s'annonce en Bonjour (`_island._tcp`) : on écoute le réseau quelques secondes, et pour chaque Mac vu on
 * essaie de se connecter avec l'empreinte retenue à l'appairage (`Pin`). Seul le Mac appairé est accepté : un autre
 * Mac, ou n'importe quel appareil, est refusé par l'empreinte. L'adresse n'est changée qu'après une connexion réussie.
 */
final class MacFinder {
    private static final long SEARCH_MS = 8000, EVERY_MS = 30000;
    private static long last;
    private static boolean busy;

    private MacFinder() {}

    /** À appeler quand le Mac ne répond plus. Ne cherche qu'une fois toutes les 30 s, et jamais sans empreinte connue. */
    static void search(Context app, SharedPreferences prefs, Runnable found) {
        final String key = prefs.getString("key", "");
        long now = android.os.SystemClock.elapsedRealtime();
        synchronized (MacFinder.class) {
            if (busy || key.isEmpty() || now - last < EVERY_MS) return;
            busy = true;
            last = now;
        }
        final NsdManager nsd = app.getSystemService(NsdManager.class);
        if (nsd == null) { done(); return; }
        final Handler main = new Handler(Looper.getMainLooper());
        final ArrayDeque<NsdServiceInfo> queue = new ArrayDeque<>();
        final boolean[] resolving = new boolean[1], over = new boolean[1];
        final NsdManager.DiscoveryListener[] listener = new NsdManager.DiscoveryListener[1];

        final Runnable stop = () -> {
            if (over[0]) return;
            over[0] = true;
            try { nsd.stopServiceDiscovery(listener[0]); } catch (RuntimeException ignored) {}
            done();
        };
        final Runnable[] next = new Runnable[1];
        next[0] = () -> {
            if (over[0] || resolving[0]) return;
            NsdServiceInfo service = queue.poll();
            if (service == null) return;
            resolving[0] = true;
            nsd.resolveService(service, new NsdManager.ResolveListener() {
                @Override public void onResolveFailed(NsdServiceInfo info, int error) {
                    main.post(() -> { resolving[0] = false; next[0].run(); });
                }
                @Override public void onServiceResolved(NsdServiceInfo info) {
                    final java.net.InetAddress address = info.getHost();
                    // La connexion (avec l'empreinte) se fait hors du fil principal.
                    new Thread(() -> {
                        String host = address == null ? null : address.getHostAddress();
                        if (host != null && host.indexOf(':') < 0 && !host.equals(prefs.getString("host", "")) && sameMac(host, key)) {
                            prefs.edit().putString("host", host).apply();
                            main.post(() -> { stop.run(); found.run(); });
                            return;
                        }
                        main.post(() -> { resolving[0] = false; next[0].run(); });
                    }, "MacFinder").start();
                }
            });
        };
        listener[0] = new NsdManager.DiscoveryListener() {
            @Override public void onDiscoveryStarted(String type) {}
            @Override public void onDiscoveryStopped(String type) {}
            @Override public void onStartDiscoveryFailed(String type, int error) { main.post(stop); }
            @Override public void onStopDiscoveryFailed(String type, int error) {}
            @Override public void onServiceLost(NsdServiceInfo info) {}
            @Override public void onServiceFound(NsdServiceInfo info) {
                main.post(() -> { queue.add(info); next[0].run(); });
            }
        };
        try {
            nsd.discoverServices("_island._tcp", NsdManager.PROTOCOL_DNS_SD, listener[0]);
            main.postDelayed(stop, SEARCH_MS);
        } catch (RuntimeException e) {
            done();
        }
    }

    private static void done() {
        synchronized (MacFinder.class) { busy = false; }
    }

    /** Ce Mac a-t-il la clé retenue à l'appairage ? La poignée de main TLS et la mise à niveau WebSocket suffisent. */
    private static boolean sameMac(String host, String key) {
        try (Link ignored = new Link(host, new Pin(key))) {
            return true;
        } catch (Exception e) {
            return false;
        }
    }
}
