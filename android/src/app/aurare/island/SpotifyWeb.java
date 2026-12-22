package app.aurare.island;

import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.util.Base64;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.*;
import java.util.function.Consumer;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Ton compte Spotify par l'API officielle (comme sur le Mac : connexion PKCE, aucun secret dans l'app).
 * Éteint tant que le compte n'est pas relié ; aucune requête sans demande de la liste (ouverture, recherche, ajout, lancement).
 */
final class SpotifyWeb {
    private SpotifyWeb() { }

    static final String PKG = "com.spotify.music";
    private static final String CLIENT = "c4c5781a299648cd8667628d1e957784", REDIRECT = "http://127.0.0.1:8888/callback";
    private static final String SCOPES = "user-read-playback-state user-modify-playback-state user-read-currently-playing";

    private static SharedPreferences prefs;
    private static String access = "", verifier = "", state = "";
    private static long expires, blockedUntil, queueAt;
    private static boolean reading;
    private static ServerSocket listener;
    /** La suite de la file (sans le titre en cours), et l'appareil qui joue. */
    static volatile List<String[]> rows = new ArrayList<>();      // clé, titre, artiste, pochette
    static volatile String device = "";
    /** Où Spotify joue vraiment (« Computer » ou « Smartphone ») : la session du téléphone dit « en lecture » même quand le son sort du Mac. */
    static volatile String deviceType = "";
    static volatile String failure = "";
    /** Ce que tu as ajouté depuis ce téléphone (adresse, heure) : la pastille reste tant que c'est dans la file. */
    private static final List<Object[]> added = new ArrayList<>();

    static void init(Context c) { if (prefs == null) prefs = c.getApplicationContext().getSharedPreferences("spotify", Context.MODE_PRIVATE); }
    static boolean connected() { return prefs != null && !prefs.getString("refresh", "").isEmpty(); }

    // --- Connexion ---------------------------------------------------------------------------------

    static void connect(Context c) {
        init(c);
        failure = "";
        byte[] raw = new byte[48];
        new SecureRandom().nextBytes(raw);
        verifier = Base64.encodeToString(raw, Base64.URL_SAFE | Base64.NO_WRAP | Base64.NO_PADDING);
        state = Long.toHexString(new SecureRandom().nextLong());
        try {
            String challenge = Base64.encodeToString(MessageDigest.getInstance("SHA-256").digest(verifier.getBytes(StandardCharsets.US_ASCII)),
                    Base64.URL_SAFE | Base64.NO_WRAP | Base64.NO_PADDING);
            if (listener != null) try { listener.close(); } catch (IOException ignored) { }
            listener = new ServerSocket(8888, 1, InetAddress.getByName("127.0.0.1"));
            final ServerSocket mine = listener;
            PhoneQueue.net.execute(() -> waitForCode(mine));
            Uri url = Uri.parse("https://accounts.spotify.com/authorize").buildUpon().appendQueryParameter("client_id", CLIENT)
                    .appendQueryParameter("response_type", "code").appendQueryParameter("redirect_uri", REDIRECT)
                    .appendQueryParameter("code_challenge_method", "S256").appendQueryParameter("code_challenge", challenge)
                    .appendQueryParameter("state", state).appendQueryParameter("scope", SCOPES).build();
            c.startActivity(new Intent(Intent.ACTION_VIEW, url).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        } catch (Exception e) {
            failure = "Connexion impossible : " + e.getMessage();
        }
    }

    /** Le compte relié sur le Mac : on le prend (sans le lui renvoyer). Vide : déconnecté. */
    static void adopt(String token) {
        if (prefs == null || token.equals(prefs.getString("refresh", ""))) return;
        if (token.isEmpty()) { disconnect(false); return; }
        prefs.edit().putString("refresh", token).apply();
        access = ""; expires = 0; queueAt = 0;
    }

    /** Dit au Mac que le compte a changé (relié, renouvelé, ou déconnecté). */
    private static void tell(String token, boolean force) {
        try {
            RemoteService.sendMac("spotify_auth", new JSONObject().put("refresh", token).put("force", force));
        } catch (Exception ignored) {
        }
    }

    /** Au branchement : si le Mac n'a pas de compte, il prendra le nôtre. */
    static void offer() { if (connected()) tell(prefs.getString("refresh", ""), false); }

    static void disconnect() { disconnect(true); }

    static void disconnect(boolean echo) {
        if (prefs != null) prefs.edit().remove("refresh").apply();
        if (echo) tell("", true);
        access = ""; expires = 0; rows = new ArrayList<>(); device = "";
    }

    private static void waitForCode(ServerSocket server) {
        try {
            server.setSoTimeout(180000);
            try (Socket s = server.accept()) {
                BufferedReader in = new BufferedReader(new InputStreamReader(s.getInputStream()));
                String line = in.readLine();
                String path = line == null ? "" : line.split(" ").length > 1 ? line.split(" ")[1] : "";
                Uri u = Uri.parse("http://127.0.0.1" + path);
                boolean good = path.startsWith("/callback") && u.getQueryParameter("code") != null && state.equals(u.getQueryParameter("state"));
                String page = "<html><head><meta charset=utf-8><meta name=viewport content='width=device-width'></head><body style=\"margin:0;height:100vh;display:flex;align-items:center;justify-content:center;background:#000;color:#fff;font:16px sans-serif;text-align:center\"><div><div style=\"width:72px;height:72px;margin:0 auto 24px;border-radius:50%;background:"
                        + (good ? "#1db954" : "#444") + ";font-size:36px;line-height:72px\">" + (good ? "✓" : "✕") + "</div><div style=\"font-size:22px;font-weight:600;margin-bottom:8px\">"
                        + (good ? "Mirror est connecté à Spotify" : "Connexion refusée") + "</div><div style=\"opacity:.6\">"
                        + (good ? "Retourne dans Mirror." : "Reviens dans Mirror et réessaie.") + "</div></div></body></html>";
                byte[] body = page.getBytes(StandardCharsets.UTF_8);
                OutputStream out = s.getOutputStream();
                out.write(("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: " + body.length + "\r\nConnection: close\r\n\r\n").getBytes(StandardCharsets.US_ASCII));
                out.write(body);
                out.flush();
                if (good) token("grant_type=authorization_code&code=" + Uri.encode(u.getQueryParameter("code")) + "&redirect_uri=" + Uri.encode(REDIRECT) + "&code_verifier=" + Uri.encode(verifier));
                else failure = "Spotify a refusé la connexion.";
            }
        } catch (Exception e) {
            failure = "Connexion abandonnée.";
        } finally {
            try { server.close(); } catch (IOException ignored) { }
        }
    }

    private static boolean token(String form) {
        try {
            HttpURLConnection web = (HttpURLConnection) new URL("https://accounts.spotify.com/api/token").openConnection();
            web.setConnectTimeout(8000);
            web.setReadTimeout(8000);
            web.setRequestMethod("POST");
            web.setDoOutput(true);
            web.setRequestProperty("Content-Type", "application/x-www-form-urlencoded");
            web.getOutputStream().write((form + "&client_id=" + CLIENT).getBytes(StandardCharsets.UTF_8));
            int status = web.getResponseCode();
            JSONObject json = new JSONObject(read(status < 400 ? web.getInputStream() : web.getErrorStream()));
            if (status == 200 && json.has("access_token")) {
                access = json.getString("access_token");
                expires = System.currentTimeMillis() + json.optLong("expires_in", 3600) * 1000 - 60000;
                if (json.has("refresh_token")) { prefs.edit().putString("refresh", json.getString("refresh_token")).apply(); tell(json.getString("refresh_token"), true); }
                return true;
            }
            if (status == 400 && "invalid_grant".equals(json.optString("error"))) disconnect();
        } catch (Exception ignored) {
        }
        return false;
    }

    private static String read(InputStream in) throws IOException {
        if (in == null) return "";
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        for (int n; (n = in.read(buffer)) > 0; ) bytes.write(buffer, 0, n);
        return bytes.toString("UTF-8");
    }

    // --- Requêtes (toujours hors du fil principal) --------------------------------------------------

    /** `null` : pas de réponse (ou trop de requêtes). Un succès sans corps rend un objet vide. */
    static JSONObject call(String method, String path, String query, JSONObject body) {
        if (!connected() || System.currentTimeMillis() < blockedUntil) return null;
        if (access.isEmpty() || System.currentTimeMillis() > expires) if (!token("grant_type=refresh_token&refresh_token=" + Uri.encode(prefs.getString("refresh", "")))) return null;
        try {
            HttpURLConnection web = (HttpURLConnection) new URL("https://api.spotify.com/v1" + path + (query.isEmpty() ? "" : "?" + query)).openConnection();
            web.setConnectTimeout(6000);
            web.setReadTimeout(6000);
            web.setRequestMethod(method);
            web.setRequestProperty("Authorization", "Bearer " + access);
            if (body != null) {
                web.setDoOutput(true);
                web.setRequestProperty("Content-Type", "application/json");
                web.getOutputStream().write(body.toString().getBytes(StandardCharsets.UTF_8));
            } else if (!method.equals("GET")) {
                web.setDoOutput(true);
                web.setFixedLengthStreamingMode(0);
            }
            int status = web.getResponseCode();
            String text = read(status < 400 ? web.getInputStream() : web.getErrorStream());
            if (status == 429) {
                boolean quota = text.contains("QUOTA_EXCEEDED");
                long wait = quota ? 3600 : Math.max(5, web.getHeaderFieldInt("Retry-After", 30));
                blockedUntil = System.currentTimeMillis() + wait * 1000;
                return null;
            }
            if (status < 200 || status >= 300) return null;
            return text.isEmpty() ? new JSONObject() : new JSONObject(text);
        } catch (Exception e) {
            return null;
        }
    }

    // --- Ce que la liste demande --------------------------------------------------------------------

    /** Relit la file et l'appareil qui joue, puis prévient (3 secondes au plus souvent : la liste ne demande rien d'autre). */
    static void refresh() {
        long now = System.currentTimeMillis();
        if (!connected() || reading || now - queueAt < 2500) return;
        reading = true;
        PhoneQueue.net.execute(() -> {
            try {
                JSONObject q = call("GET", "/me/player/queue", "", null);
                JSONObject player = call("GET", "/me/player", "", null);
                if (q != null) {
                    List<String[]> next = new ArrayList<>();
                    JSONArray all = q.optJSONArray("queue");
                    for (int i = 0; all != null && i < all.length(); i++) {
                        JSONObject t = all.optJSONObject(i);
                        if (t == null) continue;
                        JSONArray images = t.optJSONObject("album") == null ? null : t.optJSONObject("album").optJSONArray("images");
                        String cover = images == null || images.length() == 0 ? "" : images.optJSONObject(images.length() - 1).optString("url");
                        next.add(new String[]{i + ":" + t.optString("uri"), t.optString("name"), artists(t), cover, ""});
                    }
                    List<String> left = new ArrayList<>();
                    synchronized (added) {
                        for (Object[] a : added) left.add((String) a[0]);
                        Set<String> present = new HashSet<>();
                        for (String[] r : next) {
                            present.add(uri(r[0]));
                            if (left.remove(uri(r[0]))) r[4] = "1";
                        }
                        if (!next.isEmpty()) added.removeIf(a -> !present.contains((String) a[0]) && System.currentTimeMillis() - (Long) a[1] > 12000);
                    }
                    StringBuilder log = new StringBuilder();
                    for (int i = 0; i < Math.min(8, next.size()); i++) log.append(next.get(i)[1]).append(" | ");
                    android.util.Log.d("MirrorSpotify", "file lue (" + next.size() + ") : " + log);
                    rows = next;
                }
                if (player != null && player.optJSONObject("device") != null) { device = player.optJSONObject("device").optString("name"); deviceType = player.optJSONObject("device").optString("type"); }
                queueAt = System.currentTimeMillis();
            } finally {
                reading = false;
                PhoneQueue.main.post(RemoteService::phoneChanged);
            }
        });
    }

    private static String artists(JSONObject t) {
        JSONArray a = t.optJSONArray("artists");
        StringBuilder out = new StringBuilder();
        for (int i = 0; a != null && i < a.length(); i++) out.append(i > 0 ? ", " : "").append(a.optJSONObject(i).optString("name"));
        return out.toString();
    }

    static void search(String q, Consumer<JSONObject> found) {
        PhoneQueue.searches.execute(() -> {
            JSONObject r = call("GET", "/search", "q=" + Uri.encode(q) + "&type=track,album,artist,playlist&limit=10", null);
            JSONArray items = new JSONArray();
            try {
                if (r != null) {
                    JSONArray albums = items(r, "albums"), people = items(r, "artists"), tracks = items(r, "tracks"), lists = items(r, "playlists");
                    for (int i = 0; i < albums.length(); i++) {
                        JSONObject o = albums.optJSONObject(i);
                        if (o == null || "single".equals(o.optString("album_type"))) continue;
                        items.put(new JSONObject().put("key", "album:" + o.optString("uri")).put("title", o.optString("name"))
                                .put("artist", "Album · " + artists(o)).put("art", cover(o)));
                    }
                    for (int i = 0; i < Math.min(2, people.length()); i++) {
                        JSONObject o = people.optJSONObject(i);
                        if (o == null) continue;
                        items.put(new JSONObject().put("key", "album:a" + o.optString("uri")).put("title", o.optString("name"))
                                .put("artist", "Artiste").put("art", cover(o)));
                    }
                    for (int i = 0; i < Math.min(4, lists.length()); i++) {
                        JSONObject o = lists.optJSONObject(i);
                        if (o == null) continue;
                        JSONObject owner = o.optJSONObject("owner");
                        String by = owner == null ? "" : owner.optString("display_name");
                        items.put(new JSONObject().put("key", "album:" + o.optString("uri")).put("title", o.optString("name"))
                                .put("artist", "Playlist" + (by.isEmpty() ? "" : " · " + by)).put("art", cover(o)));
                    }
                    for (int i = 0; i < tracks.length(); i++) {
                        JSONObject o = tracks.optJSONObject(i);
                        if (o == null) continue;
                        items.put(new JSONObject().put("key", o.optString("uri")).put("title", o.optString("name"))
                                .put("artist", artists(o)).put("art", cover(o.optJSONObject("album") == null ? o : o.optJSONObject("album"))));
                    }
                }
                JSONObject out = new JSONObject().put("q", q).put("items", items);
                PhoneQueue.main.post(() -> found.accept(out));
            } catch (Exception ignored) {
            }
        });
    }

    private static JSONArray items(JSONObject r, String kind) {
        JSONObject o = r.optJSONObject(kind);
        JSONArray a = o == null ? null : o.optJSONArray("items");
        return a == null ? new JSONArray() : a;
    }

    private static String cover(JSONObject o) {
        JSONArray images = o.optJSONArray("images");
        return images == null || images.length() == 0 ? "" : images.optJSONObject(images.length() - 1).optString("url");
    }

    /** « album:spotify:album:x » → « spotify:album:x » ; « 3:spotify:track:x » → « spotify:track:x ». */
    static String uri(String key) {
        if (key.startsWith("album:a")) return key.substring(7);
        if (key.startsWith("album:")) return key.substring(6);
        return key.replaceFirst("^[0-9]+:", "");
    }

    /** Joue un titre, un album ou un artiste ; `album` depuis un titre : son album, à partir de lui. */
    static void play(String id, boolean album, Runnable done) {
        PhoneQueue.net.execute(() -> {
            try {
                JSONObject body = new JSONObject();
                if (album && id.startsWith("spotify:track:")) {
                    JSONObject t = call("GET", "/tracks/" + id.substring(14), "", null);
                    String context = t == null || t.optJSONObject("album") == null ? "" : t.optJSONObject("album").optString("uri");
                    if (!context.isEmpty()) body.put("context_uri", context).put("offset", new JSONObject().put("uri", id));
                    else body.put("uris", new JSONArray().put(id));
                } else if (id.startsWith("spotify:track:")) body.put("uris", new JSONArray().put(id));
                else body.put("context_uri", id);
                if (call("PUT", "/me/player/play", "", body) == null) {
                    // Aucun appareil actif (Spotify au repos) : on lance sur le téléphone, sinon sur le premier appareil vu.
                    JSONObject r = call("GET", "/me/player/devices", "", null);
                    JSONArray devices = r == null ? null : r.optJSONArray("devices");
                    String dev = "";
                    for (int i = 0; devices != null && i < devices.length(); i++) {
                        JSONObject d = devices.optJSONObject(i);
                        if (d == null) continue;
                        if (dev.isEmpty() || "Smartphone".equals(d.optString("type"))) dev = d.optString("id");
                    }
                    if (!dev.isEmpty()) call("PUT", "/me/player/play", "device_id=" + Uri.encode(dev), body);
                }
            } catch (Exception ignored) {
            }
            queueAt = 0;
            PhoneQueue.main.postDelayed(() -> { refresh(); if (done != null) done.run(); }, 900);
        });
    }

    /** Spotify Connect : la lecture passe à l'autre appareil (le Mac ou ce téléphone), même titre, même seconde. */
    static void transfer(boolean toPhone, boolean play, Consumer<Boolean> done) {
        PhoneQueue.net.execute(() -> {
            boolean ok = false;
            try {
                JSONObject r = call("GET", "/me/player/devices", "", null);
                JSONArray devices = r == null ? null : r.optJSONArray("devices");
                String id = "";
                for (int i = 0; devices != null && i < devices.length() && id.isEmpty(); i++) {
                    JSONObject d = devices.getJSONObject(i);
                    if ((toPhone ? "Smartphone" : "Computer").equals(d.optString("type"))) id = d.optString("id");
                }
                if (!id.isEmpty()) ok = call("PUT", "/me/player", "", new JSONObject().put("device_ids", new JSONArray().put(id)).put("play", play)) != null;
                if (ok) deviceType = toPhone ? "Smartphone" : "Computer";
            } catch (Exception ignored) {
            }
            final boolean result = ok;
            PhoneQueue.main.post(() -> done.accept(result));
        });
    }

    static void add(String uri) {
        synchronized (added) { added.add(new Object[]{uri, System.currentTimeMillis()}); }
        PhoneQueue.net.execute(() -> {
            android.util.Log.d("MirrorSpotify", "ajout " + uri + " -> " + (call("POST", "/me/player/queue", "uri=" + Uri.encode(uri), null) != null));
            queueAt = 0;
            PhoneQueue.main.postDelayed(SpotifyWeb::refresh, 900);
        });
    }

    /** Spotify ne joue pas un titre de sa file : on le rejoint en sautant ceux qui sont devant. */
    static void skip(int count) {
        PhoneQueue.net.execute(() -> {
            for (int i = 0; i < count; i++) {
                if (call("POST", "/me/player/next", "", null) == null) break;
                try { Thread.sleep(250); } catch (InterruptedException ignored) { }
            }
            queueAt = 0;
            PhoneQueue.main.postDelayed(SpotifyWeb::refresh, 700);
        });
    }
}
