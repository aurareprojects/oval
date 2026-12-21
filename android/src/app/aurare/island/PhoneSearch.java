package app.aurare.island;

import android.media.session.MediaController;
import android.net.Uri;
import java.util.*;
import java.util.function.Consumer;
import org.json.JSONArray;
import org.json.JSONObject;

/** La recherche de « À suivre » sur le téléphone : catalogue public d'Apple, Deezer, albums / artistes / singles (comme `Search` sur le Mac). */
final class PhoneSearch {
    private PhoneSearch() { }

    // --- Recherche (catalogue Apple) -------------------------------------------------------------------

    static void search(String q, Consumer<JSONObject> found) {
        java.util.concurrent.CompletableFuture<JSONArray> albums = java.util.concurrent.CompletableFuture.supplyAsync(
                () -> results("search?entity=album&limit=25&term=" + Uri.encode(q)));
        java.util.concurrent.CompletableFuture<JSONArray> people = java.util.concurrent.CompletableFuture.supplyAsync(() -> artists(q, false));
        PhoneQueue.searches.execute(() -> {
            JSONArray rows = results("search?entity=song&limit=25&term=" + Uri.encode(q));
            JSONArray items = new JSONArray();
            try {
                for (int i = 0; rows != null && i < rows.length(); i++) {
                    JSONObject o = rows.getJSONObject(i);
                    items.put(new JSONObject().put("key", o.optString("trackId")).put("title", o.optString("trackName"))
                            .put("artist", o.optString("artistName")).put("art", o.optString("artworkUrl100")));
                }
                items = withAlbums(items, albums.join(), people.join(), false);
                JSONObject out = new JSONObject().put("q", q).put("items", items);
                PhoneQueue.main.post(() -> found.accept(out));
            } catch (Exception ignored) {
            }
        });
    }

    /** Une question au catalogue public d'Apple, dans le pays du téléphone. `null` : pas de réponse. */
    static JSONArray results(String query) {
        String country = Locale.getDefault().getCountry();
        return fetch("https://itunes.apple.com/" + query + "&country=" + (country.length() == 2 ? country : "US"), "results");
    }

    /** Lit une liste dans la réponse d'un catalogue public. `null` : pas de réponse. */
    static JSONArray fetch(String url, String list) {
        java.net.HttpURLConnection web = null;
        try {
            web = (java.net.HttpURLConnection) new java.net.URL(url).openConnection();
            web.setConnectTimeout(6000);
            web.setReadTimeout(6000);
            java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
            try (java.io.InputStream in = web.getInputStream()) {
                byte[] buffer = new byte[16384];
                for (int n; (n = in.read(buffer)) > 0; ) bytes.write(buffer, 0, n);
            }
            return new JSONObject(bytes.toString("UTF-8")).optJSONArray(list);
        } catch (Exception e) {
            return null;
        } finally {
            if (web != null) web.disconnect();
        }
    }


    /** Ce qu'on sait des résultats de recherche : numéro du morceau → titre, artiste, pochette, numéro de l'album. */
    static final Map<String, String[]> deezerFound = new java.util.concurrent.ConcurrentHashMap<>();

    /** Les résultats, les albums en tête (comme `Search.withAlbums` sur le Mac). */
    static JSONArray withAlbums(JSONArray songs, JSONArray albums, JSONArray people, boolean deezer) throws org.json.JSONException {
        JSONArray out = new JSONArray();
        int kept = 0;
        for (int i = 0; albums != null && i < albums.length() && kept < 8; i++) {
            JSONObject o = albums.getJSONObject(i), artist = o.optJSONObject("artist");
            // Un single n'est pas un album : Apple les range parmi les albums (« Titre - Single »), Deezer les marque `single`.
            if (deezer ? "single".equals(o.optString("record_type")) || o.optInt("nb_tracks", 2) == 1
                    : o.optString("collectionName").endsWith(" - Single") || o.optInt("trackCount", 2) == 1) continue;
            kept++;
            out.put(new JSONObject().put("key", "album:" + o.optLong(deezer ? "id" : "collectionId"))
                    .put("title", o.optString(deezer ? "title" : "collectionName"))
                    .put("artist", "Album · " + (deezer ? (artist == null ? "" : artist.optString("name")) : o.optString("artistName")))
                    .put("art", o.optString(deezer ? "cover_medium" : "artworkUrl100")));
        }
        for (int i = 0; people != null && i < people.length(); i++) out.put(people.get(i));      // les artistes : en ronds, à la suite des albums
        for (int i = 0; i < songs.length(); i++) out.put(songs.get(i));
        return out;
    }

    /**
     * Les artistes qui portent ce nom (2 chez Deezer, 1 chez Apple : le catalogue range des homonymes obscurs derrière le premier),
     * « album:a<numéro> » comme repère. Deezer donne la photo ; Apple non : on prend la pochette de son premier album.
     */
    static JSONArray artists(String q, boolean deezer) {
        JSONArray out = new JSONArray();
        try {
            JSONArray rows = deezer ? fetch("https://api.deezer.com/search/artist?limit=5&q=" + Uri.encode(q), "data")
                    : results("search?entity=musicArtist&limit=5&term=" + Uri.encode(q));
            String wanted = PhoneHandoff.plain(q);
            int max = deezer ? 2 : 1;
            for (int i = 0; rows != null && i < rows.length() && out.length() < max; i++) {
                JSONObject o = rows.getJSONObject(i);
                String name = o.optString(deezer ? "name" : "artistName"), n = PhoneHandoff.plain(name);
                if (wanted.isEmpty() || !(n.contains(wanted) || wanted.contains(n))) continue;
                long id = o.optLong(deezer ? "id" : "artistId");
                String art = deezer ? o.optString("picture_medium") : "";
                if (!deezer) {
                    JSONArray albums = results("lookup?entity=album&limit=2&id=" + id);
                    for (int k = 0; albums != null && k < albums.length(); k++) {
                        String a = albums.getJSONObject(k).optString("artworkUrl100");
                        if (!a.isEmpty()) { art = a.replace("100x100", "240x240"); break; }
                    }
                }
                out.put(new JSONObject().put("key", "album:a" + id).put("title", name).put("artist", "Artiste").put("art", art));
            }
        } catch (Exception ignored) {
        }
        return out;
    }

    /** Les playlists publiques de Deezer devant les titres (et derrière les albums), en cartes comme eux. */
    static JSONArray withPlaylists(JSONArray songs, JSONArray lists) throws org.json.JSONException {
        JSONArray out = new JSONArray();
        for (int i = 0; lists != null && i < lists.length(); i++) {
            JSONObject o = lists.getJSONObject(i);
            out.put(new JSONObject().put("key", "album:p" + o.optLong("id")).put("title", o.optString("title"))
                    .put("artist", "Playlist").put("art", o.optString("picture_medium")));
        }
        for (int i = 0; i < songs.length(); i++) out.put(songs.get(i));
        return out;
    }

    static void deezerSearch(String q, Consumer<JSONObject> found) {
        java.util.concurrent.CompletableFuture<JSONArray> albums = java.util.concurrent.CompletableFuture.supplyAsync(
                () -> fetch("https://api.deezer.com/search/album?limit=20&q=" + Uri.encode(q), "data"));
        java.util.concurrent.CompletableFuture<JSONArray> lists = java.util.concurrent.CompletableFuture.supplyAsync(
                () -> fetch("https://api.deezer.com/search/playlist?limit=5&q=" + Uri.encode(q), "data"));
        java.util.concurrent.CompletableFuture<JSONArray> people = java.util.concurrent.CompletableFuture.supplyAsync(() -> artists(q, true));
        PhoneQueue.searches.execute(() -> {
            JSONArray rows = fetch("https://api.deezer.com/search?limit=25&q=" + Uri.encode(q), "data");
            JSONArray items = new JSONArray();
            try {
                for (int i = 0; rows != null && i < rows.length(); i++) {
                    JSONObject o = rows.getJSONObject(i), artist = o.optJSONObject("artist"), album = o.optJSONObject("album");
                    String id = o.optString("id"), by = artist == null ? "" : artist.optString("name");
                    String art = album == null ? "" : album.optString("cover_medium");
                    deezerFound.put(id, new String[]{o.optString("title"), by, art, album == null ? "" : album.optString("id")});
                    items.put(new JSONObject().put("key", id).put("title", o.optString("title")).put("artist", by).put("art", art));
                }
                JSONArray cards = albums.join(), found2 = lists.join();
                items = withAlbums(withPlaylists(items, found2), cards, people.join(), true);
                JSONObject out = new JSONObject().put("q", q).put("items", items);
                PhoneQueue.main.post(() -> found.accept(out));
            } catch (Exception ignored) {
            }
        });
    }

    /**
     * Retrouve un titre de la file chez Deezer : le numéro du morceau (`"id"`) ou de son album (`"album"`).
     * Le titre exact d'abord, puis le même titre sans ses parenthèses ; toujours du même artiste.
     * Rien de tel : `null`. Mieux vaut ne rien lancer qu'une autre chanson (« Aerodynamic » ramène « Aerodynamite »).
     */
    static String deezerTrack(String title, String artist, String what) {
        JSONArray rows = fetch("https://api.deezer.com/search?limit=15&q=" + Uri.encode(title + " " + artist), "data");
        JSONObject exact = null, close = null;
        for (int i = 0; rows != null && i < rows.length() && exact == null; i++) {
            JSONObject row = rows.optJSONObject(i), by = row.optJSONObject("artist");
            String who = PhoneHandoff.plain(by == null ? "" : by.optString("name")), wanted = PhoneHandoff.plain(artist);
            if (who.isEmpty() || !(wanted.isEmpty() || wanted.contains(who) || who.contains(wanted))) continue;
            if (row.optString("title").equalsIgnoreCase(title)) exact = row;
            else if (close == null && PhoneHandoff.sameTitle(row.optString("title"), title)) close = row;
        }
        JSONObject o = exact != null ? exact : close;
        if (o != null && what.equals("album")) o = o.optJSONObject("album");
        String id = o == null ? "" : o.optString("id");
        return id.isEmpty() ? null : id;
    }
}
