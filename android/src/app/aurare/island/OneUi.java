package app.aurare.island;

import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.Toast;

import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/**
 * « Remplacer l'affichage d'Android » (Samsung) : ne plus voir deux fois la torche, le minuteur, Maps…
 *
 * Deux moyens, selon ce que One UI permet :
 *  - la torche : sa notification est mise en sourdine tant que l'option est activée. Aucun réglage touché,
 *    et ça tombe tout seul si Mirror est désinstallée ;
 *  - Horloge, Maps, dictaphone, lecteur : One UI a un interrupteur par app (« Contenu dynamique »). On ouvre
 *    cette page et on coupe ceux qui sont activés, en notant lesquels : désactiver l'option rallume ceux-là seulement.
 */
final class OneUi {
    private OneUi() { }

    private static final String PACKAGE = "com.samsung.android.app.aodservice";
    /** Les lignes de la page « Contenu dynamique » qui font doublon avec Mirror, en français et en anglais. */
    private static final Set<String> ROWS = new HashSet<>(Arrays.asList(
            "Horloge", "Clock", "Maps", "Enregistreur vocal", "Voice Recorder", "Lecteur multimédia", "Media player"));

    private static SharedPreferences prefs(Context c) { return c.getSharedPreferences("island", Context.MODE_PRIVATE); }

    static boolean on(Context c) { return prefs(c).getBoolean("replace.system", false); }

    // --- La torche ---------------------------------------------------------------------------------

    /** Une notification arrive (ou existait déjà) : celle de la torche de One UI part en sourdine. */
    static void posted(NotificationListenerService listener, StatusBarNotification sbn) {
        if (!on(listener) || !torch(sbn) || !Live.enabled(listener) || !Island.allowed(listener)) return;
        try { listener.snoozeNotification(sbn.getKey(), 6 * 3600_000L); } catch (RuntimeException ignored) { }
    }

    private static boolean torch(StatusBarNotification sbn) {
        return "com.android.systemui".equals(sbn.getPackageName()) && "Flashlight".equals(sbn.getTag());
    }

    /** L'option vient de changer : la torche est peut-être déjà allumée. */
    private static void torchNow() {
        NotificationListenerService listener = PhoneWatch.listener();
        if (listener == null) return;
        try {
            if (on(listener)) for (StatusBarNotification sbn : listener.getActiveNotifications()) posted(listener, sbn);
            else for (StatusBarNotification sbn : listener.getSnoozedNotifications())
                if (torch(sbn)) listener.snoozeNotification(sbn.getKey(), 1);
        } catch (RuntimeException ignored) {
        }
    }

    // --- L'interrupteur, depuis les réglages de Mirror ----------------------------------------------

    private static boolean running;

    static void toggle(Context c) {
        Handler main = new Handler(Looper.getMainLooper());
        main.post(() -> {
            IslandService service = IslandService.instance;
            if (running) return;
            if (service == null || PhoneWatch.listener() == null) {
                say(c, "Active d'abord « Îlot au-dessus de la barre d'état » et « Lire ce que joue le téléphone »");
                return;
            }
            running = true;
            new Run(service, !on(c), main).start();
        });
    }

    private static void say(Context c, String french) {
        Toast.makeText(c, Tr.t(french), Toast.LENGTH_LONG).show();
    }

    /** Un passage dans la page de One UI : on regarde, on touche ce qui doit l'être, on défile, jusqu'en bas. */
    private static final class Run implements Runnable {
        final IslandService service;
        final boolean replace;
        final Handler main;
        final Set<String> ours;               // les lignes que Mirror a coupées
        long until;
        int ends;
        boolean seen;

        Run(IslandService service, boolean replace, Handler main) {
            this.service = service;
            this.replace = replace;
            this.main = main;
            ours = new HashSet<>(prefs(service).getStringSet("replace.rows", new HashSet<>()));
        }

        void start() {
            if (!replace && ours.isEmpty()) { finish(true); return; }
            try {
                service.startActivity(new Intent("com.samsung.settings.NowBarLiveNotificationSettings").setPackage(PACKAGE)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK));
            } catch (RuntimeException e) {
                // Pas de « Contenu dynamique » sur cette version de One UI : il reste la torche.
                finish(true);
                return;
            }
            Live.working(true);
            service.listen(true);        // sans ça, Android nous rend une page figée : rien ne bouge après un défilement
            until = SystemClock.elapsedRealtime() + 40_000;
            main.postDelayed(this, 1500);
        }

        @Override public void run() {
            if (SystemClock.elapsedRealtime() > until) { finish(false); return; }
            if (android.os.Build.VERSION.SDK_INT >= 33) service.clearCache();
            AccessibilityNodeInfo root = service.getRootInActiveWindow();
            if (root == null || !PACKAGE.contentEquals(String.valueOf(root.getPackageName()))) { main.postDelayed(this, 500); return; }
            boolean clicked = false;
            for (String name : ROWS) {
                if (!replace && !ours.contains(name)) continue;
                List<AccessibilityNodeInfo> hits = root.findAccessibilityNodeInfosByText(name);
                for (AccessibilityNodeInfo n : hits) {
                    if (!n.isCheckable() || !n.isVisibleToUser() || !name.contentEquals(String.valueOf(n.getContentDescription()))) continue;
                    seen = true;
                    if (n.isChecked() != replace) continue;            // déjà comme on le veut
                    if (!n.performAction(AccessibilityNodeInfo.ACTION_CLICK)) continue;
                    clicked = true;
                    if (replace) {
                        // Noté tout de suite : même interrompu au milieu, on saura quoi rallumer.
                        ours.add(name);
                        prefs(service).edit().putStringSet("replace.rows", new HashSet<>(ours)).apply();
                    }
                }
            }
            if (clicked) { ends = 0; main.postDelayed(this, 700); return; }
            AccessibilityNodeInfo list = scrollable(root);
            if (list != null && list.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)) ends = 0;
            else ends++;
            if (ends >= 3) { finish(seen); return; }
            main.postDelayed(this, 700);
        }

        AccessibilityNodeInfo scrollable(AccessibilityNodeInfo node) {
            if (node == null) return null;
            // La liste elle-même, pas l'en-tête qui se replie (défilable lui aussi) : la plus profonde.
            for (int i = 0; i < node.getChildCount(); i++) {
                AccessibilityNodeInfo found = scrollable(node.getChild(i));
                if (found != null) return found;
            }
            return node.isScrollable() ? node : null;
        }

        void finish(boolean ok) {
            running = false;
            service.listen(false);
            Live.working(false);
            SharedPreferences.Editor edit = prefs(service).edit();
            if (replace) edit.putBoolean("replace.system", ok);
            else if (ok) edit.putBoolean("replace.system", false).remove("replace.rows");
            edit.apply();
            torchNow();
            say(service, !ok ? "Je n'ai pas pu finir. Réessaie, sans toucher l'écran le temps que ça se fasse."
                    : replace ? "C'est fait : Mirror remplace l'affichage d'Android" : "C'est remis comme avant");
            try {
                service.startActivity(new Intent(service, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            } catch (RuntimeException ignored) {
            }
        }
    }
}
