package app.aurare.island;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.media.MediaDescription;
import android.media.session.MediaController;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import java.util.*;
import java.util.function.Consumer;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * « À suivre » quand c'est le téléphone qui joue : la même liste que pour le Mac (UpNext), avec les mêmes messages
 * (`queue_play`, `queue_move`, `search`…), servis ici par le lecteur du téléphone.
 *
 * - Apple Music sait tout faire : on lui envoie ses propres commandes de file (ajouter, déplacer, retirer).
 * - Deezer donne sa file et sait « joue celui-là », rien d'autre : l'ordre voulu est tenu ici (`order`), et à
 *   chaque changement de titre on envoie Deezer sur le bon.
 */
final class PhoneQueue {
    private PhoneQueue() { }

    static final String APPLE = "com.apple.android.music", DEEZER = "deezer.android.app";
    private static final String CMD = "com.apple.android.music.playback.command.";
    private static final String ARG = CMD + "ARGUMENT_PLAYBACK_QUEUE_";
    private static final String META = "com.apple.android.music.playback.metadata.";
    private static final int AFTER_CURRENT = 3, END_OF_ADDED = 10;   // où Apple insère
    private static final int BEFORE_TARGET = 0, AFTER_TARGET = 1;    // où Apple déplace
    // L'ajout (et donc la recherche, le mix, l'album) : écrit, mais Apple l'a appliqué une fois puis ignoré.
    // Éteint tant que ce n'est pas compris, pour ne pas montrer un « + » qui ne fait rien.
    private static final boolean APPLE_ADD = false;

    private static final Handler main = new Handler(Looper.getMainLooper());
    private static final java.util.concurrent.ExecutorService net = java.util.concurrent.Executors.newSingleThreadExecutor();

    // --- Se faire connaître d'Apple Music ----------------------------------------------------------
    // Apple Music ignore toute commande d'une app qu'Android lui cache. Se brancher une fois à son
    // service de lecture nous rend visibles ; on reste branché tant que son lecteur est ouvert.

    private static ServiceConnection apple;

    static void sessions(Context ctx, List<MediaController> list) {
        boolean open = false;
        for (MediaController c : list) open |= APPLE.equals(c.getPackageName());
        Context app = ctx.getApplicationContext();
        if (open && apple == null) {
            ServiceConnection link = new ServiceConnection() {
                @Override public void onServiceConnected(ComponentName name, IBinder binder) { }
                @Override public void onServiceDisconnected(ComponentName name) { }
            };
            Intent intent = new Intent("android.media.browse.MediaBrowserService")
                    .setComponent(new ComponentName(APPLE, APPLE + ".player.MediaPlaybackService"));
            try {
                if (app.bindService(intent, link, Context.BIND_AUTO_CREATE)) apple = link;
            } catch (RuntimeException ignored) {
            }
        } else if (!open && apple != null) {
            try { app.unbindService(apple); } catch (RuntimeException ignored) { }
            apple = null;
        }
    }

    // --- La liste ----------------------------------------------------------------------------------

    /** Les titres ajoutés ou remontés à la main (pastille, et « Vider »). */
    private static final Set<String> mine = new HashSet<>();

    private static String keyOf(String pkg, MediaSession.QueueItem item) {
        if (APPLE.equals(pkg)) {
            Bundle extras = item.getDescription().getExtras();
            long id = extras == null ? 0 : extras.getLong(META + "ITEM_QUEUE_ID", 0);
            if (id != 0) return "am:" + id;
        }
        return String.valueOf(item.getQueueId());
    }

    /** La file de l'app, telle qu'elle la donne : les titres après celui qui joue. */
    private static List<MediaSession.QueueItem> natural(MediaController c) {
        List<MediaSession.QueueItem> out = new ArrayList<>();
        List<MediaSession.QueueItem> queue = c.getQueue();
        if (queue == null) return out;
        PlaybackState st = c.getPlaybackState();
        long active = st == null ? -1 : st.getActiveQueueItemId();
        int from = 0;
        for (int i = 0; i < queue.size(); i++) if (queue.get(i).getQueueId() == active) { from = i + 1; break; }
        out.addAll(queue.subList(from, queue.size()));
        return out;
    }

    /** La même, dans l'ordre à montrer. */
    private static List<MediaSession.QueueItem> upcoming(MediaController c) {
        if (!DEEZER.equals(c.getPackageName()) || order == null) return natural(c);
        Map<Long, MediaSession.QueueItem> byId = new HashMap<>();
        for (MediaSession.QueueItem item : c.getQueue() == null ? Collections.<MediaSession.QueueItem>emptyList() : c.getQueue())
            byId.put(item.getQueueId(), item);
        List<MediaSession.QueueItem> out = new ArrayList<>();
        for (Long id : order) if (byId.containsKey(id)) out.add(byId.get(id));
        return out;
    }

    static JSONObject json(MediaController c, Map<String, android.graphics.Bitmap> artOut, Map<String, Uri> uriOut) {
        JSONObject out = new JSONObject();
        try {
            JSONArray items = new JSONArray();
            String pkg = c == null ? "" : String.valueOf(c.getPackageName());
            artOut.clear();
            uriOut.clear();
            if (c != null) for (MediaSession.QueueItem item : upcoming(c)) {
                MediaDescription d = item.getDescription();
                String key = keyOf(pkg, item);
                // L'identifiant de la pochette porte le titre : le numéro de file seul est réutilisé d'une file à l'autre.
                String art = "";
                if (d.getIconBitmap() != null || d.getIconUri() != null) {
                    String id = key + "|" + pkg + "|" + d.getTitle();
                    if (d.getIconBitmap() != null) artOut.put(id, d.getIconBitmap()); else uriOut.put(id, d.getIconUri());
                    art = "pq:" + id;
                }
                items.put(new JSONObject().put("key", key).put("title", String.valueOf(d.getTitle()))
                        .put("artist", d.getSubtitle() == null ? "" : String.valueOf(d.getSubtitle()))
                        .put("art", art).put("manual", mine.contains(key)));
            }
            PlaybackState st = c == null ? null : c.getPlaybackState();
            long actions = st == null ? 0 : st.getActions();
            boolean isApple = APPLE.equals(pkg), isDeezer = DEEZER.equals(pkg);
            // Deezer sait « joue celui-là » sans le déclarer.
            boolean canPlay = isDeezer || (actions & PlaybackState.ACTION_SKIP_TO_QUEUE_ITEM) != 0;
            out.put("app", pkg).put("current", "").put("items", items).put("canPlay", canPlay)
                    .put("canAdd", isApple && APPLE_ADD).put("canLaunch", isApple && APPLE_ADD)
                    .put("canMove", isApple || (isDeezer && canPlay)).put("canRemove", isApple || (isDeezer && canPlay));
        } catch (Exception ignored) {
        }
        return out;
    }

    // --- Ce que la liste demande ---------------------------------------------------------------------

    /** `found` : où rendre les résultats d'une recherche (appelé sur le fil principal). */
    static void handle(String type, JSONObject m, Consumer<JSONObject> found) {
        MediaController c = PhoneWatch.phoneController();
        if (c == null) return;
        String pkg = c.getPackageName(), key = m.optString("key");
        boolean isApple = APPLE.equals(pkg);
        try {
            switch (type) {
                case "queue_play": play(c, key); break;
                case "queue_move": move(c, key, m.optString("after")); break;
                case "queue_remove": remove(c, key); break;
                case "queue_clear":
                    for (MediaSession.QueueItem item : upcoming(c)) {
                        String k = keyOf(pkg, item);
                        if (mine.contains(k)) remove(c, k);
                    }
                    mine.clear();
                    break;
                case "search": if (isApple) search(m.optString("q"), found); break;
                case "queue_add": if (isApple) add(c, new String[]{key}, m.optBoolean("last") ? END_OF_ADDED : AFTER_CURRENT, null); break;
                case "queue_launch": if (isApple) launch(c, key, m.optString("kind")); break;
                default: break;
            }
        } catch (RuntimeException ignored) {
        }
    }

    private static MediaSession.QueueItem find(MediaController c, String key) {
        List<MediaSession.QueueItem> queue = c.getQueue();
        if (queue != null) for (MediaSession.QueueItem item : queue) if (keyOf(c.getPackageName(), item).equals(key)) return item;
        return null;
    }

    private static void play(MediaController c, String key) {
        MediaSession.QueueItem item = find(c, key);
        if (item == null) return;
        if (order != null && DEEZER.equals(c.getPackageName())) {
            order.remove(Long.valueOf(item.getQueueId()));
            expected = item.getQueueId();
        }
        mine.remove(key);
        c.getTransportControls().skipToQueueItem(item.getQueueId());
    }

    private static void move(MediaController c, String key, String after) {
        mine.add(key);
        if (APPLE.equals(c.getPackageName())) {
            if (!key.startsWith("am:")) return;
            String target = after;
            int where = AFTER_TARGET;
            if (after.isEmpty()) {                       // en premier : avant le premier des autres
                where = BEFORE_TARGET;
                List<MediaSession.QueueItem> next = natural(c);
                if (next.isEmpty() || keyOf(APPLE, next.get(0)).equals(key)) return;
                target = keyOf(APPLE, next.get(0));
            }
            if (!target.startsWith("am:")) return;
            Bundle args = new Bundle();
            args.putLong(ARG + "ID", Long.parseLong(key.substring(3)));
            args.putLong(ARG + "ID_TARGET", Long.parseLong(target.substring(3)));
            args.putInt(ARG + "MOVE_TARGET_TYPE", where);
            c.sendCommand(CMD + "MOVE_QUEUE_ITEM", args, null);
        } else if (DEEZER.equals(c.getPackageName())) {
            take(c);
            Long id = Long.valueOf(key);
            if (!order.remove(id)) return;
            int at = after.isEmpty() ? 0 : order.indexOf(Long.valueOf(after)) + 1;
            order.add(at, id);
            RemoteService.phoneChanged();
        }
    }

    private static void remove(MediaController c, String key) {
        mine.remove(key);
        if (APPLE.equals(c.getPackageName())) {
            if (!key.startsWith("am:")) return;
            Bundle args = new Bundle();
            args.putLong(ARG + "ID", Long.parseLong(key.substring(3)));
            c.sendCommand(CMD + "REMOVE_QUEUE_ITEM", args, null);
        } else if (DEEZER.equals(c.getPackageName())) {
            take(c);
            order.remove(Long.valueOf(key));
            RemoteService.phoneChanged();
        }
    }

    // --- Apple Music : ajouter, lancer -----------------------------------------------------------------

    /** Ajoute ces titres du catalogue ; ceux qui apparaissent dans la file sont notés « à la main ». `then` : une fois là. */
    private static void add(MediaController c, String[] ids, int where, Runnable then) {
        Set<String> before = new HashSet<>();
        for (MediaSession.QueueItem item : natural(c)) before.add(item.getDescription().getMediaId());
        Bundle args = new Bundle();
        args.putParcelable(ARG + "ITEM_PROVIDER", new com.apple.android.music.playback.queue.StorePlaybackQueueItemProvider(ids));
        args.putInt(ARG + "INSERTION_TYPE", where);
        c.sendCommand(CMD + "ADD_QUEUE_ITEMS", args, null);
        Set<String> wanted = new HashSet<>(Arrays.asList(ids));
        final int[] tries = {0};
        main.postDelayed(new Runnable() {
            @Override public void run() {
                boolean there = false;
                for (MediaSession.QueueItem item : natural(c)) {
                    String id = item.getDescription().getMediaId();
                    if (!wanted.contains(id) || before.contains(id)) continue;
                    there = true;
                    if (then == null) mine.add(keyOf(APPLE, item));
                }
                if (there) {
                    if (then != null) then.run();
                    RemoteService.phoneChanged();
                } else if (++tries[0] < 16) main.postDelayed(this, 500);
            }
        }, 500);
    }

    /** « Lancer l'album » : ses titres ; « Lancer le mix » : le titre puis d'autres de l'artiste. Ils passent devant, et on saute dessus. */
    private static void launch(MediaController c, String key, String kind) {
        String track = key;
        if (key.startsWith("am:")) {
            MediaSession.QueueItem item = find(c, key);
            if (item == null || item.getDescription().getMediaId() == null) return;
            track = item.getDescription().getMediaId();
        }
        final String id = track;
        net.execute(() -> {
            List<String> ids = new ArrayList<>();
            JSONArray me = results("lookup?id=" + id);
            JSONObject song = me == null ? null : me.optJSONObject(0);
            boolean album = kind.equals("album");
            if (song != null) {
                JSONArray more = results("lookup?entity=song&limit=" + (album ? 100 : 30) + "&id=" + song.optLong(album ? "collectionId" : "artistId"));
                List<JSONObject> songs = new ArrayList<>();
                for (int i = 0; more != null && i < more.length(); i++) {
                    JSONObject o = more.optJSONObject(i);
                    if ("track".equals(o.optString("wrapperType")) && "song".equals(o.optString("kind"))) songs.add(o);
                }
                if (album) songs.sort((a, b) -> a.optInt("discNumber") * 1000 + a.optInt("trackNumber") - b.optInt("discNumber") * 1000 - b.optInt("trackNumber"));
                else Collections.shuffle(songs);
                for (JSONObject o : songs) ids.add(o.optString("trackId"));
            }
            if (!album) { ids.remove(id); ids.add(0, id); }
            if (ids.isEmpty()) ids.add(id);
            main.post(() -> add(c, ids.toArray(new String[0]), AFTER_CURRENT, () -> {
                c.getTransportControls().skipToNext();
                c.getTransportControls().play();
            }));
        });
    }

    // --- Recherche (catalogue Apple) -------------------------------------------------------------------

    private static void search(String q, Consumer<JSONObject> found) {
        net.execute(() -> {
            JSONArray rows = results("search?entity=song&limit=25&term=" + Uri.encode(q));
            JSONArray items = new JSONArray();
            try {
                for (int i = 0; rows != null && i < rows.length(); i++) {
                    JSONObject o = rows.getJSONObject(i);
                    items.put(new JSONObject().put("key", o.optString("trackId")).put("title", o.optString("trackName"))
                            .put("artist", o.optString("artistName")).put("art", o.optString("artworkUrl100")));
                }
                JSONObject out = new JSONObject().put("q", q).put("items", items);
                main.post(() -> found.accept(out));
            } catch (Exception ignored) {
            }
        });
    }

    /** Une question au catalogue public d'Apple, dans le pays du téléphone. `null` : pas de réponse. */
    private static JSONArray results(String query) {
        java.net.HttpURLConnection web = null;
        try {
            String country = Locale.getDefault().getCountry();
            web = (java.net.HttpURLConnection) new java.net.URL("https://itunes.apple.com/" + query
                    + "&country=" + (country.length() == 2 ? country : "US")).openConnection();
            web.setConnectTimeout(6000);
            web.setReadTimeout(6000);
            java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
            try (java.io.InputStream in = web.getInputStream()) {
                byte[] buffer = new byte[16384];
                for (int n; (n = in.read(buffer)) > 0; ) bytes.write(buffer, 0, n);
            }
            return new JSONObject(bytes.toString("UTF-8")).optJSONArray("results");
        } catch (Exception e) {
            return null;
        } finally {
            if (web != null) web.disconnect();
        }
    }

    // --- Deezer : l'ordre tenu par Mirror ---------------------------------------------------------------

    /** Ce qui doit passer, dans l'ordre. `null` : on n'a touché à rien, Deezer fait comme il veut. */
    private static List<Long> order;
    private static final Set<Long> known = new HashSet<>();   // les titres de la file de Deezer déjà vus
    private static long lastActive = -1, expected = -1;

    /** Premier déplacement ou premier retrait : on part de la file telle qu'elle est. */
    private static void take(MediaController c) {
        if (order != null) return;
        order = new ArrayList<>();
        for (MediaSession.QueueItem item : natural(c)) order.add(item.getQueueId());
        known.clear();
        for (MediaSession.QueueItem item : c.getQueue()) known.add(item.getQueueId());
        PlaybackState st = c.getPlaybackState();
        lastActive = st == null ? -1 : st.getActiveQueueItemId();
        expected = -1;
    }

    /** À chaque nouvelle du lecteur de Deezer : s'il vient de passer au titre suivant de SA file, on l'envoie sur le nôtre. */
    static void changed(MediaController c) {
        if (order == null || !DEEZER.equals(c.getPackageName())) return;
        List<MediaSession.QueueItem> queue = c.getQueue();
        PlaybackState st = c.getPlaybackState();
        if (queue == null || queue.isEmpty() || st == null) return;
        List<Long> ids = new ArrayList<>();
        for (MediaSession.QueueItem item : queue) ids.add(item.getQueueId());
        int overlap = 0;
        for (Long id : ids) if (known.contains(id)) overlap++;
        if (overlap == 0) { order = null; mine.clear(); return; }          // une toute autre file : on lâche
        for (Long id : ids) if (known.add(id)) order.add(id);               // des titres en plus au bout (Flow)
        long active = st.getActiveQueueItemId();
        if (active == lastActive || active < 0 && !ids.contains(active)) return;
        int was = ids.indexOf(lastActive);
        lastActive = active;
        if (active == expected) { expected = -1; order.remove(Long.valueOf(active)); return; }
        boolean wentOn = was >= 0 && was + 1 < ids.size() && ids.get(was + 1) == active;
        order.retainAll(ids);
        if (wentOn && !order.isEmpty() && order.get(0) != active) {
            expected = order.remove(0);
            c.getTransportControls().skipToQueueItem(expected);
        } else order.remove(Long.valueOf(active));
    }
}
