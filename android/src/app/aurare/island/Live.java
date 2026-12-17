package app.aurare.island;

import android.app.Notification;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.hardware.camera2.CameraManager;
import android.media.AudioDeviceCallback;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.service.notification.StatusBarNotification;
import java.util.HashMap;
import java.util.Map;

/**
 * Ce qui se passe sur le téléphone, pour la pilule : appel, minuteur, chrono, enregistrement, GPS, partage de
 * connexion, lampe torche (tant que ça dure), et charge, silencieux, écouteurs (quelques secondes).
 * Tout est lu sur place et ne quitte pas le téléphone. Les règles de tri sont dans LiveRules.
 */
final class Live {
    private Live() { }

    /** Une chose à montrer dans la pilule : une icône à gauche de la caméra, quelques caractères à droite. */
    static final class Item {
        LiveRules.Kind kind;            // null : un message bref (charge, silencieux…)
        String icon, text = "";
        int color;
        long when;                      // compteur : l'heure de départ (ou de fin, s'il descend), en ms ; 0 : pas de compteur
        boolean down;
        PendingIntent open;             // ce qu'un toucher ouvre
        long posted;

        String label() {
            if (when == 0) return text;
            long ms = System.currentTimeMillis();
            return LiveRules.clock(down ? (when - ms + 999) / 1000 : (ms - when) / 1000);
        }
    }

    private static final int GREEN = 0xFF30D158, ORANGE = 0xFFFF9F0A, RED = 0xFFFF453A, BLUE = 0xFF0A84FF, YELLOW = 0xFFFFD60A, WHITE = 0xFFFFFFFF;
    private static final long FLASH_MS = 2600;

    private static final Handler main = new Handler(Looper.getMainLooper());
    private static final Map<String, Item> notes = new HashMap<>();      // par clé de notification
    private static Item torch, hotspot, flash;
    private static long flashUntil;
    private static Context ctx;
    private static String torchId;
    private static final Runnable tell = () -> {
        Island island = RemoteService.islandNow();
        if (island != null) island.liveChanged();
    };

    static boolean enabled(Context c) {
        return c.getSharedPreferences("island", Context.MODE_PRIVATE).getBoolean("live.island", true);
    }

    /** Ce que la pilule doit montrer maintenant, ou `null`. */
    static Item current() {
        if (ctx == null || !enabled(ctx)) return null;
        if (flash != null && SystemClock.elapsedRealtime() < flashUntil) return flash;
        Item best = null;
        for (Item i : notes.values()) if (best == null || i.kind.ordinal() < best.kind.ordinal() || (i.kind == best.kind && i.posted > best.posted)) best = i;
        if (best != null) return best;
        return hotspot != null ? hotspot : torch;
    }

    private static void changed() {
        main.removeCallbacks(tell);
        main.post(tell);
    }

    private static void flash(String icon, String text, int color) {
        Item i = new Item();
        i.icon = icon;
        i.text = text;
        i.color = color;
        flash = i;
        flashUntil = SystemClock.elapsedRealtime() + FLASH_MS;
        changed();
        main.postDelayed(tell, FLASH_MS + 60);
    }

    /** Toucher la pilule : la torche s'éteint, le reste ouvre son app. */
    static void tap(Item item) {
        if (item == null) return;
        if (item.kind == LiveRules.Kind.TORCH) {
            try { ctx.getSystemService(CameraManager.class).setTorchMode(torchId, false); } catch (Exception ignored) { }
            return;
        }
        if (item.open == null) return;
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                android.app.ActivityOptions options = android.app.ActivityOptions.makeBasic();
                options.setPendingIntentBackgroundActivityStartMode(android.app.ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED);
                item.open.send(ctx, 0, null, null, null, null, options.toBundle());
            } else item.open.send();
        } catch (PendingIntent.CanceledException ignored) {
        }
    }

    // --- Les notifications en cours (données par PhoneWatch) ---------------------------------------

    static void scan(StatusBarNotification[] all) {
        notes.clear();
        if (all != null) for (StatusBarNotification sbn : all) read(sbn);
        changed();
    }

    static void posted(StatusBarNotification sbn) {
        boolean had = notes.containsKey(sbn.getKey());
        read(sbn);
        if (had || notes.containsKey(sbn.getKey())) changed();
    }

    static void removed(StatusBarNotification sbn) {
        if (sbn != null && notes.remove(sbn.getKey()) != null) changed();
    }

    private static void read(StatusBarNotification sbn) {
        Notification n = sbn.getNotification();
        android.os.Bundle x = n.extras;
        boolean chrono = x.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER), down = x.getBoolean(Notification.EXTRA_CHRONOMETER_COUNT_DOWN);
        LiveRules.Kind kind = LiveRules.of(sbn.getPackageName(), n.category, n.getChannelId(), sbn.isOngoing(), chrono, down,
                x.containsKey(Notification.EXTRA_MEDIA_SESSION));
        if (kind == null) { notes.remove(sbn.getKey()); return; }
        Item i = new Item();
        i.kind = kind;
        i.open = n.contentIntent != null ? n.contentIntent : n.fullScreenIntent;
        i.posted = sbn.getPostTime();
        if (chrono && n.when > 0) { i.when = n.when; i.down = down; }
        String sort = n.getSortKey();
        long left = kind == LiveRules.Kind.TIMER ? LiveRules.timerLeft(sort) : -1;
        if (left >= 0 && i.when == 0) {
            if (sort.contains("RUNNING") && n.when > 0) { i.when = n.when + left * 1000; i.down = true; }
            else i.text = LiveRules.clock(left);            // en pause : le temps qui reste, figé
        }
        switch (kind) {
            case CALL: i.icon = "sym_phone_fill"; i.color = GREEN; break;
            case TIMER: i.icon = "sym_timer"; i.color = ORANGE; break;
            case STOPWATCH: i.icon = "sym_stopwatch_fill"; i.color = ORANGE; break;
            case RECORD: i.icon = "sym_record_circle"; i.color = RED; break;
            default:
                i.icon = "sym_location_north_fill";
                i.color = BLUE;
                i.text = LiveRules.distance(x.getCharSequence(Notification.EXTRA_TITLE) + " " + x.getCharSequence(Notification.EXTRA_TEXT));
        }
        notes.put(sbn.getKey(), i);
    }

    // --- Ce que le système annonce sans notification ------------------------------------------------

    private static boolean plugged;
    private static final BroadcastReceiver system = new BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent intent) {
            String action = String.valueOf(intent.getAction());
            if (action.equals(Intent.ACTION_POWER_CONNECTED)) {
                int level = c.getSystemService(BatteryManager.class).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY);
                flash("sym_bolt_fill", level + " %", GREEN);
            } else if (action.equals(AudioManager.RINGER_MODE_CHANGED_ACTION)) {
                if (isInitialStickyBroadcast()) return;
                int mode = intent.getIntExtra(AudioManager.EXTRA_RINGER_MODE, AudioManager.RINGER_MODE_NORMAL);
                if (mode == AudioManager.RINGER_MODE_SILENT) flash("sym_bell_slash_fill", Tr.t("Silence"), RED);
                else if (mode == AudioManager.RINGER_MODE_VIBRATE) flash("sym_iphone_radiowaves_left_and_right", Tr.t("Vibreur"), WHITE);
                else flash("sym_bell_fill", Tr.t("Sonnerie"), WHITE);
            } else {
                boolean on = intent.getIntExtra("wifi_state", 0) == 13;      // 13 : point d'accès allumé
                if (on == (hotspot != null)) return;
                if (on) {
                    hotspot = new Item();
                    hotspot.kind = LiveRules.Kind.HOTSPOT;
                    hotspot.icon = "sym_personalhotspot";
                    hotspot.color = GREEN;
                    hotspot.open = PendingIntent.getActivity(c, 6, new Intent(android.provider.Settings.ACTION_WIRELESS_SETTINGS)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE);
                } else hotspot = null;
                changed();
            }
        }
    };

    private static final CameraManager.TorchCallback lamp = new CameraManager.TorchCallback() {
        @Override public void onTorchModeChanged(String id, boolean on) {
            if (on) {
                torchId = id;
                torch = new Item();
                torch.kind = LiveRules.Kind.TORCH;
                torch.icon = "sym_flashlight_on_fill";
                torch.color = YELLOW;
                torch.text = "On";
            } else if (id.equals(torchId)) torch = null;
            else return;
            changed();
        }
    };

    private static boolean earsKnown;
    private static final AudioDeviceCallback ears = new AudioDeviceCallback() {
        @Override public void onAudioDevicesAdded(AudioDeviceInfo[] added) {
            if (!earsKnown) { earsKnown = true; return; }      // le premier appel liste ce qui était déjà branché
            for (AudioDeviceInfo d : added) {
                int t = d.getType();
                if (!d.isSink() || !(t == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || t == AudioDeviceInfo.TYPE_BLE_HEADSET
                        || t == AudioDeviceInfo.TYPE_WIRED_HEADPHONES || t == AudioDeviceInfo.TYPE_WIRED_HEADSET || t == AudioDeviceInfo.TYPE_USB_HEADSET)) continue;
                String name = String.valueOf(d.getProductName());
                if (name.equals(Build.MODEL)) name = "";
                flash("sym_headphones", name.length() > 9 ? name.substring(0, 8).trim() + "…" : name, WHITE);
                return;
            }
        }
    };

    static void start(Context context) {
        if (ctx != null) return;
        ctx = context.getApplicationContext();
        IntentFilter f = new IntentFilter(Intent.ACTION_POWER_CONNECTED);
        f.addAction(AudioManager.RINGER_MODE_CHANGED_ACTION);
        f.addAction("android.net.wifi.WIFI_AP_STATE_CHANGED");
        if (Build.VERSION.SDK_INT >= 33) ctx.registerReceiver(system, f, Context.RECEIVER_EXPORTED);
        else ctx.registerReceiver(system, f);
        ctx.getSystemService(CameraManager.class).registerTorchCallback(lamp, main);
        ctx.getSystemService(AudioManager.class).registerAudioDeviceCallback(ears, main);
        PhoneWatch.scanLive();
    }

    static void stop() {
        if (ctx == null) return;
        try { ctx.unregisterReceiver(system); } catch (RuntimeException ignored) { }
        ctx.getSystemService(CameraManager.class).unregisterTorchCallback(lamp);
        ctx.getSystemService(AudioManager.class).unregisterAudioDeviceCallback(ears);
        ctx = null;
        torch = hotspot = flash = null;
        earsKnown = false;
        notes.clear();
    }
}
