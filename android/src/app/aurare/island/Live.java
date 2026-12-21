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
        android.app.Notification note;      // sa notification : textes et boutons de l'aperçu (voir LiveCard)
        boolean spin;                       // « Mirror travaille » : une roue à la place du texte
        LiveRules.Kind kind;            // null : un message bref (charge, silencieux…)
        String icon, text = "";
        int color;
        boolean slash;       // l'icône barrée (écouteurs déconnectés) : pas de mot, qui passait derrière la caméra
        long when;                      // compteur : l'heure de départ (ou de fin, s'il descend), en ms ; 0 : pas de compteur
        boolean down;
        PendingIntent open;             // ce qu'un toucher ouvre
        long posted;

        /** Dans combien de ms le chiffre change : à la seconde du compteur, pas à celle de l'horloge (sinon jusqu'à 1 s de retard). */
        long nextTick() {
            return LiveRules.nextTick(when, down, System.currentTimeMillis());
        }

        String label() {
            if (when == 0) return text;
            long ms = System.currentTimeMillis();
            return LiveRules.clock(down ? Math.max(when - ms, 0) / 1000 : (ms - when) / 1000);
        }
    }

    private static final int GREEN = 0xFF30D158, ORANGE = 0xFFFF9F0A, RED = 0xFFFF453A, BLUE = 0xFF0A84FF, YELLOW = 0xFFFFD60A, WHITE = 0xFFFFFFFF;
    private static final long FLASH_MS = 2600;

    private static final Handler main = new Handler(Looper.getMainLooper());
    private static final Map<String, Item> notes = new HashMap<>();      // par clé de notification
    private static Item torch, hotspot, flash, work, mic, camera;
    private static final java.util.Set<String> camerasBusy = new java.util.HashSet<>();
    private static long flashUntil;
    private static Context ctx;
    private static String torchId;
    private static final Runnable tell = () -> {
        Island island = RemoteService.islandNow();
        if (island != null) island.liveChanged();
    };

    static boolean enabled(Context c) {
        return c.getSharedPreferences("island", Context.MODE_PRIVATE).getBoolean("live.island", false);
    }

    /** Ce que la pilule doit montrer maintenant, ou `null`. */
    static Item current() {
        if (ctx == null || !enabled(ctx)) return null;
        if (work != null) return work;
        if (flash != null && SystemClock.elapsedRealtime() < flashUntil) return flash;
        Item best = null;
        for (Item i : notes.values()) if (best == null || i.kind.ordinal() < best.kind.ordinal() || (i.kind == best.kind && i.posted > best.posted)) best = i;
        if (best != null) return best;
        if (hotspot != null) return hotspot;
        Item privacy = find(LiveRules.Kind.MIC) != null ? find(LiveRules.Kind.MIC) : camera;
        return privacy != null ? privacy : torch;
    }

    private static void changed() {
        main.removeCallbacks(tell);
        main.post(tell);
    }

    private static void flash(String icon, String text, int color) { flash(icon, text, color, FLASH_MS); }

    private static void flash(String icon, String text, int color, long ms) {
        Item i = new Item();
        i.icon = icon;
        i.text = text;
        i.color = color;
        flash = i;
        flashUntil = SystemClock.elapsedRealtime() + ms;
        changed();
        main.postDelayed(tell, ms + 60);
    }

    /** Une roue dans la pilule pendant que Mirror fait quelque chose tout seul (voir OneUi). */
    static void working(boolean on) {
        work = null;
        if (on) {
            work = new Item();
            work.icon = "";
            work.color = WHITE;
            work.spin = true;
        }
        changed();
    }

    /** Ce qui est en cours de ce genre-là, ou `null` : l'aperçu ouvert se tient à jour avec. */
    static Item find(LiveRules.Kind kind) {
        if (kind == LiveRules.Kind.TORCH) return torch;
        if (kind == LiveRules.Kind.HOTSPOT) return hotspot;
        if (kind == LiveRules.Kind.CAMERA) return camera;
        if (kind == LiveRules.Kind.MIC) {
            // Un appel ou un enregistrement se sert du micro : le dire en plus serait redondant.
            for (Item i : notes.values()) if (i.kind == LiveRules.Kind.CALL || i.kind == LiveRules.Kind.RECORD) return null;
            return mic;
        }
        Item best = null;
        for (Item i : notes.values()) if (i.kind == kind && (best == null || i.posted > best.posted)) best = i;
        return best;
    }

    /** Tout ce qui est en cours, dans l'ordre de priorité : les pages de l'aperçu. */
    static java.util.List<LiveRules.Kind> kinds() {
        java.util.List<LiveRules.Kind> out = new java.util.ArrayList<>();
        for (LiveRules.Kind k : LiveRules.Kind.values()) if (k != LiveRules.Kind.MIC && k != LiveRules.Kind.CAMERA && find(k) != null) out.add(k);
        return out;
    }

    private static int torchLevel = 1;

    /** Combien de crans d'intensité la torche a (1 : pas de réglage). Android 13 et après, si le téléphone le permet. */
    static int torchSteps() {
        if (ctx == null || torchId == null || Build.VERSION.SDK_INT < 33) return 1;
        try {
            Integer max = ctx.getSystemService(CameraManager.class).getCameraCharacteristics(torchId)
                    .get(android.hardware.camera2.CameraCharacteristics.FLASH_INFO_STRENGTH_MAXIMUM_LEVEL);
            return max == null ? 1 : max;
        } catch (Exception e) { return 1; }
    }

    /** Le cran d'intensité actuel, de 1 à `torchSteps()`. */
    static int torchLevel() { return torchLevel; }

    static void setTorchLevel(int level) {
        if (ctx == null || torchId == null || Build.VERSION.SDK_INT < 33) return;
        try { ctx.getSystemService(CameraManager.class).turnOnTorchWithStrengthLevel(torchId, Math.max(1, Math.min(level, torchSteps()))); } catch (Exception ignored) { }
    }

    /** Une app du téléphone se sert (ou ne se sert plus) du micro : voir MicWatch. */
    static void mic(boolean on) {
        if (ctx == null) return;
        if (!on) mic = null;
        else if (mic == null) mic = privacy(LiveRules.Kind.MIC, "sym_mic_fill", ORANGE);
        changed();
    }

    /** Micro et caméra : un simple témoin dans la pilule, sans page (un toucher ouvre le lecteur, comme sur iPhone). */
    private static Item privacy(LiveRules.Kind kind, String icon, int color) {
        Item i = new Item();
        i.kind = kind;
        i.icon = icon;
        i.color = color;
        i.posted = System.currentTimeMillis();
        return i;
    }

    private static final CameraManager.AvailabilityCallback eye = new CameraManager.AvailabilityCallback() {
        @Override public void onCameraUnavailable(String id) { camerasBusy.add(id); look(); }
        @Override public void onCameraAvailable(String id) { camerasBusy.remove(id); look(); }

        private void look() {
            boolean on = !camerasBusy.isEmpty();
            if (on == (camera != null)) return;
            camera = on ? privacy(LiveRules.Kind.CAMERA, "sym_video_fill", GREEN) : null;
            changed();
        }
    };

    static void setTorch(boolean on) {
        if (ctx == null || torchId == null) return;
        try { ctx.getSystemService(CameraManager.class).setTorchMode(torchId, on); } catch (Exception ignored) { }
    }

    /** Un bouton de l'aperçu : celui de la notification, ou « ouvrir l'app ». */
    static void send(PendingIntent intent) {
        if (intent == null || ctx == null) return;
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                android.app.ActivityOptions options = android.app.ActivityOptions.makeBasic();
                options.setPendingIntentBackgroundActivityStartMode(android.app.ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED);
                intent.send(ctx, 0, null, null, null, null, options.toBundle());
            } else intent.send();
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
        Item gone = sbn == null ? null : notes.remove(sbn.getKey());
        if (gone == null) return;
        // Un trajet qui se termine à destination : un petit mot de fin, avant que la pilule disparaisse.
        if (gone.kind == LiveRules.Kind.NAVIGATION && arrived(gone)) flash("sym_location_north_fill", Tr.t("Arrivé"), BLUE, 5000);
        changed();
    }

    private static boolean arrived(Item nav) {
        if (nav.note == null) return false;
        String words = nav.note.extras.getCharSequence(Notification.EXTRA_TITLE) + " " + nav.note.extras.getCharSequence(Notification.EXTRA_TEXT);
        if (words.toLowerCase(java.util.Locale.ROOT).matches("(?s).*(arriv|destination|you.?ve reached|vous y êtes).*")) return true;
        String d = LiveRules.distance(words);
        return d.endsWith(" m") && Double.parseDouble(d.substring(0, d.length() - 2).replace(',', '.')) <= 150;
    }

    private static void read(StatusBarNotification sbn) {
        Notification n = sbn.getNotification();
        android.os.Bundle x = n.extras;
        boolean chrono = x.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER), down = x.getBoolean(Notification.EXTRA_CHRONOMETER_COUNT_DOWN);
        LiveRules.Kind kind = LiveRules.of(sbn.getPackageName(), n.category, n.getChannelId(), sbn.isOngoing(), chrono, down,
                x.containsKey(Notification.EXTRA_MEDIA_SESSION));
        // Le « résumé » d'un groupe (Samsung en met un sur son minuteur) n'a ni temps ni boutons : c'est sa voisine qu'on veut.
        if (kind == null || (n.flags & Notification.FLAG_GROUP_SUMMARY) != 0) { notes.remove(sbn.getKey()); return; }
        Item i = new Item();
        i.kind = kind;
        i.open = n.contentIntent != null ? n.contentIntent : n.fullScreenIntent;
        i.posted = sbn.getPostTime();
        i.note = n;
        if (chrono && n.when > 0) { i.when = n.when; i.down = down; }
        else if (kind == LiveRules.Kind.TIMER || kind == LiveRules.Kind.STOPWATCH) samsungClock(i, n);
        String sort = n.getSortKey();
        long left = kind == LiveRules.Kind.TIMER ? LiveRules.timerLeft(sort) : -1;
        if (left >= 0 && i.when == 0) {
            if (sort.contains("RUNNING") && n.when > 0) { i.when = n.when + left * 1000; i.down = true; }
            else i.text = LiveRules.clock(left);            // en pause : le temps qui reste, figé
        }
        switch (kind) {
            case CALL: i.icon = "sym_phone_fill"; i.color = GREEN; break;
            case ALARM:
                i.icon = "sym_timer";
                i.color = RED;
                CharSequence ring = x.getCharSequence(Notification.EXTRA_TITLE);
                i.text = ring == null || String.valueOf(ring).matches("(?i)minuteur|timer") ? Tr.t("Terminé") : ring.toString();
                break;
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

    /** L'Horloge de Samsung ne déclare pas son compteur : il est dans la petite vue qu'elle prépare pour le Now Bar. */
    private static void samsungClock(Item i, Notification n) {
        if (ctx == null) return;
        android.os.Parcelable p = n.extras.getParcelable("android.ongoingActivityNoti.chronometerRemoteView");
        if (!(p instanceof android.widget.RemoteViews)) return;
        try {
            android.widget.Chronometer c = chronometerIn(((android.widget.RemoteViews) p).apply(ctx, new android.widget.FrameLayout(ctx)));
            if (c == null) return;
            boolean paused = false;
            if (n.actions != null) for (Notification.Action a : n.actions)
                if (String.valueOf(a.title).matches("(?i)reprendre|resume")) paused = true;
            long ahead = c.getBase() - SystemClock.elapsedRealtime();
            if (paused) i.text = String.valueOf(c.getText());
            else {
                i.when = System.currentTimeMillis() + ahead;
                i.down = i.kind == LiveRules.Kind.TIMER;
            }
        } catch (RuntimeException ignored) {
        }
    }

    private static android.widget.Chronometer chronometerIn(android.view.View v) {
        if (v instanceof android.widget.Chronometer) return (android.widget.Chronometer) v;
        if (!(v instanceof android.view.ViewGroup)) return null;
        android.view.ViewGroup g = (android.view.ViewGroup) v;
        for (int k = 0; k < g.getChildCount(); k++) {
            android.widget.Chronometer c = chronometerIn(g.getChildAt(k));
            if (c != null) return c;
        }
        return null;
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

        @Override public void onTorchStrengthLevelChanged(String id, int level) {
            if (!id.equals(torchId)) return;
            torchLevel = level;
            changed();
        }
    };

    /**
     * Le niveau de batterie d'écouteurs Bluetooth (0 à 100), ou -1 s'il n'est pas connu. Android le garde depuis ce que les
     * écouteurs annoncent (HFP, ou le service batterie du Bluetooth basse consommation) ; la méthode n'est pas publique
     * dans le SDK, on l'appelle donc par son nom, et sans l'autorisation « appareils à proximité » on n'a rien.
     */
    static int earLevel(String address) {
        if (ctx == null || address == null || address.isEmpty()) return -1;
        if (Build.VERSION.SDK_INT >= 31 && ctx.checkSelfPermission("android.permission.BLUETOOTH_CONNECT") != android.content.pm.PackageManager.PERMISSION_GRANTED) return -1;
        try {
            android.bluetooth.BluetoothDevice device = ctx.getSystemService(android.bluetooth.BluetoothManager.class).getAdapter().getRemoteDevice(address);
            Object level = android.bluetooth.BluetoothDevice.class.getMethod("getBatteryLevel").invoke(device);
            return level instanceof Integer && (Integer) level >= 0 && (Integer) level <= 100 ? (Integer) level : -1;
        } catch (Exception e) {
            return -1;
        }
    }

    /** Des écouteurs Bluetooth branchés à ce téléphone : leur nom, leur niveau (-1 : Android ne le sait pas). `null` : aucun. */
    static final class Ears {
        String name, address;
        int level = -1;
    }

    static Ears earsNow() {
        if (ctx == null) return null;
        for (AudioDeviceInfo d : ctx.getSystemService(AudioManager.class).getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
            int t = d.getType();
            if (t != AudioDeviceInfo.TYPE_BLUETOOTH_A2DP && t != AudioDeviceInfo.TYPE_BLE_HEADSET) continue;
            Ears e = new Ears();
            e.name = String.valueOf(d.getProductName());
            e.address = d.getAddress();
            e.level = earLevel(e.address);
            return e;
        }
        return null;
    }

    private static boolean earsKnown;
    private static final AudioDeviceCallback ears = new AudioDeviceCallback() {
        /** Des écouteurs qui se déconnectent : la pilule réapparaît un instant avec « Déconnectés », le même fondu que partout. */
        @Override public void onAudioDevicesRemoved(AudioDeviceInfo[] removed) {
            if (!earsKnown) return;
            for (AudioDeviceInfo d : removed) {
                int t = d.getType();
                if (!d.isSink() || !(t == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || t == AudioDeviceInfo.TYPE_BLE_HEADSET)) continue;
                flash("sym_headphones", "", 0xFFFF453A, 3000);
                if (flash != null) flash.slash = true;
                return;
            }
        }

        @Override public void onAudioDevicesAdded(AudioDeviceInfo[] added) {
            if (!earsKnown) { earsKnown = true; return; }      // le premier appel liste ce qui était déjà branché
            for (AudioDeviceInfo d : added) {
                int t = d.getType();
                if (!d.isSink() || !(t == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || t == AudioDeviceInfo.TYPE_BLE_HEADSET
                        || t == AudioDeviceInfo.TYPE_WIRED_HEADPHONES || t == AudioDeviceInfo.TYPE_WIRED_HEADSET || t == AudioDeviceInfo.TYPE_USB_HEADSET)) continue;
                String name = String.valueOf(d.getProductName());
                if (name.equals(Build.MODEL)) name = "";
                final String shortName = name.length() > 9 ? name.substring(0, 8).trim() + "…" : name, address = d.getAddress();
                boolean bluetooth = t == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || t == AudioDeviceInfo.TYPE_BLE_HEADSET;
                int level = bluetooth ? earLevel(address) : -1;
                flash("sym_headphones", level >= 0 ? level + " %" : shortName, WHITE, 4000);
                // Les écouteurs donnent souvent leur niveau une ou deux secondes après s'être connectés.
                if (bluetooth && level < 0) main.postDelayed(() -> {
                    int late = earLevel(address);
                    if (late >= 0 && flash != null && SystemClock.elapsedRealtime() < flashUntil) flash("sym_headphones", late + " %", WHITE, 3000);
                }, 1800);
                return;
            }
        }
    };

    /** Les écouteurs système (lampe, caméra, écouteurs, charge…) ne tournent que si les activités sont allumées : éteintes, rien ne réveille l'appli. */
    static void sync(Context context) {
        if (enabled(context)) start(context); else stop();
    }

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
        ctx.getSystemService(CameraManager.class).registerAvailabilityCallback(eye, main);
        PhoneWatch.scanLive();
    }

    static void stop() {
        if (ctx == null) return;
        try { ctx.unregisterReceiver(system); } catch (RuntimeException ignored) { }
        ctx.getSystemService(CameraManager.class).unregisterTorchCallback(lamp);
        ctx.getSystemService(AudioManager.class).unregisterAudioDeviceCallback(ears);
        ctx.getSystemService(CameraManager.class).unregisterAvailabilityCallback(eye);
        ctx = null;
        torch = hotspot = flash = work = mic = camera = null;
        camerasBusy.clear();
        earsKnown = false;
        notes.clear();
    }
}
