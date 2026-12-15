package app.aurare.island;

import android.content.Context;
import android.media.session.MediaController;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

/** « Reprendre ici » : le titre du Mac continue sur Apple Music du téléphone, à la même seconde. */
final class Handoff {
    private static final String APPLE_MUSIC = "com.apple.android.music";
    private final Context ctx;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Host host;
    private int state;   // 0 : rien en cours, 1 : on attend qu'Apple Music joue

    /** Ce que Handoff demande à l'îlot. */
    interface Host {
        void toast(String text);
        void busy();                       // une reprise commence : cacher la puce
        void done(boolean moved);          // fini ; moved : le téléphone joue, l'îlot doit le montrer
    }

    Handoff(Context ctx, Host host) { this.ctx = ctx; this.host = host; }

    boolean idle() { return state == 0; }

    /**
     * Demande à Apple Music (téléphone) de jouer le même titre, se cale sur la même seconde, puis met le Mac
     * en pause. Le Mac continue de jouer tant qu'Apple Music n'a pas démarré : pas de silence si ça échoue.
     */
    void start(final Now from) {
        if (from == null || !from.mac || state != 0) return;
        state = 1;
        host.busy();
        // Le Mac se tait tout de suite : deux musiques en même temps se bloquent (et Apple Music refuse de démarrer).
        final long resumeAt = from.now();
        if (from.playing) RemoteService.macCommand("pause", null);
        host.toast(Tr.t("Apple Music : recherche de « ") + from.title + (Tr.code().equals("en") ? "”…" : " »…"));
        final String query = (from.title + " " + from.artist).trim();
        final android.os.Bundle extras = new android.os.Bundle();
        extras.putString(android.provider.MediaStore.EXTRA_MEDIA_FOCUS, "vnd.android.cursor.item/audio");
        extras.putString(android.provider.MediaStore.EXTRA_MEDIA_TITLE, from.title);
        extras.putString(android.provider.MediaStore.EXTRA_MEDIA_ARTIST, from.artist);
        // 0) Ça jouait depuis une playlist : on demande cette playlist (pas seulement le titre), puis on saute au titre.
        final StringBuilder tried = new StringBuilder("recherche");
        final boolean fromPlaylist = from.fromKind.contains("playlist") && !from.fromName.isEmpty();
        if (fromPlaylist) {
            try {
                android.content.Intent p = new android.content.Intent(android.provider.MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH);
                p.setPackage(APPLE_MUSIC);
                p.putExtra(android.provider.MediaStore.EXTRA_MEDIA_FOCUS, android.provider.MediaStore.Audio.Playlists.ENTRY_CONTENT_TYPE);
                p.putExtra("android.intent.extra.playlist", from.fromName);
                p.putExtra(android.app.SearchManager.QUERY, from.fromName);
                p.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK);
                ctx.startActivity(p);
                host.toast(Tr.t("Apple Music : playlist « ") + from.fromName + (Tr.code().equals("en") ? "”…" : " »…"));
            } catch (RuntimeException e) {
                tried.append(" playlist refusée");
            }
        }
        // 1) La demande vocale d'Android (« joue … sur Apple Music ») : c'est ce que l'appli sait le mieux faire.
        if (!fromPlaylist) try {
            android.content.Intent i = new android.content.Intent(android.provider.MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH);
            i.setPackage(APPLE_MUSIC);
            i.putExtras(extras);
            i.putExtra(android.app.SearchManager.QUERY, query);
            i.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK);
            ctx.startActivity(i);
        } catch (RuntimeException e) {
            tried.append(" refusée (").append(e.getClass().getSimpleName()).append(")");
        }
        final long started = SystemClock.elapsedRealtime();
        final boolean[] skipped = new boolean[1];   // saut dans la playlist fait
        final boolean[] step = new boolean[3];      // 0 : « play » envoyé, 1 : recherche par la session, 2 : lien du catalogue
        final Runnable[] poll = new Runnable[1];
        poll[0] = () -> {
            long elapsed = SystemClock.elapsedRealtime() - started;
            MediaController c = PhoneWatch.controllerFor(APPLE_MUSIC);
            android.media.MediaMetadata m = c == null ? null : c.getMetadata();
            android.media.session.PlaybackState st = c == null ? null : c.getPlaybackState();
            String t = m == null ? "" : String.valueOf(m.getString(android.media.MediaMetadata.METADATA_KEY_TITLE));
            boolean playing = st != null && st.getState() == android.media.session.PlaybackState.STATE_PLAYING;
            boolean right = sameTitle(t, from.title);
            // Une playlist joue, mais pas encore le bon titre : on saute au titre dans sa file.
            if (fromPlaylist && playing && !right && c != null && !skipped[0] && elapsed > 2500) {
                java.util.List<android.media.session.MediaSession.QueueItem> queue = c.getQueue();
                tried.append(queue == null ? ", file illisible" : ", file de " + queue.size());
                if (queue != null) for (android.media.session.MediaSession.QueueItem item : queue) {
                    CharSequence name = item.getDescription() == null ? null : item.getDescription().getTitle();
                    if (name != null && sameTitle(name.toString(), from.title)) {
                        skipped[0] = true;
                        c.getTransportControls().skipToQueueItem(item.getQueueId());
                        tried.append(", saut dans la playlist");
                        break;
                    }
                }
            }
            // La playlist est ouverte mais Apple Music ne la lance pas toute seule : on appuie sur lecture (session, puis touche média).
            if (fromPlaylist && !playing && !step[0] && elapsed > 2500) {
                step[0] = true;
                if (c != null) c.getTransportControls().play();
                android.media.AudioManager am = (android.media.AudioManager) ctx.getSystemService(Context.AUDIO_SERVICE);
                am.dispatchMediaKeyEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_DOWN, android.view.KeyEvent.KEYCODE_MEDIA_PLAY));
                am.dispatchMediaKeyEvent(new android.view.KeyEvent(android.view.KeyEvent.ACTION_UP, android.view.KeyEvent.KEYCODE_MEDIA_PLAY));
                tried.append(", lecture forcée");
            }
            if (playing && right) {
                // C'est le bon titre : même seconde que le Mac (+ le temps passé), puis le Mac se tait.
                c.getTransportControls().seekTo(resumeAt);
                state = 0;
                host.done(true);
                return;
            }
            // 2) Le bon titre est chargé mais en pause : on appuie sur lecture.
            if (right && !playing && !step[0] && elapsed > 1500) { step[0] = true; c.getTransportControls().play(); tried.append(", lecture"); }
            // 3) Rien après 5 s : la recherche par la session d'Apple Music, si elle l'accepte.
            if (!right && c != null && !step[1] && elapsed > (fromPlaylist ? (playing ? 5000 : 12000) : 5000)) { step[1] = true; c.getTransportControls().playFromSearch(query, extras); tried.append(", session"); }
            // 4) Rien après 9 s : on cherche le titre dans le catalogue d'Apple et on ouvre son lien dans Apple Music.
            if (!right && !step[2] && !fromPlaylist && elapsed > 9000) { step[2] = true; tried.append(", lien"); openCatalog(from); }
            if (elapsed > 24000) {
                state = 0;
                if (fromPlaylist && playing && c != null) c.getTransportControls().pause();   // pas le bon titre : on ne laisse pas deux musiques
                if (from.playing) RemoteService.macCommand("play", null);      // ça n'a pas marché : le Mac reprend
                // On garde de quoi comprendre ce qui s'est passé (visible dans les réglages, sous « Mises à jour »).
                String seen = c == null ? "aucune session Apple Music sur le téléphone"
                        : "Apple Music " + (playing ? "joue" : "ne joue pas") + " « " + t + " »";
                ctx.getSharedPreferences("island", Context.MODE_PRIVATE).edit()
                        .putString("crash.note", "Reprendre ici : cherché « " + query + " » (" + tried + ") ; " + seen).apply();
                host.toast("Apple Music n'a pas lancé ce titre (" + seen + ") : le Mac continue.");
                host.done(false);
                return;
            }
            main.postDelayed(poll[0], 400);
        };
        main.postDelayed(poll[0], 800);
    }

    /** Cherche le titre dans le catalogue d'Apple (iTunes Search) puis ouvre son lien dans Apple Music. */
    private void openCatalog(Now from) {
        new Thread(() -> {
            try {
                String term = java.net.URLEncoder.encode((from.title + " " + from.artist).trim(), "UTF-8");
                java.net.HttpURLConnection c = (java.net.HttpURLConnection) new java.net.URL(
                        "https://itunes.apple.com/search?media=music&entity=song&limit=1&term=" + term).openConnection();
                c.setConnectTimeout(4000);
                c.setReadTimeout(4000);
                StringBuilder body = new StringBuilder();
                try (java.io.BufferedReader r = new java.io.BufferedReader(new java.io.InputStreamReader(c.getInputStream(), "UTF-8"))) {
                    String line;
                    while ((line = r.readLine()) != null) body.append(line);
                }
                org.json.JSONArray results = new org.json.JSONObject(body.toString()).optJSONArray("results");
                if (results == null || results.length() == 0) return;
                String link = results.getJSONObject(0).optString("trackViewUrl");
                if (link.isEmpty()) return;
                main.post(() -> {
                    try {
                        android.content.Intent i = new android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(link));
                        i.setPackage(APPLE_MUSIC);
                        i.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK);
                        ctx.startActivity(i);
                    } catch (RuntimeException ignored) { }
                });
            } catch (Exception ignored) {
            }
        }).start();
    }

    /** Même titre malgré les « (feat. …) », « - Single », accents et majuscules. */
    static String plain(String t) {
        String x = java.text.Normalizer.normalize(t == null ? "" : t, java.text.Normalizer.Form.NFD).replaceAll("\\p{M}", "").toLowerCase();
        x = x.replaceAll("\\(.*?\\)|\\[.*?\\]", " ").replaceAll("\\s+-\\s+.*$", " ");
        return x.replaceAll("[^a-z0-9]+", " ").trim();
    }

    static boolean sameTitle(String a, String b) {
        String x = plain(a), y = plain(b);
        return !x.isEmpty() && !y.isEmpty() && (x.contains(y) || y.contains(x));
    }
}
