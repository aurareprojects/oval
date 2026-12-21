package app.aurare.island;

import android.app.ActivityOptions;
import android.app.KeyguardManager;
import android.app.Notification;
import android.app.PendingIntent;
import android.app.RemoteInput;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Outline;
import android.graphics.PixelFormat;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewOutlineProvider;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.drawable.BitmapDrawable;
import android.os.SystemClock;
import android.util.Base64;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Une notification du téléphone, montrée dans l'îlot : une carte noire qui sort de la caméra, à la place de
 * la bannière d'Android : c'est l'îlot lui-même qui se morphe (ou, s'il n'est pas à l'écran, une fenêtre à part).
 * La notification d'origine est retirée pour ne pas en voir deux ; si on ne fait rien, ou qu'on range la carte
 * vers le haut, elle est reposée dans le volet, en silence. Toucher : ouvrir. Balayer de côté : l'effacer.
 */
final class NotifCard {
    private static final long SHOWN_MS = 6000;
    private static NotifCard current;
    private static String lastSeen = "";
    private static long lastSeenAt;

    static boolean enabled(Context ctx) {
        return ctx.getSharedPreferences("island", Context.MODE_PRIVATE).getBoolean("notifs.island", false);
    }

    /** Ce qu'une notification dit, d'où qu'elle vienne : l'app, la conversation, ses derniers messages. */
    static final class Content {
        String app = "", conv = "", acct = "";      // `acct` : le compte qui reçoit (Instagram écrit son nom en titre)
        final List<String[]> lines = new ArrayList<>();      // {personne, message}
        String group() { return (app + "|" + conv).toLowerCase(); }
        String last() { return lines.isEmpty() ? "" : lines.get(lines.size() - 1)[1]; }
    }

    private static final int MAX_LINES = 4;
    /** Les derniers messages par conversation, pour les empiler. */
    private static final Map<String, List<String[]>> history = new HashMap<>();
    private static final Map<String, Long> historyAt = new HashMap<>();

    /** Ajoute à ce que la conversation disait déjà. Faux : on vient de la montrer, rien de neuf. */
    private static boolean stack(Content c) {
        long now = SystemClock.elapsedRealtime();
        for (java.util.Iterator<Map.Entry<String, Long>> it = historyAt.entrySet().iterator(); it.hasNext(); ) {
            Map.Entry<String, Long> e = it.next();
            if (now - e.getValue() > 120_000) { history.remove(e.getKey()); it.remove(); }
        }
        List<String[]> before = history.get(c.group());
        if (before != null) {
            String[] last = before.isEmpty() ? null : before.get(before.size() - 1);
            if (now - historyAt.get(c.group()) < 15_000 && last != null && last[1].equals(c.last())) return false;
            List<String[]> all = new ArrayList<>(before);
            outer:
            for (String[] line : c.lines) {
                for (String[] old : before) if (old[0].equals(line[0]) && old[1].equals(line[1])) continue outer;
                all.add(line);
            }
            c.lines.clear();
            c.lines.addAll(all);
        }
        // On garde toujours le premier message de la conversation, puis les plus récents (comme le Mac).
        while (c.lines.size() > 30) c.lines.remove(1);
        history.put(c.group(), new ArrayList<>(c.lines));
        historyAt.put(c.group(), now);
        return true;
    }

    private static Content read(Context ctx, StatusBarNotification sbn) {
        Bundle x = sbn.getNotification().extras;
        Content c = new Content();
        try {
            android.content.pm.PackageManager pm = ctx.getPackageManager();
            c.app = String.valueOf(pm.getApplicationLabel(pm.getApplicationInfo(sbn.getPackageName(), 0)));
        } catch (android.content.pm.PackageManager.NameNotFoundException ignored) {
        }
        CharSequence title = x.getCharSequence(Notification.EXTRA_TITLE), text = x.getCharSequence(Notification.EXTRA_TEXT);
        CharSequence conversation = x.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE);
        c.conv = bare(str(TextUtils.isEmpty(conversation) ? title : conversation));
        android.os.Parcelable[] raw = x.getParcelableArray(Notification.EXTRA_MESSAGES);
        if (raw != null && raw.length > 0) {
            List<Notification.MessagingStyle.Message> messages = Notification.MessagingStyle.Message.getMessagesFromBundleArray(raw);
            for (Notification.MessagingStyle.Message m : messages.subList(Math.max(0, messages.size() - MAX_LINES), messages.size())) {
                android.app.Person who = m.getSenderPerson();
                String from = who != null ? str(who.getName()) : str(m.getSender());
                if (from.equals(c.conv)) from = "";              // tête-à-tête : le titre dit déjà qui parle
                c.lines.add(new String[]{from, str(m.getText())});
            }
        }
        if (c.lines.isEmpty() && !TextUtils.isEmpty(text)) c.lines.add(new String[]{"", str(text)});
        // Instagram met MON compte en titre et « personne: message » en texte : la personne devient la conversation, comme sur iPhone.
        if (sbn.getPackageName().equals("com.instagram.android") && c.lines.size() == 1 && c.lines.get(0)[0].isEmpty()) {
            java.util.regex.Matcher m = java.util.regex.Pattern.compile("^([^:\\s]{1,40}): (.+)$").matcher(c.lines.get(0)[1]);
            if (m.matches()) {
                c.acct = c.conv;
                c.conv = m.group(1);
                c.lines.set(0, new String[]{"", m.group(2)});
            }
        }
        return c;
    }

    /** « Les potes (3 messages) » : sans le compteur, sinon chaque message ferait une nouvelle conversation. */
    private static String bare(String conv) {
        return conv.replaceAll("\\s*\\(\\d+ (nouveaux |new )?messages?\\)$", "");
    }

    private static String str(CharSequence s) {
        if (s == null) return "";
        String t = s.toString().replace('\n', ' ').trim();
        return t.length() > 500 ? t.substring(0, 500) : t;
    }

    static void posted(NotificationListenerService service, StatusBarNotification sbn, NotificationListenerService.RankingMap map) {
        if (cameBack(sbn.getKey())) return;
        if (!enabled(service) || !worth(service, sbn, map)) return;
        Bundle x = sbn.getNotification().extras;
        CharSequence title = x.getCharSequence(Notification.EXTRA_TITLE), text = x.getCharSequence(Notification.EXTRA_TEXT);
        if (TextUtils.isEmpty(title) && TextUtils.isEmpty(text)) return;
        String seen = sbn.getKey() + "|" + title + "|" + text;
        boolean test = sbn.getId() == SystemReceiver.TEST_ID && sbn.getPackageName().equals(service.getPackageName());
        long at = SystemClock.elapsedRealtime();
        // La même, republiée tout de suite par son app. Plus tard, le même texte est un vrai nouveau message.
        if (seen.equals(lastSeen) && at - lastSeenAt < 3000 && !test) return;
        lastSeen = seen;
        lastSeenAt = at;
        Content content = read(service, sbn);
        record(content, sbn);
        tellMac(service, sbn, content);                  // même écran éteint : le Mac, lui, est peut-être devant toi
        if (!canShow(service)) return;
        if (test) { history.remove(content.group()); historyAt.remove(content.group()); }   // l'essai se relance autant qu'on veut
        if (!stack(content)) return;
        NotifCard card = new NotifCard(service, sbn, content, null);
        NotificationListenerService.Ranking rank = new NotificationListenerService.Ranking();
        card.quiet = map.getRanking(sbn.getKey(), rank) && rank.getImportance() < android.app.NotificationManager.IMPORTANCE_HIGH;
        present(card);
    }

    /** Une notification du Mac, dans l'îlot du téléphone. */
    static void fromMac(Context ctx, JSONObject m) {
        if (!enabled(ctx)) return;
        Content c = new Content();
        c.app = m.optString("app");
        c.conv = bare(m.optString("conv"));
        JSONArray lines = m.optJSONArray("lines");
        for (int i = 0; lines != null && i < lines.length(); i++) {
            JSONObject l = lines.optJSONObject(i);
            if (l != null) c.lines.add(new String[]{l.optString("from"), l.optString("text")});
        }
        if (c.conv.isEmpty() && c.lines.isEmpty()) return;
        record(c, null);
        if (!canShow(ctx) || !stack(c)) return;
        Drawable icon = null;
        try {
            byte[] data = Base64.decode(m.optString("icon"), Base64.DEFAULT);
            Bitmap b = data.length == 0 ? null : BitmapFactory.decodeByteArray(data, 0, data.length);
            if (b != null) icon = new BitmapDrawable(ctx.getResources(), b);
        } catch (IllegalArgumentException ignored) {
        }
        present(new NotifCard(ctx, null, c, icon));
    }

    private static void tellMac(Context ctx, StatusBarNotification sbn, Content c) {
        if (!RemoteService.linked()) return;
        try {
            JSONArray lines = new JSONArray();
            for (String[] line : c.lines) lines.put(new JSONObject().put("from", line[0]).put("text", line[1]));
            String icon = "";
            Drawable d = picture(ctx, sbn);
            if (d != null) {
                Bitmap b = Bitmap.createBitmap(72, 72, Bitmap.Config.ARGB_8888);
                android.graphics.Rect old = d.copyBounds();
                d.setBounds(0, 0, 72, 72);
                d.draw(new android.graphics.Canvas(b));
                d.setBounds(old);
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                b.compress(Bitmap.CompressFormat.PNG, 100, out);
                if (out.size() < 30_000) icon = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP);
            }
            // Une photo de personne devant : le logo de l'app en petit dans son coin, comme sur Samsung et iPhone.
            String badge = "";
            if (sbn.getNotification().getLargeIcon() != null) {
                try {
                    Drawable app = ctx.getPackageManager().getApplicationIcon(sbn.getPackageName());
                    Bitmap b = Bitmap.createBitmap(48, 48, Bitmap.Config.ARGB_8888);
                    app.setBounds(0, 0, 48, 48);
                    app.draw(new android.graphics.Canvas(b));
                    java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                    b.compress(Bitmap.CompressFormat.PNG, 100, out);
                    if (out.size() < 20_000) badge = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP);
                } catch (android.content.pm.PackageManager.NameNotFoundException ignored) {
                }
            }
            remember(sbn);
            RemoteService.sendMac("phone_notif", new JSONObject().put("app", c.app).put("conv", c.conv).put("lines", lines).put("icon", icon).put("badge", badge)
                    .put("key", sbn.getKey()).put("reply", replyAction(sbn) != null));
        } catch (org.json.JSONException ignored) {
        }
    }

    // --- La liste des notifications récentes (page « Notifications » de l'îlot) ---------------------------

    static final class Kept {
        String group, app, conv, text, pkg = "", acct = "";
        android.graphics.drawable.Icon photo;                     // la photo de la personne, quand la notification en a une
        List<String[]> lines = new ArrayList<>();                 // {personne, message}, les derniers
        PendingIntent open;
        final java.util.Set<String> keys = new java.util.HashSet<>();
    }

    private static final List<Kept> recent = new ArrayList<>();

    static synchronized List<Kept> kept() { return new ArrayList<>(recent); }

    private static synchronized void record(Content c, StatusBarNotification sbn) {
        Kept entry = null;
        for (Kept k : recent) if (k.group.equals(c.group())) entry = k;
        if (entry == null) entry = new Kept();
        recent.remove(entry);
        entry.group = c.group();
        entry.app = c.app;
        entry.conv = c.conv;
        entry.text = c.last();
        entry.acct = c.acct;
        entry.lines = new ArrayList<>(c.lines.subList(Math.max(0, c.lines.size() - 3), c.lines.size()));
        if (sbn != null) {
            entry.keys.add(sbn.getKey());
            entry.open = sbn.getNotification().contentIntent;
            entry.pkg = sbn.getPackageName();
            entry.photo = sbn.getNotification().getLargeIcon();
        }
        recent.add(0, entry);
        while (recent.size() > 40) recent.remove(recent.size() - 1);
        listChanged();
    }

    private static synchronized void unrecord(String key) {
        for (java.util.Iterator<Kept> it = recent.iterator(); it.hasNext(); ) {
            Kept k = it.next();
            if (k.keys.remove(key) && k.keys.isEmpty()) it.remove();
        }
        listChanged();
    }

    private static void listChanged() {
        new Handler(Looper.getMainLooper()).post(() -> {
            Island island = RemoteService.islandNow();
            if (island != null) island.notifsChanged();
        });
    }

    /** Effacées depuis la liste du téléphone : du volet, et du Mac. */
    static void discard(Context ctx, List<Kept> entries) {
        JSONArray keys = new JSONArray();
        synchronized (NotifCard.class) {
            for (Kept k : entries) {
                recent.remove(k);
                for (String key : k.keys) keys.put(key);
            }
        }
        for (int i = 0; i < keys.length(); i++) {
            String key = keys.optString(i);
            forget(key);
            ctx.getSystemService(android.app.NotificationManager.class).cancel(key, 1);
            PhoneWatch.cancel(key);
        }
        tellGone(keys);
        listChanged();
    }

    private static void tellGone(JSONArray keys) {
        if (keys.length() == 0 || !RemoteService.linked()) return;
        try {
            RemoteService.sendMac("notif_remove", new JSONObject().put("keys", keys));
        } catch (org.json.JSONException ignored) {
        }
    }

    // --- Le Mac garde une liste des notifications : répondre et effacer depuis là-bas, et l'inverse ---------

    /** Celles qu'on a passées au Mac, par leur repère (les 80 dernières). */
    private static final Map<String, StatusBarNotification> known = new java.util.LinkedHashMap<String, StatusBarNotification>() {
        @Override protected boolean removeEldestEntry(Map.Entry<String, StatusBarNotification> e) { return size() > 80; }
    };

    private static synchronized void remember(StatusBarNotification sbn) { known.put(sbn.getKey(), sbn); }
    private static synchronized StatusBarNotification recall(String key) { return known.get(key); }
    private static synchronized boolean forget(String key) { return known.remove(key) != null; }

    /** Effacées sur le Mac : elles partent d'ici aussi (l'originale, ou sa copie dans le volet). */
    static void removeFromMac(Context ctx, JSONArray keys) {
        for (int i = 0; keys != null && i < keys.length(); i++) {
            String key = keys.optString(i);
            unrecord(key);
            if (!forget(key)) continue;
            ctx.getSystemService(android.app.NotificationManager.class).cancel(key, 1);
            PhoneWatch.cancel(key);
        }
    }

    /** Une réponse tapée sur le Mac : elle part par le bouton « Répondre » de la notification. */
    static void replyFromMac(Context ctx, String key, String message) {
        StatusBarNotification sbn = recall(key);
        Notification.Action action = sbn == null ? null : replyAction(sbn);
        if (action == null || message.isEmpty()) return;
        Intent fill = new Intent();
        Bundle results = new Bundle();
        for (RemoteInput in : action.getRemoteInputs()) results.putCharSequence(in.getResultKey(), message);
        RemoteInput.addResultsToIntent(action.getRemoteInputs(), fill, results);
        try {
            action.actionIntent.send(ctx, 0, fill);
        } catch (PendingIntent.CanceledException ignored) {
        }
    }

    /** Une notification a quitté le volet : si c'est la personne ou l'app qui l'a effacée, le Mac l'efface aussi. */
    static void gone(Context ctx, StatusBarNotification sbn, int reason) {
        boolean copy = sbn.getPackageName().equals(ctx.getPackageName()) && sbn.getTag() != null && sbn.getId() == 1;
        String key = copy ? sbn.getTag() : sbn.getKey();
        boolean byPerson = reason == NotificationListenerService.REASON_CLICK || reason == NotificationListenerService.REASON_CANCEL
                || reason == NotificationListenerService.REASON_CANCEL_ALL;
        boolean byApp = !copy && (reason == NotificationListenerService.REASON_APP_CANCEL || reason == NotificationListenerService.REASON_APP_CANCEL_ALL);
        if (!(byPerson || byApp) || recall(key) == null) return;
        forget(key);
        unrecord(key);
        tellGone(new JSONArray().put(key));
    }

    /** Arrivée pendant qu'on se sert de l'îlot (lecteur ou file ouverts) : montrée une fois qu'il est refermé. */
    private static NotifCard waiting;
    private static final Handler waitMain = new Handler(Looper.getMainLooper());
    private static final Runnable retry = () -> {
        NotifCard next = waiting;
        waiting = null;
        if (next != null) present(next);
    };

    private static void present(NotifCard next) {
        Island busy = RemoteService.islandNow();
        if (busy != null && busy.inUse()) {
            if (waiting != null && !waiting.group.equals(next.group)) waiting.keep();
            waiting = next;
            waitMain.removeCallbacks(retry);
            waitMain.postDelayed(retry, 400);
            return;
        }
        if (current != null && current.group.equals(next.group)) {
            // La même conversation : la carte reste, le message s'ajoute en dessous.
            current.update(next);
            return;
        }
        if (current != null && current.typing) return;   // on est en train de répondre à une autre
        if (current != null) { current.keep(); current.remove(); }
        current = next;
        current.show();
    }

    private void update(NotifCard next) {
        sbn = next.sbn != null ? next.sbn : sbn;
        fill(next.content);
        if (next.sbn != null && !next.quiet) {
            taken = takeFromPanel(sbn);
        }
        if (inside != null) inside.notifResized();
        if (!typing) { main.removeCallbacks(timeout); main.postDelayed(timeout, SHOWN_MS); }
    }

    static void removed(StatusBarNotification sbn) {
        if (current != null && !current.typing && !current.taken && sbn != null && current.sbn != null
                && current.sbn.getKey().equals(sbn.getKey())) current.dismiss();
    }

    private static boolean worth(NotificationListenerService service, StatusBarNotification sbn, NotificationListenerService.RankingMap map) {
        Notification n = sbn.getNotification();
        boolean ours = sbn.getPackageName().equals(service.getPackageName()) && sbn.getId() != SystemReceiver.TEST_ID;
        if (ours || sbn.isOngoing() || !sbn.isClearable()) return false;
        if ((n.flags & (Notification.FLAG_GROUP_SUMMARY | Notification.FLAG_FOREGROUND_SERVICE)) != 0 || n.fullScreenIntent != null) return false;
        String kind = n.category == null ? "" : n.category;
        switch (kind) {
            case Notification.CATEGORY_CALL: case Notification.CATEGORY_ALARM: case Notification.CATEGORY_TRANSPORT:
            case Notification.CATEGORY_PROGRESS: case Notification.CATEGORY_SERVICE: case Notification.CATEGORY_NAVIGATION:
                return false;
            default:
        }
        if (n.extras.containsKey(Notification.EXTRA_MEDIA_SESSION)) return false;
        NotificationListenerService.Ranking rank = new NotificationListenerService.Ranking();
        if (map == null || !map.getRanking(sbn.getKey(), rank)) return false;
        // Celles qui sonnent (avec ou sans bannière Android : une banque arrive souvent sans), jamais les silencieuses
        // ni en « Ne pas déranger ».
        return rank.getImportance() >= android.app.NotificationManager.IMPORTANCE_DEFAULT && !rank.isAmbient()
                && rank.matchesInterruptionFilter();
    }

    /**
     * Sa bannière d'Android part, mais elle reste dans le volet : mise de côté un instant, elle revient seule, sans bannière
     * ni son (Android ne ré-alerte pas une notification qui revient). `again` : ces retours-là, on les laisse passer sans
     * les remontrer dans l'îlot.
     */
    private static final Map<String, Long> again = new HashMap<>();
    private static final long BACK_MS = 1500;

    private boolean takeFromPanel(StatusBarNotification n) {
        try {
            listener().snoozeNotification(n.getKey(), BACK_MS);
            synchronized (again) { again.put(n.getKey(), SystemClock.elapsedRealtime() + BACK_MS + 3000); }
            return true;
        } catch (RuntimeException e) {
            return false;
        }
    }

    private static boolean cameBack(String key) {
        synchronized (again) {
            Long until = again.get(key);
            if (until == null) return false;
            if (SystemClock.elapsedRealtime() > until) { again.remove(key); return false; }
            return true;
        }
    }

    /** Android ne lui fait pas de bannière : on la montre sans la retirer du volet (il n'y a rien à éviter). */
    private boolean quiet;

    private static boolean canShow(Context ctx) {
        if (!ctx.getSystemService(PowerManager.class).isInteractive()) return false;
        if (ctx.getSystemService(KeyguardManager.class).isKeyguardLocked()) return false;
        return Island.allowed(ctx);
    }

    private final Context service;
    private StatusBarNotification sbn;          // null : elle vient du Mac
    private final Content content;
    private final String group;
    private final Context ctx;
    private final WindowManager wm;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final float density;
    private final LinearLayout card, words;
    private final FrameLayout host;
    private WindowManager.LayoutParams params;
    private boolean attached, typing;
    /** On a retiré la notification d'Android : à nous de la reposer dans le volet si elle n'est pas traitée. */
    private boolean taken;
    private Island inside;
    private final Runnable timeout = () -> { keep(); dismiss(); };

    private NotifCard(Context service, StatusBarNotification sbn, Content content, Drawable macIcon) {
        this.service = service;
        this.sbn = sbn;
        this.content = content;
        group = content.group();
        ctx = IslandService.instance != null ? IslandService.instance : service;
        wm = ctx.getSystemService(WindowManager.class);
        density = ctx.getResources().getDisplayMetrics().density;
        host = new FrameLayout(ctx);
        card = new LinearLayout(ctx);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(16), dp(14), dp(16), dp(14));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(Color.BLACK);
        bg.setCornerRadius(dp(30));
        card.setBackground(bg);
        card.setMinimumHeight(dp(92));
        card.setGravity(Gravity.CENTER_VERTICAL);

        LinearLayout row = new LinearLayout(ctx);
        row.setGravity(Gravity.CENTER_VERTICAL);
        ImageView icon = new ImageView(ctx);
        icon.setScaleType(ImageView.ScaleType.CENTER_CROP);
        icon.setImageDrawable(sbn != null ? picture(ctx, sbn) : macIcon);
        icon.setClipToOutline(true);
        icon.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View v, Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), dp(12)); }
        });
        row.addView(icon, new LinearLayout.LayoutParams(dp(44), dp(44)));
        words = new LinearLayout(ctx);
        words.setOrientation(LinearLayout.VERTICAL);
        fill(content);
        LinearLayout.LayoutParams wl = new LinearLayout.LayoutParams(0, -2, 1);
        wl.leftMargin = dp(12);
        row.addView(words, wl);
        Notification.Action reply = replyAction();
        if (reply != null) {
            TextView button = label(13, Color.WHITE, Type.of(ctx, 600), 1, Tr.t("Répondre"));
            GradientDrawable chip = new GradientDrawable();
            chip.setColor(0x24FFFFFF);
            chip.setCornerRadius(dp(99));
            button.setBackground(chip);
            button.setPadding(dp(12), dp(8), dp(12), dp(8));
            button.setOnClickListener(v -> { button.setVisibility(View.GONE); answer(replyAction()); });
            LinearLayout.LayoutParams bl = new LinearLayout.LayoutParams(-2, -2);
            bl.leftMargin = dp(10);
            row.addView(button, bl);
        }
        card.addView(row, new LinearLayout.LayoutParams(-1, -2));
        FrameLayout.LayoutParams cl = new FrameLayout.LayoutParams(-1, -2);
        cl.leftMargin = cl.rightMargin = dp(8);
        host.addView(card, cl);
        card.setOnTouchListener(new View.OnTouchListener() {
            float sx, sy;
            @Override public boolean onTouch(View v, MotionEvent e) {
                float dx = e.getRawX() - sx, dy = e.getRawY() - sy;
                switch (e.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        sx = e.getRawX(); sy = e.getRawY();
                        main.removeCallbacks(timeout);
                        return true;
                    case MotionEvent.ACTION_MOVE:
                        if (Math.abs(dx) > dp(10) && Math.abs(dx) > Math.abs(dy)) { card.setTranslationX(dx); card.setAlpha(1 - Math.min(Math.abs(dx) / card.getWidth(), 1)); }
                        return true;
                    case MotionEvent.ACTION_UP:
                        if (Math.abs(dx) > card.getWidth() * .35f && Math.abs(dx) > Math.abs(dy)) {
                            clear();
                            remove();
                        } else if (-dy > dp(28)) { keep(); dismiss(); }
                        else if (Math.abs(dx) < dp(10) && Math.abs(dy) < dp(10) && !typing) open();
                        else {
                            card.animate().translationX(0).alpha(1).setDuration(180).start();
                            if (!typing) main.postDelayed(timeout, SHOWN_MS);
                        }
                        return true;
                    default:
                        return true;
                }
            }
        });
    }

    /** Le texte de la carte : la conversation et l'app sur une ligne, puis le premier message, « … », le dernier. */
    private void fill(Content c) {
        words.removeAllViews();
        LinearLayout head = new LinearLayout(ctx);
        head.setBaselineAligned(true);
        if (!c.conv.isEmpty()) head.addView(label(15, Color.WHITE, Type.of(ctx, 600), 1, c.conv), new LinearLayout.LayoutParams(0, -2, 1));
        if (!c.app.isEmpty() && !c.app.equalsIgnoreCase(c.conv)) {
            TextView app = label(11, 0x59FFFFFF, Type.of(ctx, 400), 1, c.app);
            app.setMaxWidth(dp(96));
            LinearLayout.LayoutParams al = new LinearLayout.LayoutParams(-2, -2);
            al.leftMargin = c.conv.isEmpty() ? 0 : dp(8);
            head.addView(app, al);
        }
        if (head.getChildCount() > 0) words.addView(head, new LinearLayout.LayoutParams(-1, -2));
        List<String[]> lines = new ArrayList<>();
        for (String[] line : c.lines) if (!line[0].isEmpty() || !line[1].isEmpty()) lines.add(line);
        int n = lines.size();
        boolean folded = n > 3;
        for (int i = 0; i < n; i++) {
            if (folded && i > 0 && i < n - 1) continue;
            if (folded && i > 0) {
                words.addView(label(11, 0x59FFFFFF, Type.of(ctx, 400), 1,
                        "···  " + (n == 3 ? Tr.t("1 autre message") : String.format(Tr.t("%d autres messages"), n - 2))));
            }
            String[] line = lines.get(i);
            android.text.SpannableStringBuilder t = new android.text.SpannableStringBuilder();
            // Le nom de la personne une seule fois quand elle enchaîne.
            if (!line[0].isEmpty() && (folded || i == 0 || !line[0].equals(lines.get(i - 1)[0]))) {
                t.append(line[0]);
                t.setSpan(new android.text.style.ForegroundColorSpan(0xEBFFFFFF), 0, t.length(), 0);
                t.append("  ");
            }
            t.append(line[1]);
            boolean last = i == n - 1;
            words.addView(label(13, last ? 0xB8FFFFFF : 0x80FFFFFF, Type.of(ctx, 400), last ? 2 : 1, t));
        }
    }

    private static Drawable picture(Context ctx, StatusBarNotification sbn) {
        Icon large = sbn.getNotification().getLargeIcon();
        if (large != null) {
            Drawable d = large.loadDrawable(ctx);
            if (d != null) return d;
        }
        try {
            return ctx.getPackageManager().getApplicationIcon(sbn.getPackageName());
        } catch (android.content.pm.PackageManager.NameNotFoundException e) {
            return null;
        }
    }

    private Notification.Action replyAction() { return sbn == null ? null : replyAction(sbn); }

    private static Notification.Action replyAction(StatusBarNotification sbn) {
        Notification.Action[] actions = sbn.getNotification().actions;
        if (actions == null) return null;
        for (Notification.Action a : actions) {
            RemoteInput[] inputs = a.getRemoteInputs();
            if (inputs == null || a.actionIntent == null) continue;
            for (RemoteInput in : inputs) if (in.getAllowFreeFormInput()) return a;
        }
        return null;
    }

    private void answer(Notification.Action action) {
        if (action == null) return;
        typing = true;
        main.removeCallbacks(timeout);
        EditText field = new EditText(ctx);
        field.setHint(Tr.t("Répondre"));
        field.setTypeface(Type.of(ctx, 400));
        field.setHintTextColor(0x66FFFFFF);
        field.setTextColor(Color.WHITE);
        field.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        field.setSingleLine(true);
        field.setImeOptions(EditorInfo.IME_ACTION_SEND);
        field.setPadding(dp(14), dp(10), dp(14), dp(10));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(0x1AFFFFFF);
        bg.setCornerRadius(dp(14));
        field.setBackground(bg);
        field.setOnEditorActionListener((v, id, e) -> {
            String message = field.getText().toString().trim();
            if (message.isEmpty()) return true;
            Intent fill = new Intent();
            Bundle results = new Bundle();
            for (RemoteInput in : action.getRemoteInputs()) results.putCharSequence(in.getResultKey(), message);
            RemoteInput.addResultsToIntent(action.getRemoteInputs(), fill, results);
            try {
                action.actionIntent.send(ctx, 0, fill);
                taken = false;
            } catch (PendingIntent.CanceledException ex) {
                keep();
                android.widget.Toast.makeText(ctx, Tr.t("La réponse n'est pas partie"), android.widget.Toast.LENGTH_SHORT).show();
            }
            remove();
            return true;
        });
        LinearLayout.LayoutParams fl = new LinearLayout.LayoutParams(-1, -2);
        fl.topMargin = dp(10);
        card.addView(field, fl);
        if (inside != null) { inside.notifResized(); inside.notifTyping(true); }
        else {
            params.flags &= ~WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE;
            update();
        }
        field.requestFocus();
        main.postDelayed(() -> ctx.getSystemService(InputMethodManager.class).showSoftInput(field, 0), 250);
    }

    private void open() {
        history.remove(group);
        if (sbn == null) { openSame(); dismiss(); return; }
        PendingIntent intent = sbn.getNotification().contentIntent;
        if (intent != null) {
            try {
                if (Build.VERSION.SDK_INT >= 34) {
                    ActivityOptions options = ActivityOptions.makeBasic();
                    options.setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED);
                    intent.send(ctx, 0, null, null, null, null, options.toBundle());
                } else intent.send();
                taken = false;
            } catch (PendingIntent.CanceledException ignored) {
            }
        }
        keep();
        dismiss();
    }

    /** Une notification du Mac : on ouvre l'app du téléphone qui porte le même nom, si elle est installée. */
    private void openSame() {
        String wanted = content.app.trim().toLowerCase();
        if (wanted.length() < 2) return;
        android.content.pm.PackageManager pm = ctx.getPackageManager();
        android.content.Intent all = new android.content.Intent(android.content.Intent.ACTION_MAIN).addCategory(android.content.Intent.CATEGORY_LAUNCHER);
        String found = null;
        for (android.content.pm.ResolveInfo app : pm.queryIntentActivities(all, 0)) {
            String label = String.valueOf(app.loadLabel(pm)).trim().toLowerCase();
            if (label.equals(wanted)) { found = app.activityInfo.packageName; break; }
            if (found == null && (wanted.startsWith(label + " ") || label.startsWith(wanted + " "))) found = app.activityInfo.packageName;
        }
        android.content.Intent launch = found == null ? null : pm.getLaunchIntentForPackage(found);
        if (launch == null) return;
        PendingIntent chat = PhoneWatch.conversation(found, content.conv);
        if (chat != null) {
            try {
                if (Build.VERSION.SDK_INT >= 34) {
                    ActivityOptions options = ActivityOptions.makeBasic();
                    options.setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED);
                    chat.send(ctx, 0, null, null, null, null, options.toBundle());
                } else chat.send();
                return;
            } catch (PendingIntent.CanceledException ignored) {
            }
        }
        try {
            ctx.startActivity(launch.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK));
        } catch (RuntimeException ignored) {
        }
    }

    private NotificationListenerService listener() { return (NotificationListenerService) service; }

    /** La repose dans le volet des notifications, sans son ni bannière. */
    /**
     * La carte s'en va sans qu'on y ait touché. Mirror ne republie rien dans le volet : une copie à son nom faisait
     * doublon avec l'app d'origine. La notification reste dans la page « Notifications » de l'îlot.
     */
    private void keep() {
        taken = false;
        // Les copies posées par les anciennes versions partent avec leur canal.
        try {
            service.getSystemService(android.app.NotificationManager.class).deleteNotificationChannel("kept");
        } catch (RuntimeException ignored) {
        }
    }

    private void clear() {
        taken = false;
        if (sbn == null) return;
        forget(sbn.getKey());
        unrecord(sbn.getKey());
        tellGone(new JSONArray().put(sbn.getKey()));
        try {
            listener().cancelNotification(sbn.getKey());
        } catch (RuntimeException ignored) {
        }
    }

    private void show() {
        // Retirée d'Android d'abord : c'est ce qui fait partir sa bannière.
        taken = sbn != null && !quiet && takeFromPanel(sbn);
        Island island = RemoteService.islandNow();
        if (island != null) {
            host.removeView(card);
            card.setBackground(null);
            card.setMinimumHeight(0);
            card.setPadding(dp(18), island.notifTopPad(), dp(18), dp(16));
            if (island.showNotif(card)) {
                inside = island;
                attached = true;
                main.postDelayed(timeout, SHOWN_MS);
                return;
            }
            GradientDrawable bg = new GradientDrawable();
            bg.setColor(Color.BLACK);
            bg.setCornerRadius(dp(30));
            card.setBackground(bg);
            card.setMinimumHeight(dp(92));
            card.setPadding(dp(16), dp(14), dp(16), dp(14));
            FrameLayout.LayoutParams cl = new FrameLayout.LayoutParams(-1, -2);
            cl.leftMargin = cl.rightMargin = dp(8);
            host.addView(card, cl);
        }
        boolean above = ctx instanceof IslandService;
        params = new WindowManager.LayoutParams(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.WRAP_CONTENT,
                above ? WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY : WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
                        | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN | WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH,
                PixelFormat.TRANSLUCENT);
        params.gravity = Gravity.TOP;
        params.y = dp(6);
        params.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
        host.setPadding(0, dp(24), 0, dp(4));       // sous la caméra
        host.setOnTouchListener((v, e) -> {
            if (e.getAction() == MotionEvent.ACTION_OUTSIDE && typing) remove();
            return false;
        });
        try {
            wm.addView(host, params);
            attached = true;
        } catch (RuntimeException e) {
            current = null;
            keep();
            return;
        }
        card.setAlpha(0);
        card.setScaleX(.6f);
        card.setScaleY(.4f);
        card.post(() -> {
            card.setPivotX(card.getWidth() / 2f);
            card.setPivotY(0);
            card.animate().alpha(1).scaleX(1).scaleY(1).setDuration(420)
                    .setInterpolator(new android.view.animation.OvershootInterpolator(1.2f)).start();
        });
        main.postDelayed(timeout, SHOWN_MS);
    }

    private void update() {
        if (!attached) return;
        try {
            wm.updateViewLayout(host, params);
        } catch (RuntimeException ignored) {
        }
    }

    private void dismiss() {
        main.removeCallbacks(timeout);
        if (inside != null) { remove(); return; }
        card.animate().alpha(0).scaleX(.6f).scaleY(.4f).setDuration(220).start();
        main.postDelayed(this::remove, 240);
    }

    private void remove() {
        main.removeCallbacks(timeout);
        if (current == this) current = null;
        if (!attached) return;
        attached = false;
        if (inside != null) { inside.endNotif(card); return; }
        try {
            wm.removeView(host);
        } catch (RuntimeException ignored) {
        }
    }

    private TextView label(float sp, int color, Typeface face, int lines, CharSequence value) {
        TextView t = new TextView(ctx);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setTypeface(face);
        t.setMaxLines(lines);
        t.setEllipsize(TextUtils.TruncateAt.END);
        t.setText(value);
        return t;
    }

    private int dp(float v) { return Math.round(v * density); }
}
