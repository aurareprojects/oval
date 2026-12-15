package app.aurare.island;

import android.content.Context;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.net.Uri;
import android.provider.OpenableColumns;
import java.io.InputStream;
import java.io.OutputStream;

/**
 * Envoie un fichier du téléphone au Mac (menu « Partager » → Mirror) : `POST /upload` en https,
 * empreinte épinglée, voir PROTOCOL.md. Tourne hors du fil principal.
 */
final class FileSender {
    interface Listener {
        void progress(String name, long bytes, long total);
        void finished(String name, boolean ok);
    }

    private static volatile boolean cancelled;
    static void cancel() { cancelled = true; }

    static void send(Context ctx, Uri uri, Listener listener) {
        String name = "fichier";
        long size = -1;
        try (Cursor c = ctx.getContentResolver().query(uri, null, null, null, null)) {
            if (c != null && c.moveToFirst()) {
                int n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME), z = c.getColumnIndex(OpenableColumns.SIZE);
                if (n >= 0) name = c.getString(n);
                if (z >= 0 && !c.isNull(z)) size = c.getLong(z);
            }
        } catch (RuntimeException ignored) {
        }
        boolean ok = false;
        cancelled = false;
        try {
            SharedPreferences prefs = ctx.getSharedPreferences("island", Context.MODE_PRIVATE);
            String host = prefs.getString("host", null), token = prefs.getString("token", null);
            if (host == null || token == null) throw new IllegalStateException("pas relié au Mac");
            if (size <= 0) throw new IllegalStateException("taille inconnue");
            java.net.URL url = new java.net.URL("https://" + host + ":" + Link.PAGE_PORT + "/upload?k=" + java.net.URLEncoder.encode(token, "UTF-8"));
            javax.net.ssl.HttpsURLConnection c = (javax.net.ssl.HttpsURLConnection) url.openConnection();
            c.setSSLSocketFactory(new Pin(prefs.getString("key", "")).sockets());
            c.setHostnameVerifier((n, s) -> true);   // l'empreinte de la clé fait foi
            c.setConnectTimeout(5000);
            c.setReadTimeout(20000);
            c.setRequestMethod("POST");
            c.setDoOutput(true);
            c.setFixedLengthStreamingMode(size);     // pas de copie en mémoire : les octets partent au fur et à mesure
            c.setRequestProperty("X-Name", java.net.URLEncoder.encode(name, "UTF-8").replace("+", "%20"));
            long done = 0, lastTick = 0;
            try (InputStream in = ctx.getContentResolver().openInputStream(uri); OutputStream out = c.getOutputStream()) {
                byte[] buffer = new byte[64 * 1024];
                int n;
                while (in != null && (n = in.read(buffer)) > 0) {
                    if (cancelled) throw new java.io.IOException("annulé");
                    out.write(buffer, 0, n);
                    done += n;
                    long now = android.os.SystemClock.elapsedRealtime();
                    if (now - lastTick > 250) { lastTick = now; listener.progress(name, done, size); }
                }
            }
            ok = c.getResponseCode() == 200 && done == size;
            c.disconnect();
        } catch (Exception e) {
            ctx.getSharedPreferences("island", Context.MODE_PRIVATE).edit()
                    .putString("crash.note", "Envoi de « " + name + " » : " + e).apply();
        }
        listener.finished(name, ok);
    }
}
