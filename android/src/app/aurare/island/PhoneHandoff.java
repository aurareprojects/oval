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
 * « Continuer ici » : un titre venu du Mac se relance sur le téléphone (retrouver le morceau, ouvrir l'app, caler la position),
 * et l'ouverture de l'album ou de l'artiste d'un titre. Coupé de PhoneQueue pour la taille ; les briques de la file restent là-bas.
 */
final class PhoneHandoff {
    private PhoneHandoff() { }

    private static final Handler main = new Handler(Looper.getMainLooper());
    // --- « Continuer ici » : un titre venu du Mac ------------------------------------------------------

    static String plain(String title) {
        return java.text.Normalizer.normalize(String.valueOf(title), java.text.Normalizer.Form.NFD).toLowerCase()
                .replaceAll("\\(.*?\\)|\\[.*?\\]", "").replaceAll("[^\\p{L}\\p{N}]", "");
    }

    static boolean sameTitle(String a, String b) {
        String x = plain(a);
        return !x.isEmpty() && x.equals(plain(b));
    }

    /**
     * Fait jouer ce titre sur le téléphone, à cette seconde : dans l'app demandée (« deezer » ou « apple ») si elle
     * est installée (on l'ouvre au besoin), dans l'autre seulement si elle ne l'est pas. `done` reçoit vrai une fois
     * que ça joue, faux sinon.
     */
    static void takeOver(Context ctx, String title, String artist, long positionMs, boolean wasPlaying, String app, String known, Consumer<Boolean> done) {
        turn++;
        hush(ctx);
        take(ctx, title, artist, positionMs, wasPlaying, app, known, ok -> {
            if (ok) unhush(); else main.postDelayed(PhoneHandoff::unhush, 400);     // raté : le temps que la pause prenne
            done.accept(ok);
        });
    }

    private static int turn;        // la bascule en cours : une plus récente fait abandonner la précédente
    private static android.media.AudioManager hushed;
    private static final Runnable unhushLater = PhoneHandoff::unhush;

    /** Le temps de charger le morceau et de le caler : sinon on entend son début avant le saut. */
    private static void hush(Context ctx) {
        android.media.AudioManager am = ctx.getSystemService(android.media.AudioManager.class);
        main.removeCallbacks(unhushLater);
        main.postDelayed(unhushLater, 40_000);      // quoi qu'il arrive, le son revient
        if (hushed != null || am.isStreamMute(android.media.AudioManager.STREAM_MUSIC)) return;   // déjà coupé par toi : on n'y touche pas
        am.adjustStreamVolume(android.media.AudioManager.STREAM_MUSIC, android.media.AudioManager.ADJUST_MUTE, 0);
        hushed = am;
    }

    static void unhush() {
        main.removeCallbacks(unhushLater);
        if (hushed != null) hushed.adjustStreamVolume(android.media.AudioManager.STREAM_MUSIC, android.media.AudioManager.ADJUST_UNMUTE, 0);
        hushed = null;
    }

    /** `ctx` nul : on revient d'avoir ouvert l'app, on ne l'ouvre pas une seconde fois. */
    private static void take(Context ctx, String title, String artist, long positionMs, boolean wasPlaying, String app, String known, Consumer<Boolean> done) {
        String first = "deezer".equals(app) ? PhoneQueue.DEEZER : PhoneQueue.APPLE, second = PhoneQueue.DEEZER.equals(first) ? PhoneQueue.APPLE : PhoneQueue.DEEZER;
        MediaController found = PhoneWatch.controllerFor(first);
        if (found == null && ctx != null && ctx.getPackageManager().getLaunchIntentForPackage(first) != null) {
            wake(ctx, first, title, artist, known, () -> take(null, title, artist, positionMs, wasPlaying, app, known, done), () -> done.accept(false));
            return;
        }
        if (found == null && ctx != null) found = PhoneWatch.controllerFor(second);
        if (found == null) { done.accept(false); return; }
        final MediaController c = found;
        final boolean deezer = PhoneQueue.DEEZER.equals(c.getPackageName());
        final long started = android.os.SystemClock.elapsedRealtime();
        final int mine = turn;
        final boolean[] missing = {false};      // pas au catalogue : inutile d'attendre 15 s en sourdine
        // App qu'on vient d'ouvrir : elle repart parfois de zéro en finissant de charger, on surveille plus longtemps.
        final long settle = ctx == null ? 2500 : 180;
        android.media.MediaMetadata m = c.getMetadata();
        if (m != null && sameTitle(m.getString(android.media.MediaMetadata.METADATA_KEY_TITLE), title)) {
            c.getTransportControls().seekTo(positionMs);        // il y est déjà : on le cale avant de le lancer
            c.getTransportControls().play();
        } else {
            if (deezer) PhoneQueue.release();
            PhoneQueue.net.execute(() -> {
                String id = deezer ? handoffTrack(title, artist, true) : !known.isEmpty() ? known : handoffTrack(title, artist, false);
                main.post(() -> {
                    if (id == null) { missing[0] = true; return; }
                    if (mine != turn) return;
                    if (deezer) { c.getTransportControls().playFromUri(Uri.parse("https://www.deezer.com/track/" + id), null); return; }
                    whenAwake(c, mine, () -> {
                        if (skipTo(c, id)) return;              // déjà dans la file
                        PhoneQueue.add(c, new String[]{id}, PhoneQueue.AFTER_CURRENT, () -> skipTo(c, id));
                    });
                });
            });
        }
        main.postDelayed(new Runnable() {
            long sought, landed, first;
            @Override public void run() {
                if (mine != turn) return;
                if (missing[0]) { done.accept(false); return; }
                long t = android.os.SystemClock.elapsedRealtime(), waited = t - started;
                android.media.MediaMetadata meta = c.getMetadata();
                PlaybackState st = c.getPlaybackState();
                boolean there = st != null && st.getState() == PlaybackState.STATE_PLAYING && meta != null
                        && sameTitle(meta.getString(android.media.MediaMetadata.METADATA_KEY_TITLE), title);
                long target = positionMs + (wasPlaying ? waited : 0);
                if (there && sought == 0) {
                    PhoneWatch.lastApp = c.getPackageName();
                    c.getTransportControls().seekTo(target);
                    sought = first = t;
                } else if (there) {
                    long at = st.getPosition() + t - st.getLastPositionUpdateTime();
                    boolean right = st.getLastPositionUpdateTime() >= sought && Math.abs(at - target) < 4000;
                    if (right) { if (landed == 0) landed = t; }
                    else if (t - sought > 1500 && t - first < 9000) {      // le saut n'a pas tenu : on le refait
                        c.getTransportControls().seekTo(target);
                        sought = t;
                        landed = 0;
                    } else if (t - first >= 9000 && landed == 0) landed = t;
                }
                if (landed > 0 && t - landed >= settle) {   // le tampon de l'ancien endroit a fini de sortir
                    done.accept(true);
                    return;
                }
                if (sought == 0 && waited > 15_000) {
                    if (st != null && st.getState() == PlaybackState.STATE_PLAYING) c.getTransportControls().pause();   // pas le bon : silence
                    done.accept(false);
                } else if (first > 0 && t - first > 14_000) done.accept(true);
                else main.postDelayed(this, 60);
            }
        }, 100);
    }

    /**
     * Apple Music tout juste ouvert n'a pas de file et ignore ses commandes, sauf « lecture » : on le lance
     * (on est en sourdine), et `then` dès qu'il joue.
     */
    private static void whenAwake(MediaController c, int mine, Runnable then) {
        PlaybackState first = c.getPlaybackState();
        if (first != null && first.getState() != PlaybackState.STATE_NONE) { then.run(); return; }
        c.getTransportControls().play();
        final int[] tries = {0};
        main.postDelayed(new Runnable() {
            @Override public void run() {
                if (mine != turn) return;
                PlaybackState st = c.getPlaybackState();
                if (st != null && st.getState() == PlaybackState.STATE_PLAYING) main.postDelayed(then, 500);
                else if (++tries[0] < 24) main.postDelayed(this, 300);
            }
        }, 300);
    }

    /** L'app est fermée : on l'ouvre sur ce morceau, et `ready` dès que son lecteur est là (15 s au plus). */
    private static void wake(Context ctx, String pkg, String title, String artist, String known, Runnable ready, Runnable failed) {
        boolean deezer = PhoneQueue.DEEZER.equals(pkg);
        PhoneQueue.net.execute(() -> {
            String id = !deezer && !known.isEmpty() ? known : handoffTrack(title, artist, deezer);
            main.post(() -> {
                if (id == null) { failed.run(); return; }
                String url = deezer ? "https://www.deezer.com/track/" + id + "?autoplay=true" : "https://music.apple.com/song/" + id;
                try {
                    ctx.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url)).setPackage(pkg).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                } catch (RuntimeException e) {
                    failed.run();
                    return;
                }
                final int[] tries = {0};
                main.postDelayed(new Runnable() {
                    @Override public void run() {
                        if (PhoneWatch.controllerFor(pkg) != null) ready.run();
                        else if (++tries[0] < 30) main.postDelayed(this, 500);
                        else failed.run();
                    }
                }, 1500);
            });
        });
    }

    /**
     * Ouvre dans Deezer ou Apple Music, sur le téléphone, la page de ce qui joue : l'artiste, ou bien la
     * playlist / l'album d'où ça joue, ou sinon l'album du morceau (les règles de `OpenSource` sur le Mac).
     * Faux : l'app qui joue n'est ni l'une ni l'autre.
     */
    static boolean openPage(Context ctx, Now now, boolean artistPage) {
        String from = now.mac ? now.appBundle : String.valueOf(now.appBundle) + " " + now.app;
        boolean deezer = from.toLowerCase().contains("deezer");
        boolean apple = now.mac ? from.equals("com.apple.Music") : from.contains("com.apple.android.music");
        if (!deezer && !apple) return false;
        String pkg = deezer ? PhoneQueue.DEEZER : "com.apple.android.music";
        String known = "";
        if (deezer && now.mac) {
            if (artistPage) known = now.artistPath;
            else known = now.fromPath.contains("playlist") || now.fromPath.contains("album") ? now.fromPath : now.albumPath;
            java.util.regex.Matcher m = java.util.regex.Pattern.compile("(playlist|album|artist)/\\d+").matcher(known);
            known = m.find() ? "https://www.deezer.com/" + m.group() : "";
        }
        final String direct = known, title = now.title, artist = now.artist;
        PhoneQueue.net.execute(() -> {
            String url = direct.isEmpty() ? pageOf(title, artist, deezer, artistPage) : direct;
            main.post(() -> {
                try {
                    Intent go = url == null ? ctx.getPackageManager().getLaunchIntentForPackage(pkg)
                            : new Intent(Intent.ACTION_VIEW, Uri.parse(url)).setPackage(pkg);
                    if (go != null) ctx.startActivity(go.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                } catch (RuntimeException ignored) { }      // l'app n'est pas installée
            });
        });
        return true;
    }

    /** L'adresse de l'album ou de l'artiste de ce morceau, cherchée au catalogue. `null` : pas trouvée. */
    private static String pageOf(String title, String artist, boolean deezer, boolean artistPage) {
        String term = Uri.encode(title + " " + artist);
        JSONArray rows = deezer ? PhoneSearch.fetch("https://api.deezer.com/search?limit=25&q=" + term, "data")
                : PhoneSearch.results("search?entity=song&limit=25&term=" + term);
        for (int i = 0; rows != null && i < rows.length(); i++) {
            JSONObject row = rows.optJSONObject(i), by = row.optJSONObject("artist");
            String name = deezer ? row.optString("title") : row.optString("trackName");
            String who = plain(deezer ? (by == null ? "" : by.optString("name")) : row.optString("artistName")), wanted = plain(artist);
            if (!sameTitle(name, title) || who.isEmpty() || !(wanted.contains(who) || who.contains(wanted))) continue;
            if (!deezer) {
                String url = row.optString(artistPage ? "artistViewUrl" : "collectionViewUrl");
                return url.isEmpty() ? null : url;
            }
            JSONObject page = artistPage ? by : row.optJSONObject("album");
            String id = page == null ? "" : page.optString("id");
            return id.isEmpty() ? null : "https://www.deezer.com/" + (artistPage ? "artist/" : "album/") + id;
        }
        return null;
    }

    /** Va sur ce morceau (par son numéro Apple) s'il est dans la suite de la file. Jamais « suivant » à l'aveugle. */
    private static boolean skipTo(MediaController c, String id) {
        for (MediaSession.QueueItem item : PhoneQueue.natural(c)) {
            if (!id.equals(item.getDescription().getMediaId())) continue;
            c.getTransportControls().skipToQueueItem(item.getQueueId());
            c.getTransportControls().play();
            return true;
        }
        return false;
    }

    /** Le numéro du morceau au catalogue : même titre et même artiste, ou rien du tout. */
    static String handoffTrack(String title, String artist, boolean deezer) {
        String term = Uri.encode(title + " " + artist);
        JSONArray rows = deezer ? PhoneSearch.fetch("https://api.deezer.com/search?limit=25&q=" + term, "data")
                : PhoneSearch.results("search?entity=song&limit=25&term=" + term);
        for (int i = 0; rows != null && i < rows.length(); i++) {
            JSONObject row = rows.optJSONObject(i), by = row.optJSONObject("artist");
            String name = deezer ? row.optString("title") : row.optString("trackName");
            String who = plain(deezer ? (by == null ? "" : by.optString("name")) : row.optString("artistName")), wanted = plain(artist);
            if (!sameTitle(name, title) || who.isEmpty() || !(wanted.contains(who) || who.contains(wanted))) continue;
            return row.optString(deezer ? "id" : "trackId");
        }
        return null;
    }
}
