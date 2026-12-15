package app.aurare.island;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import android.provider.MediaStore;
import java.io.InputStream;
import java.io.OutputStream;

/**
 * Reçoit un fichier proposé par le Mac (`file_offer`, voir PROTOCOL.md) : téléchargement en https
 * (empreinte épinglée, comme les pochettes), enregistré dans Téléchargements. Tourne hors du fil principal.
 */
final class FileReceiver {
    /** Ce que le récepteur raconte (rappelé sur le fil principal par l'appelant). */
    interface Listener {
        void progress(String id, String name, long bytes, long total);
        void finished(String id, String name, boolean ok, Uri uri, String mime);
    }

    private static final java.util.Set<String> cancelled = java.util.Collections.synchronizedSet(new java.util.HashSet<>());

    /** Annuler un téléchargement en cours (le Mac ou la personne). */
    static void cancel(String id) { cancelled.add(id); }
    static boolean wasCancelled(String id) { return cancelled.remove(id); }

    static void receive(Context ctx, String id, String name, long size, String mime, Listener listener) {
        SharedPreferences prefs = ctx.getSharedPreferences("island", Context.MODE_PRIVATE);
        String host = prefs.getString("host", null), token = prefs.getString("token", null);
        boolean ok = false;
        Uri target = null;
        ContentResolver resolver = ctx.getContentResolver();
        try {
            if (host == null || token == null) throw new IllegalStateException("pas relié");
            java.net.URL url = new java.net.URL("https://" + host + ":" + Link.PAGE_PORT + "/file/" + java.net.URLEncoder.encode(id, "UTF-8")
                    + "?k=" + java.net.URLEncoder.encode(token, "UTF-8"));
            javax.net.ssl.HttpsURLConnection c = (javax.net.ssl.HttpsURLConnection) url.openConnection();
            c.setSSLSocketFactory(new Pin(prefs.getString("key", "")).sockets());
            c.setHostnameVerifier((n, s) -> true);   // l'empreinte de la clé fait foi
            c.setConnectTimeout(5000);
            c.setReadTimeout(15000);
            ContentValues values = new ContentValues();
            values.put(MediaStore.Downloads.DISPLAY_NAME, safe(name));
            values.put(MediaStore.Downloads.MIME_TYPE, mime == null || mime.isEmpty() ? "application/octet-stream" : mime);
            values.put(MediaStore.Downloads.IS_PENDING, 1);
            target = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
            if (target == null) throw new IllegalStateException("Téléchargements inaccessible");
            long done = 0, lastTick = 0;
            try (InputStream in = c.getInputStream(); OutputStream out = resolver.openOutputStream(target)) {
                byte[] buffer = new byte[64 * 1024];
                int n;
                while ((n = in.read(buffer)) > 0) {
                    if (cancelled.contains(id)) throw new java.io.IOException("annulé");
                    out.write(buffer, 0, n);
                    done += n;
                    long now = android.os.SystemClock.elapsedRealtime();
                    if (now - lastTick > 250) { lastTick = now; listener.progress(id, name, done, size); }
                }
            }
            if (size > 0 && done != size) throw new java.io.IOException("fichier incomplet");
            ContentValues finish = new ContentValues();
            finish.put(MediaStore.Downloads.IS_PENDING, 0);
            resolver.update(target, finish, null, null);
            ok = true;
        } catch (Exception e) {
            if (target != null) try { resolver.delete(target, null, null); } catch (RuntimeException ignored) { }
            ctx.getSharedPreferences("island", Context.MODE_PRIVATE).edit()
                    .putString("crash.note", "Fichier « " + name + " » : " + e).apply();
        }
        listener.finished(id, name, ok, ok ? target : null, mime);
    }

    /** Un nom sans chemin ni caractère gênant. */
    static String safe(String name) {
        String n = name == null ? "" : name.replaceAll("[\\\\/:*?\"<>|\\p{Cntrl}]", "_").trim();
        return n.isEmpty() ? "fichier" : n;
    }
}
