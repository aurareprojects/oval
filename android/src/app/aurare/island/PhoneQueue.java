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
 * - Deezer donne sa file et sait « joue celui-là » (dans sa file, ou par son adresse deezer.com), rien d'autre :
 *   l'ordre voulu est tenu ici (`order`), titres ajoutés compris, et à chaque changement de titre on envoie
 *   Deezer sur le bon.
 */
final class PhoneQueue {
    private PhoneQueue() { }

    static final String APPLE = "com.apple.android.music", DEEZER = "deezer.android.app";
    private static final String CMD = "com.apple.android.music.playback.command.";
    private static final String ARG = CMD + "ARGUMENT_PLAYBACK_QUEUE_";
    private static final String META = "com.apple.android.music.playback.metadata.";
    static final int AFTER_CURRENT = 3, END_OF_ADDED = 10;   // où Apple insère
    private static final int BEFORE_TARGET = 0, AFTER_TARGET = 1;    // où Apple déplace

    private static final Handler main = new Handler(Looper.getMainLooper());
    static final java.util.concurrent.ExecutorService net = java.util.concurrent.Executors.newSingleThreadExecutor();
    /** La recherche a son fil : elle n'attend pas derrière un morceau qu'on est en train de retrouver pour le lancer. */
    private static final java.util.concurrent.ExecutorService searches = java.util.concurrent.Executors.newSingleThreadExecutor();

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
    static List<MediaSession.QueueItem> natural(MediaController c) {
        List<MediaSession.QueueItem> out = new ArrayList<>();
        List<MediaSession.QueueItem> queue = c.getQueue();
        if (queue == null) return out;
        PlaybackState st = c.getPlaybackState();
        long active = st == null ? -1 : st.getActiveQueueItemId();
        List<String> titles = new ArrayList<>();
        int at = -1;
        for (MediaSession.QueueItem item : queue) {
            if (at < 0 && item.getQueueId() == active) at = titles.size();
            titles.add(String.valueOf(item.getDescription().getTitle()));
        }
        android.media.MediaMetadata meta = c.getMetadata();
        int from = QueueStart.of(titles, at, meta == null ? null : meta.getString(android.media.MediaMetadata.METADATA_KEY_TITLE));
        out.addAll(queue.subList(from, queue.size()));
        return out;
    }

    /** Une ligne de la liste. */
    private static final class Row {
        String key, title, artist;
        android.graphics.Bitmap icon;
        Uri iconUri;
        Long qid;        // son numéro dans la file de l'app ; null : la file de l'app ne le contient pas
        String track;    // Deezer : le numéro du morceau chez Deezer, quand on le connaît
    }

    private static Row row(String pkg, MediaSession.QueueItem item) {
        MediaDescription d = item.getDescription();
        Row r = new Row();
        r.key = keyOf(pkg, item);
        r.title = String.valueOf(d.getTitle());
        r.artist = d.getSubtitle() == null ? "" : String.valueOf(d.getSubtitle());
        r.icon = d.getIconBitmap();
        r.iconUri = d.getIconUri();
        r.qid = item.getQueueId();
        return r;
    }

    /** La même, dans l'ordre à montrer. */
    private static List<Row> upcoming(MediaController c) {
        if (DEEZER.equals(c.getPackageName()) && order != null) return new ArrayList<>(order);
        List<Row> out = new ArrayList<>();
        for (MediaSession.QueueItem item : natural(c)) out.add(row(c.getPackageName(), item));
        return out;
    }

    static JSONObject json(MediaController c, Map<String, android.graphics.Bitmap> artOut, Map<String, Uri> uriOut) {
        JSONObject out = new JSONObject();
        try {
            JSONArray items = new JSONArray();
            String pkg = c == null ? "" : String.valueOf(c.getPackageName());
            artOut.clear();
            uriOut.clear();
            if (c != null) for (Row r : upcoming(c)) {
                // L'identifiant de la pochette porte le titre : le numéro de file seul est réutilisé d'une file à l'autre.
                String art = "";
                if (r.icon != null || r.iconUri != null) {
                    String id = r.key + "|" + pkg + "|" + r.title;
                    if (r.icon != null) artOut.put(id, r.icon); else uriOut.put(id, r.iconUri);
                    art = "pq:" + id;
                }
                items.put(new JSONObject().put("key", r.key).put("title", r.title).put("artist", r.artist)
                        .put("art", art).put("manual", mine.contains(r.key)));
            }
            PlaybackState st = c == null ? null : c.getPlaybackState();
            long actions = st == null ? 0 : st.getActions();
            boolean isApple = APPLE.equals(pkg), isDeezer = DEEZER.equals(pkg);
            // Deezer sait « joue celui-là » sans le déclarer.
            boolean canPlay = isDeezer || (actions & PlaybackState.ACTION_SKIP_TO_QUEUE_ITEM) != 0;
            out.put("app", pkg).put("current", "").put("items", items).put("canPlay", canPlay)
                    .put("canAdd", isApple || isDeezer).put("canLaunch", isApple || isDeezer)
                    .put("canMove", isApple || (isDeezer && canPlay)).put("canRemove", isApple || (isDeezer && canPlay));
        } catch (Exception ignored) {
        }
        return out;
    }

    // --- Ce que la liste demande ---------------------------------------------------------------------

    /** `found` : où rendre les résultats d'une recherche (appelé sur le fil principal). */
    static void handle(String type, JSONObject m, Consumer<JSONObject> found) { handle(type, m, found, ""); }

    /** `app` : l'app visée. Le Mac vise celle qu'il montre, pas celle qui a joué en dernier sur le téléphone ; vide : le lecteur en cours. */
    static void handle(String type, JSONObject m, Consumer<JSONObject> found, String app) {
        MediaController c = app.isEmpty() ? PhoneWatch.phoneController() : PhoneWatch.controllerFor(app);
        if (c == null) return;
        String pkg = c.getPackageName(), key = m.optString("key");
        boolean isApple = APPLE.equals(pkg);
        try {
            switch (type) {
                case "queue_play": play(c, key); break;
                case "queue_move": move(c, key, m.optString("after")); break;
                case "queue_remove": remove(c, key); break;
                case "queue_clear":
                    // D'abord les titres ajoutés ; s'il n'y en a plus, toute la suite (comme sur le Mac).
                    List<Row> next = upcoming(c);
                    boolean any = false;
                    for (Row r : next) any |= mine.contains(r.key);
                    for (int i = next.size() - 1; i >= 0; i--) if (!any || mine.contains(next.get(i).key)) remove(c, next.get(i).key);
                    mine.clear();
                    break;
                case "search":
                    if (isApple) search(m.optString("q"), found);
                    else if (DEEZER.equals(pkg)) deezerSearch(m.optString("q"), found);
                    break;
                case "queue_add":
                    if (key.startsWith("album:")) break;
                    if (isApple) add(c, new String[]{key}, m.optBoolean("last") ? END_OF_ADDED : AFTER_CURRENT, null);
                    else if (DEEZER.equals(pkg)) deezerAdd(c, key, m.optBoolean("last"));
                    break;
                case "queue_launch":
                    if (isApple) launch(c, key, m.optString("kind"));
                    else if (DEEZER.equals(pkg)) deezerLaunch(c, key, m.optString("kind"));
                    break;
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
        mine.remove(key);
        if (order != null && DEEZER.equals(c.getPackageName())) {
            Row r = orderRow(key);
            if (r != null) {
                order.remove(r);
                playRow(c, r);
                RemoteService.phoneChanged();
                return;
            }
        }
        MediaSession.QueueItem item = find(c, key);
        if (item == null) return;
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
            Row r = orderRow(key);
            if (r == null) return;
            order.remove(r);
            Row previous = orderRow(after);
            order.add(previous == null ? 0 : order.indexOf(previous) + 1, r);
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
            order.remove(orderRow(key));
            RemoteService.phoneChanged();
        }
    }

    // --- Apple Music : ajouter, lancer -----------------------------------------------------------------

    /** Ajoute ces titres du catalogue ; ceux qui apparaissent dans la file sont notés « à la main ». `then` : une fois là. */
    static void add(MediaController c, String[] ids, int where, Runnable then) {
        Set<String> before = new HashSet<>();
        for (MediaSession.QueueItem item : natural(c)) before.add(keyOf(APPLE, item));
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
                    if (!wanted.contains(id) || before.contains(keyOf(APPLE, item))) continue;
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
        if (key.startsWith("album:a")) {
            // Un artiste : sa station, ses titres les plus connus dans le désordre (Apple ne laisse pas lancer la sienne).
            net.execute(() -> {
                JSONArray more = results("lookup?entity=song&limit=60&id=" + key.substring(7));
                List<String> ids = new ArrayList<>();
                for (int i = 0; more != null && i < more.length(); i++) {
                    JSONObject o = more.optJSONObject(i);
                    if ("track".equals(o.optString("wrapperType")) && "song".equals(o.optString("kind"))) ids.add(o.optString("trackId"));
                }
                if (ids.isEmpty()) return;
                Collections.shuffle(ids);
                List<String> pick = ids.subList(0, Math.min(30, ids.size()));
                main.post(() -> add(c, pick.toArray(new String[0]), AFTER_CURRENT, () -> {
                    c.getTransportControls().skipToNext();
                    c.getTransportControls().play();
                }));
            });
            return;
        }
        if (key.startsWith("album:")) {
            net.execute(() -> {
                JSONArray more = results("lookup?entity=song&limit=100&id=" + key.substring(6));
                List<JSONObject> songs = new ArrayList<>();
                for (int i = 0; more != null && i < more.length(); i++) {
                    JSONObject o = more.optJSONObject(i);
                    if ("track".equals(o.optString("wrapperType")) && "song".equals(o.optString("kind"))) songs.add(o);
                }
                songs.sort((a, b) -> a.optInt("discNumber") * 1000 + a.optInt("trackNumber") - b.optInt("discNumber") * 1000 - b.optInt("trackNumber"));
                List<String> ids = new ArrayList<>();
                for (JSONObject o : songs) ids.add(o.optString("trackId"));
                if (ids.isEmpty()) return;
                // Un single : rien ne suivrait, « suivant » ne ferait rien. D'autres titres de l'artiste derrière, comme pour un titre seul.
                if (ids.size() == 1) {
                    JSONObject only = songs.get(0);
                    JSONArray byArtist = results("lookup?entity=song&limit=30&id=" + only.optLong("artistId"));
                    List<String> extra = new ArrayList<>();
                    for (int i = 0; byArtist != null && i < byArtist.length(); i++) {
                        JSONObject o = byArtist.optJSONObject(i);
                        if (!"track".equals(o.optString("wrapperType")) || !"song".equals(o.optString("kind"))) continue;
                        if (!ids.contains(o.optString("trackId")) && !PhoneHandoff.sameTitle(o.optString("trackName"), only.optString("trackName"))) extra.add(o.optString("trackId"));
                    }
                    Collections.shuffle(extra);
                    ids.addAll(extra.subList(0, Math.min(20, extra.size())));
                }
                main.post(() -> add(c, ids.toArray(new String[0]), AFTER_CURRENT, () -> {
                    c.getTransportControls().skipToNext();
                    c.getTransportControls().play();
                }));
            });
            return;
        }
        String track = key, title = null, artist = "";
        if (key.startsWith("am:")) {
            MediaSession.QueueItem item = find(c, key);
            if (item == null) return;
            track = item.getDescription().getMediaId();
            title = String.valueOf(item.getDescription().getTitle());
            artist = String.valueOf(item.getDescription().getSubtitle());
        }
        final String given = track, name = title, by = artist;
        net.execute(() -> {
            List<String> ids = new ArrayList<>();
            String found = given;
            JSONArray me = found == null ? null : results("lookup?id=" + found);
            JSONObject song = me == null ? null : me.optJSONObject(0);
            // Un titre de la bibliothèque n'a pas toujours son numéro du catalogue : on le retrouve par son nom.
            if (song == null && name != null) {
                found = PhoneHandoff.handoffTrack(name, by, false);
                me = found == null ? null : results("lookup?id=" + found);
                song = me == null ? null : me.optJSONObject(0);
            }
            final String id = found;
            if (id == null) return;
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
            else {
                List<String> from = AlbumStart.from(ids, id);
                // Un single, ou le dernier titre de l'album : rien ne suivrait. D'autres titres de l'artiste derrière, comme sur le Mac.
                JSONArray more = from.size() == 1 && song != null ? results("lookup?entity=song&limit=30&id=" + song.optLong("artistId")) : null;
                List<String> extra = new ArrayList<>();
                for (int i = 0; more != null && i < more.length(); i++) {
                    JSONObject o = more.optJSONObject(i);
                    if (!"track".equals(o.optString("wrapperType")) || !"song".equals(o.optString("kind"))) continue;
                    if (!ids.contains(o.optString("trackId")) && !PhoneHandoff.sameTitle(o.optString("trackName"), song.optString("trackName"))) extra.add(o.optString("trackId"));
                }
                Collections.shuffle(extra);
                from.addAll(extra.subList(0, Math.min(20, extra.size())));
                ids = from;
            }
            if (ids.isEmpty()) ids.add(id);
            final String[] all = ids.toArray(new String[0]);
            main.post(() -> add(c, all, AFTER_CURRENT, () -> {
                c.getTransportControls().skipToNext();
                c.getTransportControls().play();
            }));
        });
    }

    // --- Recherche (catalogue Apple) -------------------------------------------------------------------

    private static void search(String q, Consumer<JSONObject> found) {
        java.util.concurrent.CompletableFuture<JSONArray> albums = java.util.concurrent.CompletableFuture.supplyAsync(
                () -> results("search?entity=album&limit=25&term=" + Uri.encode(q)));
        java.util.concurrent.CompletableFuture<JSONArray> people = java.util.concurrent.CompletableFuture.supplyAsync(() -> artists(q, false));
        searches.execute(() -> {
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
                main.post(() -> found.accept(out));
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

    // --- Deezer : l'ordre tenu par Mirror ---------------------------------------------------------------

    /** Ce qui doit passer, dans l'ordre. `null` : on n'a touché à rien, Deezer fait comme il veut. */
    private static List<Row> order;
    private static List<Long> lastIds = new ArrayList<>();   // la file de Deezer, à la dernière nouvelle
    private static long lastActive = -1, expected = -1;
    private static String loading;      // le morceau qu'on vient de faire lancer par son adresse, pas encore arrivé
    private static long loadingSince;
    private static int added;

    private static Row orderRow(String key) {
        if (order != null) for (Row r : order) if (r.key.equals(key)) return r;
        return null;
    }

    private static List<Long> idsOf(MediaController c) {
        List<Long> ids = new ArrayList<>();
        List<MediaSession.QueueItem> queue = c.getQueue();
        if (queue != null) for (MediaSession.QueueItem item : queue) ids.add(item.getQueueId());
        return ids;
    }

    /** Premier déplacement, retrait ou ajout : on part de la file telle qu'elle est. */
    private static void take(MediaController c) {
        if (order != null) return;
        order = upcoming(c);
        lastIds = idsOf(c);
        PlaybackState st = c.getPlaybackState();
        lastActive = st == null ? -1 : st.getActiveQueueItemId();
        expected = -1;
        loading = null;
    }

    static void release() {
        order = null;
        loading = null;
        expected = -1;
        mine.clear();
    }

    /** Fait jouer cette ligne : dans la file de Deezer si elle y est, sinon par l'adresse du morceau. */
    private static void playRow(MediaController c, Row r) {
        if (r.qid != null && idsOf(c).contains(r.qid)) {
            expected = r.qid;
            c.getTransportControls().skipToQueueItem(r.qid);
            return;
        }
        // Lancer un morceau par son adresse remplace la file de Deezer : les lignes qui restent ne se
        // retrouveront plus que par leur morceau.
        if (order != null) for (Row other : order) other.qid = null;
        loading = r.track == null ? "?" : r.track;
        loadingSince = System.currentTimeMillis();
        net.execute(() -> {
            String track = r.track != null ? r.track : deezerTrack(r.title, r.artist, "id");
            main.post(() -> {
                if (track == null) { loading = null; return; }
                loading = track;
                loadingSince = System.currentTimeMillis();
                c.getTransportControls().playFromUri(Uri.parse("https://www.deezer.com/track/" + track), null);
            });
        });
    }

    /**
     * « Suivant » sur Deezer alors que sa file n'a plus rien derrière le titre qui joue (un single, un titre lancé par son adresse)
     * mais que des titres à nous attendent : Deezer ne bougerait pas et ne préviendrait personne, on lance notre titre nous-mêmes.
     * Vrai si c'est fait.
     */
    static boolean next(MediaController c) {
        if (order == null || order.isEmpty() || loading != null || !DEEZER.equals(c.getPackageName())) return false;
        List<Long> ids = idsOf(c);
        PlaybackState st = c.getPlaybackState();
        int at = ids.indexOf(st == null ? -1L : st.getActiveQueueItemId());
        if (at >= 0 && at + 1 < ids.size()) return false;         // Deezer a un titre derrière : changed() fera le reste
        Row row = order.remove(0);
        mine.remove(row.key);
        playRow(c, row);
        RemoteService.phoneChanged();
        return true;
    }

    /** À chaque nouvelle du lecteur de Deezer : s'il vient de passer tout seul au titre suivant, on l'envoie sur le nôtre. */
    static void changed(MediaController c) {
        if (order == null || !DEEZER.equals(c.getPackageName())) return;
        PlaybackState st = c.getPlaybackState();
        if (st == null) return;
        List<Long> ids = idsOf(c);
        long active = st.getActiveQueueItemId();
        if (loading != null) {                                  // on attend le morceau demandé par son adresse
            android.media.MediaMetadata meta = c.getMetadata();
            String now = meta == null ? null : meta.getString(android.media.MediaMetadata.METADATA_KEY_MEDIA_ID);
            if (("0." + loading).equals(now) && ids.contains(active)) {
                loading = null;
                lastActive = active;
                lastIds = ids;
                if (order.isEmpty()) release();
            } else if (System.currentTimeMillis() - loadingSince > 15_000) release();
            return;
        }
        if (ids.isEmpty()) return;
        if (active == lastActive) {
            // Des titres en plus au bout de la même file (Flow) : ils suivent les nôtres.
            if (!lastIds.isEmpty() && ids.size() > lastIds.size() && ids.subList(0, lastIds.size()).equals(lastIds)) {
                for (MediaSession.QueueItem item : c.getQueue().subList(lastIds.size(), ids.size())) order.add(row(DEEZER, item));
                lastIds = ids;
            }
            return;
        }
        int was = lastIds.indexOf(lastActive);
        boolean wentOn = was >= 0 && was + 1 < lastIds.size() && lastIds.get(was + 1) == active;
        boolean sameQueue = !Collections.disjoint(ids, lastIds);
        boolean asked = active == expected;
        lastActive = active;
        lastIds = ids;
        if (asked) { expected = -1; if (order.isEmpty()) release(); return; }
        if (!sameQueue) { release(); return; }                  // une autre file, choisie dans Deezer : on lâche
        if (order.isEmpty()) { release(); return; }
        Row next = order.get(0);
        if (wentOn && !Long.valueOf(active).equals(next.qid)) {
            order.remove(0);
            mine.remove(next.key);
            playRow(c, next);
        } else order.removeIf(r -> Long.valueOf(active).equals(r.qid));
    }

    // --- Deezer : chercher, ajouter, lancer --------------------------------------------------------------

    private static void deezerAdd(MediaController c, String track, boolean last) {
        take(c);
        Row r = new Row();
        r.key = "x:" + (++added);
        r.track = track;
        String[] info = deezerFound.get(track);
        r.title = info == null ? "" : info[0];
        r.artist = info == null ? "" : info[1];
        r.iconUri = info == null || info[2].isEmpty() ? null : Uri.parse(info[2]);
        int at = 0;
        if (last) while (at < order.size() && mine.contains(order.get(at).key)) at++;
        order.add(at, r);
        mine.add(r.key);
        RemoteService.phoneChanged();
    }

    /** « Lancer l'album » ouvre l'album ; « Lancer le mix » lance le morceau, et Deezer compose la suite. */
    private static void deezerLaunch(MediaController c, String key, String kind) {
        if (key.startsWith("album:a")) {
            // Un artiste : sa station = le mix de son titre le plus écouté (Deezer compose la suite).
            release();
            final String artistId = key.substring(7);
            net.execute(() -> {
                JSONArray top = fetch("https://api.deezer.com/artist/" + artistId + "/top?limit=1", "data");
                String track = top == null || top.length() == 0 ? null : String.valueOf(top.optJSONObject(0).optLong("id"));
                if (track == null) return;
                Uri uri = Uri.parse("https://www.deezer.com/track/" + track);
                main.post(() -> c.getTransportControls().playFromUri(uri, null));
            });
            return;
        }
        if (key.startsWith("album:")) {
            release();
            boolean list = key.startsWith("album:p");
            if (list) {
                c.getTransportControls().playFromUri(Uri.parse("https://www.deezer.com/playlist/" + key.substring(7) + "?autoplay=true"), null);
                return;
            }
            final String albumId = key.substring(6);
            net.execute(() -> {
                // Un single : l'album n'a qu'un titre et rien ne suivrait. On lance le mix du titre, comme un clic sur « mix ».
                String only = deezerSingle(albumId);
                Uri uri = Uri.parse(only != null ? "https://www.deezer.com/track/" + only : "https://www.deezer.com/album/" + albumId + "?autoplay=true");
                main.post(() -> c.getTransportControls().playFromUri(uri, null));
            });
            return;
        }
        Row r = orderRow(key);
        if (r == null) { MediaSession.QueueItem item = find(c, key); if (item != null) r = row(DEEZER, item); }
        final Row from = r;
        final boolean album = kind.equals("album");
        release();
        net.execute(() -> {
            String id;
            if (from == null) {
                String[] info = deezerFound.get(key);
                id = album ? (info == null ? null : info[3]) : key;
            } else if (album) id = deezerTrack(from.title, from.artist, "album");
            else id = from.track != null ? from.track : deezerTrack(from.title, from.artist, "id");
            if (id == null || id.isEmpty()) return;
            String only = album ? deezerSingle(id) : null;       // un single : son mix, pas un album d'un titre
            Uri uri = Uri.parse(album && only == null ? "https://www.deezer.com/album/" + id + "?autoplay=true" : "https://www.deezer.com/track/" + (only != null ? only : id));
            String[] info = deezerFound.get(key);
            String wanted = !album || only != null ? null : from != null ? from.title : info == null ? null : info[0];
            main.post(() -> {
                List<Long> before = idsOf(c);
                int mine = ++launches;
                c.getTransportControls().playFromUri(uri, null);
                if (wanted != null) startAt(c, mine, before, wanted, 0);
            });
        });
    }

    private static int launches;

    /** Le numéro du titre d'un album qui n'en a qu'un (un single), ou `null`. */
    private static String deezerSingle(String albumId) {
        JSONArray list = fetch("https://api.deezer.com/album/" + albumId + "/tracks?limit=2", "data");
        return list != null && list.length() == 1 ? list.optJSONObject(0).optString("id", null) : null;
    }

    /** Deezer ouvre un album à sa première piste : dès que sa file est arrivée, on saute sur le titre demandé. */
    private static void startAt(MediaController c, int mine, List<Long> before, String title, int tries) {
        main.postDelayed(() -> {
            if (mine != launches || order != null) return;          // autre chose a été demandé depuis
            List<MediaSession.QueueItem> queue = c.getQueue();
            // Tant que c'est l'ancienne file, on attend (sauf si c'était déjà cet album, après 4 s).
            boolean fresh = !idsOf(c).equals(before) || tries >= 8;
            if (fresh && queue != null) for (MediaSession.QueueItem item : queue) {
                if (!PhoneHandoff.sameTitle(String.valueOf(item.getDescription().getTitle()), title)) continue;
                android.media.MediaMetadata meta = c.getMetadata();
                if (meta == null || !PhoneHandoff.sameTitle(meta.getString(android.media.MediaMetadata.METADATA_KEY_TITLE), title))
                    c.getTransportControls().skipToQueueItem(item.getQueueId());
                return;
            }
            if (tries < 20) startAt(c, mine, before, title, tries + 1);
        }, 500);
    }

    /** Ce qu'on sait des résultats de recherche : numéro du morceau → titre, artiste, pochette, numéro de l'album. */
    private static final Map<String, String[]> deezerFound = new java.util.concurrent.ConcurrentHashMap<>();

    /** Les résultats, les albums en tête (comme `Search.withAlbums` sur le Mac). */
    private static JSONArray withAlbums(JSONArray songs, JSONArray albums, JSONArray people, boolean deezer) throws org.json.JSONException {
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
    private static JSONArray artists(String q, boolean deezer) {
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
    private static JSONArray withPlaylists(JSONArray songs, JSONArray lists) throws org.json.JSONException {
        JSONArray out = new JSONArray();
        for (int i = 0; lists != null && i < lists.length(); i++) {
            JSONObject o = lists.getJSONObject(i);
            out.put(new JSONObject().put("key", "album:p" + o.optLong("id")).put("title", o.optString("title"))
                    .put("artist", "Playlist").put("art", o.optString("picture_medium")));
        }
        for (int i = 0; i < songs.length(); i++) out.put(songs.get(i));
        return out;
    }

    private static void deezerSearch(String q, Consumer<JSONObject> found) {
        java.util.concurrent.CompletableFuture<JSONArray> albums = java.util.concurrent.CompletableFuture.supplyAsync(
                () -> fetch("https://api.deezer.com/search/album?limit=20&q=" + Uri.encode(q), "data"));
        java.util.concurrent.CompletableFuture<JSONArray> lists = java.util.concurrent.CompletableFuture.supplyAsync(
                () -> fetch("https://api.deezer.com/search/playlist?limit=5&q=" + Uri.encode(q), "data"));
        java.util.concurrent.CompletableFuture<JSONArray> people = java.util.concurrent.CompletableFuture.supplyAsync(() -> artists(q, true));
        searches.execute(() -> {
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
                main.post(() -> found.accept(out));
            } catch (Exception ignored) {
            }
        });
    }

    /**
     * Retrouve un titre de la file chez Deezer : le numéro du morceau (`"id"`) ou de son album (`"album"`).
     * Le titre exact d'abord, puis le même titre sans ses parenthèses ; toujours du même artiste.
     * Rien de tel : `null`. Mieux vaut ne rien lancer qu'une autre chanson (« Aerodynamic » ramène « Aerodynamite »).
     */
    private static String deezerTrack(String title, String artist, String what) {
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
