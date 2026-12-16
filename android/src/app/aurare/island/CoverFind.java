package app.aurare.island;

import android.content.Context;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.text.Normalizer;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.Consumer;
import org.json.JSONArray;
import org.json.JSONObject;

/** La pochette d'un titre dont l'app de musique n'en donne pas (radio, mix, Flow) : cherchée chez Deezer, puis Apple. Comme ArtFetch sur le Mac. */
final class CoverFind {
    private static final ExecutorService net = Executors.newFixedThreadPool(2);
    /** « titre|artiste » → adresse trouvée ("" : rien). */
    private static final Map<String, String> found = new ConcurrentHashMap<>();

    static void find(Context ctx, String title, String artist, Consumer<Bitmap> done) {
        if (title == null || title.isEmpty()) return;
        String key = title + "|" + artist;
        net.execute(() -> {
            String address = found.get(key);
            if (address == null) {
                String q = Uri.encode(title + " " + artist);
                address = look("https://api.deezer.com/search?limit=15&q=" + q, true, title, artist);
                if (address != null && address.isEmpty())
                    address = look("https://itunes.apple.com/search?entity=song&limit=15&term=" + q, false, title, artist);
                if (address == null) return;            // pas de réseau : on redemandera
                found.put(key, address);
            }
            String url = address;
            if (!url.isEmpty()) new Handler(Looper.getMainLooper()).post(() -> PhoneWatch.webArt(ctx, url, done));
        });
    }

    /** L'adresse de la pochette, "" si aucun résultat ne colle, null si la demande a échoué. */
    private static String look(String address, boolean deezer, String title, String artist) {
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(address).openConnection();
            c.setConnectTimeout(6000);
            c.setReadTimeout(6000);
            ByteArrayOutputStream bytes = new ByteArrayOutputStream();
            try (InputStream in = c.getInputStream()) {
                byte[] buffer = new byte[8192];
                for (int n; (n = in.read(buffer)) > 0; ) bytes.write(buffer, 0, n);
            }
            JSONArray rows = new JSONObject(new String(bytes.toByteArray(), StandardCharsets.UTF_8)).optJSONArray(deezer ? "data" : "results");
            for (int i = 0; rows != null && i < rows.length(); i++) {
                JSONObject o = rows.getJSONObject(i), by = o.optJSONObject("artist"), album = o.optJSONObject("album");
                String t = deezer ? o.optString("title") : o.optString("trackName");
                String a = deezer ? (by == null ? "" : by.optString("name")) : o.optString("artistName");
                String art = deezer ? (album == null ? "" : album.optString("cover_medium")) : o.optString("artworkUrl100").replace("100x100", "250x250");
                if (same(t, title) && same(a, artist) && art.startsWith("https://")) return art;
            }
            return "";
        } catch (Exception e) {
            return null;
        } finally {
            if (c != null) c.disconnect();
        }
    }

    private static boolean same(String a, String b) {
        String x = plain(a), y = plain(b);
        return !x.isEmpty() && !y.isEmpty() && (x.contains(y) || y.contains(x));
    }

    private static String plain(String s) {
        String bare = Normalizer.normalize(s.replaceAll("[\\(\\[].*?[\\)\\]]", ""), Normalizer.Form.NFD);
        return bare.toLowerCase().replaceAll("[^\\p{L}\\p{N}]", "");
    }
}
