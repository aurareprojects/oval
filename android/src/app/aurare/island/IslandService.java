package app.aurare.island;

import android.accessibilityservice.AccessibilityService;
import android.content.Context;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.RectF;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;

import java.util.List;

/**
 * Sert d'abord à poser l'îlot AU-DESSUS de la barre d'état, où une fenêtre ordinaire ne reçoit
 * pas les touchers. Android le relance tout seul au démarrage du téléphone.
 *
 * Il sert aussi au « guidage » : quand la personne touche « Îlot du système » dans les réglages de
 * Mirror, on ouvre les Réglages du téléphone et on entoure la ligne à toucher. On ne lit l'écran
 * que pendant ce guidage (3 minutes au plus) et seulement dans l'appli Réglages. Rien n'est gardé.
 */
public class IslandService extends AccessibilityService {
    static volatile IslandService instance;

    /** Titres à chercher, du plus important au moins important (minuscules). Vide = pas de guidage. */
    private String[] guide = new String[0];
    private long guideUntil;
    private View frame;
    private final RectF target = new RectF();
    private final Handler main = new Handler(Looper.getMainLooper());

    @Override protected void onServiceConnected() {
        instance = this;
        // Se souvenir que le service a tourné : s'il disparaît ensuite sans qu'on l'ait coupé, Samsung l'a arrêté (voir MainActivity.Bridge.info).
        getSharedPreferences("island", MODE_PRIVATE).edit().putBoolean("access.was", true).putBoolean("access.mute", false).apply();
        // Au démarrage du téléphone : relancer la liaison avec le Mac, si le téléphone est appairé.
        try {
            if (getSharedPreferences("island", MODE_PRIVATE).getString("token", null) != null)
                startForegroundService(new Intent(this, RemoteService.class));
        } catch (RuntimeException ignored) {
        }
        RemoteService.islandContextChanged();
        AccessAlert.sync(this);      // il est revenu : la notification « îlot coupé » s'efface
        // L'utilisateur vient d'allumer Mirror depuis « Dernière étape » : Android le laisse dans ses réglages, on le ramène dans l'appli.
        android.content.SharedPreferences prefs = getSharedPreferences("island", MODE_PRIVATE);
        if (prefs.getBoolean("setup.pending", false)) {
            prefs.edit().putBoolean("setup.pending", false).apply();
            try {
                startActivity(new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_REORDER_TO_FRONT));
            } catch (RuntimeException ignored) {
            }
        }
    }

    /** Lance le guidage : entoure la première ligne dont le titre contient un de ces mots. */
    static void startGuide(String... words) {
        IslandService s = instance;
        if (s == null) return;
        s.main.post(() -> {
            s.guide = words;
            s.listen(true);
            s.guideUntil = System.currentTimeMillis() + 3 * 60_000;
            s.main.removeCallbacks(s.expire);
            s.main.postDelayed(s.expire, 3 * 60_000);
        });
    }

    static void stopGuide() {
        IslandService s = instance;
        if (s != null) s.main.post(s::endGuide);
    }

    private final Runnable expire = this::endGuide;

    /** Pendant le guidage (et le réglage de One UI, voir OneUi) seulement : écouter aussi le contenu des fenêtres (défilement, changement de page). */
    void listen(boolean content) {
        android.accessibilityservice.AccessibilityServiceInfo info = getServiceInfo();
        if (info == null) return;
        int base = AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED | AccessibilityEvent.TYPE_WINDOWS_CHANGED;
        info.eventTypes = content
                ? base | AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED | AccessibilityEvent.TYPE_VIEW_SCROLLED
                : base;
        // Les interrupteurs de One UI ne se déclarent pas « importants » : sans ça on ne les voit pas.
        int hidden = android.accessibilityservice.AccessibilityServiceInfo.FLAG_INCLUDE_NOT_IMPORTANT_VIEWS;
        info.flags = content ? info.flags | hidden : info.flags & ~hidden;
        setServiceInfo(info);
    }

    private void endGuide() {
        if (guide.length > 0) listen(false);
        guide = new String[0];
        main.removeCallbacks(expire);
        hideFrame();
    }

    private boolean covered;
    private final Runnable shadeAgain = () -> checkShade(false);

    private void checkShade() { checkShade(true); }

    @Override public void onConfigurationChanged(android.content.res.Configuration config) {
        super.onConfigurationChanged(config);
        checkShade(false);
    }

    /**
     * Le volet des notifications (ou l'écran de verrouillage) est une fenêtre du système qui couvre une grande
     * partie de l'écran : l'îlot, posé au-dessus de tout, doit alors s'effacer au lieu de le recouvrir.
     */
    private void checkShade(boolean again) {
        // Pris en pleine animation (déverrouillage, volet qui remonte), le résultat est faux et rien ne le corrigerait : on repasse.
        if (again) { main.removeCallbacks(shadeAgain); main.postDelayed(shadeAgain, 700); }
        boolean now = false;
        try {
            List<android.view.accessibility.AccessibilityWindowInfo> windows = getWindows();
            int screenH = getResources().getDisplayMetrics().heightPixels;
            Rect r = new Rect();
            for (android.view.accessibility.AccessibilityWindowInfo w : windows) {
                if (w.getType() != android.view.accessibility.AccessibilityWindowInfo.TYPE_SYSTEM) continue;
                AccessibilityNodeInfo root = w.getRoot();
                if (root == null) continue;
                CharSequence pkg = root.getPackageName();
                root.recycle();
                if (pkg == null || !pkg.toString().equals("com.android.systemui")) continue;
                w.getBoundsInScreen(r);
                if (r.height() > screenH * 0.4f) { now = true; break; }
            }
        } catch (RuntimeException ignored) {
        }
        // L'écran de verrouillage est lui aussi une fenêtre du système en plein écran : là, l'îlot reste.
        if (now && getSystemService(android.app.KeyguardManager.class).isKeyguardLocked()
                && getSystemService(android.os.PowerManager.class).isInteractive()) now = false;
        // Une vidéo en plein écran se regarde à l'horizontale : l'îlot s'efface (il gênerait l'image), comme sur le Mac.
        if (!now && getResources().getConfiguration().orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE
                && getSystemService(android.os.PowerManager.class).isInteractive()
                && !getSystemService(android.app.KeyguardManager.class).isKeyguardLocked()) now = true;
        if (now == covered) return;
        covered = now;
        RemoteService.islandCovered(now);
    }

    /**
     * Un bouton de volume : l'îlot passe sous les fenêtres du système AVANT qu'Android dessine sa barre (attendre
     * l'annonce du volume la laissait apparaître derrière lui). La touche n'est jamais retenue.
     */
    @Override protected boolean onKeyEvent(android.view.KeyEvent event) {
        int code = event.getKeyCode();
        if (code != android.view.KeyEvent.KEYCODE_VOLUME_UP && code != android.view.KeyEvent.KEYCODE_VOLUME_DOWN) return false;
        int way = code == android.view.KeyEvent.KEYCODE_VOLUME_UP ? 1 : -1;
        if (event.getAction() == android.view.KeyEvent.ACTION_UP) {
            main.removeCallbacks(volumeRepeat);
            boolean ours = volumeHeld == code;
            if (ours) volumeHeld = 0;
            return ours;
        }
        if (event.getAction() == android.view.KeyEvent.ACTION_DOWN) {
            if (volumeHeld == code) return true;              // la répétition, c'est nous qui la faisons
            // Îlot fermé : le volume s'affiche dedans, comme sur le Mac, et la barre d'Android ne sort pas.
            if (volumeHeld == 0 && event.getRepeatCount() == 0 && RemoteService.volumeKey(this, way)) {
                volumeHeld = code;
                volumeWay = way;
                main.removeCallbacks(volumeRepeat);
                main.postDelayed(volumeRepeat, 450);
                return true;
            }
            main.post(() -> {
                Island island = RemoteService.islandNow();
                if (island != null) island.aside(2500);
            });
        }
        return false;
    }

    private int volumeHeld, volumeWay;
    private final Runnable volumeRepeat = new Runnable() {
        @Override public void run() {
            if (volumeHeld == 0 || !RemoteService.volumeKey(IslandService.this, volumeWay)) return;
            main.postDelayed(this, 110);
        }
    };

    /** La barre de volume est encore à l'écran : une fenêtre du système étroite et haute. */
    boolean volumePanelShown() {
        try {
            android.util.DisplayMetrics screen = getResources().getDisplayMetrics();
            Rect r = new Rect();
            for (android.view.accessibility.AccessibilityWindowInfo w : getWindows()) {
                if (w.getType() != android.view.accessibility.AccessibilityWindowInfo.TYPE_SYSTEM) continue;
                w.getBoundsInScreen(r);
                if (r.width() > 0 && r.width() < screen.widthPixels * 0.6f && r.height() > screen.heightPixels * 0.12f) return true;
            }
        } catch (RuntimeException ignored) {
        }
        return false;
    }

    private String frontPlayer = "";

    /**
     * Deezer ne publie pas sa qualité : il l'écrit seulement à l'écran (« HiFi » sur la pochette, « Haute fidélité »
     * dans « Sortie audio »). Tant qu'il est devant, on regarde si ces mots y sont, et on retient la réponse.
     */
    private final Runnable readQuality = new Runnable() {
        @Override public void run() {
            if (!PhoneQueue.DEEZER.equals(frontPlayer)) return;
            AccessibilityNodeInfo root = getRootInActiveWindow();
            if (root != null && PhoneQueue.DEEZER.contentEquals(String.valueOf(root.getPackageName()))) {
                Boolean hifi = null;
                for (String no : new String[]{"Haute qualité - Wi", "High Quality - Wi", "Qualité standard - Wi", "Standard Quality - Wi"})
                    if (!root.findAccessibilityNodeInfosByText(no).isEmpty()) hifi = false;
                if (hifi == null) for (String yes : new String[]{"HiFi", "Hi-Fi", "Haute fidélité", "High Fidelity"})
                    if (!root.findAccessibilityNodeInfosByText(yes).isEmpty()) { hifi = true; break; }
                android.content.SharedPreferences prefs = getSharedPreferences("island", MODE_PRIVATE);
                if (hifi != null && hifi != prefs.getBoolean("deezer.hifi", false)) {
                    prefs.edit().putBoolean("deezer.hifi", hifi).apply();
                    RemoteService.phoneChanged();
                }
            }
            if (root != null) root.recycle();
            main.postDelayed(this, 1500);
        }
    };

    /** Deezer ou Apple Music vient de passer devant : on le dit à l'îlot (une fois par ouverture). */
    /**
     * Android 12 et plus n'envoie plus le signal « Home / apps récentes » : l'îlot ouvert se ferme alors quand une autre
     * app (le lanceur, une app qu'on ouvre) prend l'écran. Ni notre fenêtre, ni le système, ni le clavier ne comptent.
     */
    private void closeOnLeave(CharSequence name) {
        if (name == null || Build.VERSION.SDK_INT < 31) return;
        String pkg = name.toString();
        if (pkg.equals(getPackageName()) || pkg.equals("com.android.systemui") || pkg.toLowerCase().contains("inputmethod") || pkg.toLowerCase().contains("keyboard")) return;
        Island island = RemoteService.islandNow();
        if (island != null && island.expanded && !island.typing) island.setExpanded(false);
    }

    private void noteApp(CharSequence name) {
        if (name == null) return;
        String pkg = name.toString();
        if (pkg.equals(getPackageName()) || pkg.equals("com.android.systemui")) return;
        boolean player = pkg.equals(PhoneQueue.APPLE) || pkg.equals(PhoneQueue.DEEZER);
        if (!player) { frontPlayer = ""; main.removeCallbacks(readQuality); return; }
        if (pkg.equals(frontPlayer)) {
            // Une feuille qui s'ouvre dans Deezer (« Sortie audio ») : la qualité y est écrite, parfois deux secondes seulement.
            if (pkg.equals(PhoneQueue.DEEZER)) { main.removeCallbacks(readQuality); main.postDelayed(readQuality, 350); }
            return;
        }
        frontPlayer = pkg;
        main.removeCallbacks(readQuality);
        if (pkg.equals(PhoneQueue.DEEZER)) main.postDelayed(readQuality, 1500);
        // Une app qui démarre à froid met un moment à déclarer son lecteur : on repasse.
        for (long delay : new long[]{0, 1500, 4000}) main.postDelayed(() -> {
            if (!pkg.equals(frontPlayer)) return;
            Island island = RemoteService.islandNow();
            if (island != null) island.appOpened(pkg);
        }, delay);
    }

    @Override public void onAccessibilityEvent(AccessibilityEvent event) {
        int type = event.getEventType();
        if (type == AccessibilityEvent.TYPE_WINDOWS_CHANGED || type == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) checkShade();
        if (type == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) { noteApp(event.getPackageName()); closeOnLeave(event.getPackageName()); }
        if (guide.length == 0) return;
        if (System.currentTimeMillis() > guideUntil) { endGuide(); return; }
        CharSequence pkg = event.getPackageName();
        // Nos propres fenêtres (îlot, cadre) ne comptent pas : sinon le cadre se retirerait lui-même.
        if (pkg != null && pkg.toString().equals(getPackageName())) return;
        // Hors des Réglages : on ne regarde rien, et on retire le cadre.
        if (pkg == null || !pkg.toString().contains("settings")) {
            if (event.getEventType() == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) hideFrame();
            return;
        }
        AccessibilityNodeInfo root = getRootInActiveWindow();
        if (root == null) return;
        Rect found = null;
        try {
            // Premier mot qui existe à l'écran, dans l'ordre de priorité.
            for (String w : guide) {
                found = find(root, w);
                if (found != null) break;
            }
        } finally {
            root.recycle();
        }
        if (found == null) hideFrame(); else showFrame(found);
    }

    /**
     * Appuie sur un bouton d'une app d'horloge ou du système (ce qu'elle affiche quand un minuteur sonne), à la place
     * de la personne. Vrai si un bouton a été trouvé et touché.
     */
    boolean press(String regex) {
        java.util.regex.Pattern p = java.util.regex.Pattern.compile(regex, java.util.regex.Pattern.CASE_INSENSITIVE);
        try {
            for (android.view.accessibility.AccessibilityWindowInfo w : getWindows()) {
                AccessibilityNodeInfo root = w.getRoot();
                if (root == null) continue;
                String pkg = String.valueOf(root.getPackageName());
                try {
                    if (!(pkg.contains("clock") || pkg.contains("deskclock") || pkg.equals("com.android.systemui"))) continue;
                    if (click(root, p)) return true;
                } finally {
                    root.recycle();
                }
            }
        } catch (RuntimeException ignored) {
        }
        return false;
    }

    private boolean click(AccessibilityNodeInfo n, java.util.regex.Pattern p) {
        if (n == null) return false;
        CharSequence t = n.getText() != null ? n.getText() : n.getContentDescription();
        if (t != null && t.length() < 24 && p.matcher(t).find()) {
            AccessibilityNodeInfo hit = n;
            for (int i = 0; i < 4 && hit != null && !hit.isClickable(); i++) hit = hit.getParent();
            if (hit != null && hit.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return true;
        }
        for (int i = 0; i < n.getChildCount(); i++) if (click(n.getChild(i), p)) return true;
        return false;
    }

    /** Cherche la ligne dont le titre contient `word` ; renvoie le cadre de la ligne entière. */
    private Rect find(AccessibilityNodeInfo root, String word) {
        List<AccessibilityNodeInfo> hits = root.findAccessibilityNodeInfosByText(word);
        if (hits == null) return null;
        for (AccessibilityNodeInfo n : hits) {
            CharSequence t = n.getText();
            if (t == null || !t.toString().toLowerCase().contains(word)) continue;
            // On remonte à la ligne touchable (au plus 4 niveaux) pour entourer toute la ligne.
            AccessibilityNodeInfo row = n;
            for (int i = 0; i < 4 && row != null && !row.isClickable(); i++) row = row.getParent();
            Rect r = new Rect();
            (row != null && row.isClickable() ? row : n).getBoundsInScreen(r);
            if (r.width() > 0 && r.height() > 0) return r;
        }
        return null;
    }

    private void showFrame(Rect r) {
        target.set(r);
        if (frame != null) { frame.invalidate(); return; }
        final float d = getResources().getDisplayMetrics().density;
        final Paint glow = new Paint(Paint.ANTI_ALIAS_FLAG);
        glow.setStyle(Paint.Style.STROKE);
        glow.setStrokeWidth(10 * d);
        glow.setColor(0x44FFFFFF);
        final Paint line = new Paint(Paint.ANTI_ALIAS_FLAG);
        line.setStyle(Paint.Style.STROKE);
        line.setStrokeWidth(3 * d);
        line.setColor(0xFFFFFFFF);
        frame = new View(this) {
            @Override protected void onDraw(Canvas c) {
                // Le cadre est dessiné dans les coordonnées de l'écran ; la fenêtre peut être décalée.
                int[] at = new int[2];
                getLocationOnScreen(at);
                RectF b = new RectF(target);
                b.offset(-at[0], -at[1]);
                b.inset(-4 * d, -4 * d);
                // Une ligne pleine largeur ne doit pas être rognée par les bords de l'écran.
                b.left = Math.max(b.left, 8 * d);
                b.right = Math.min(b.right, getWidth() - 8 * d);
                c.drawRoundRect(b, 16 * d, 16 * d, glow);
                c.drawRoundRect(b, 16 * d, 16 * d, line);
            }
        };
        WindowManager.LayoutParams lp = new WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
                        | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                PixelFormat.TRANSLUCENT);
        lp.gravity = Gravity.TOP | Gravity.START;
        try {
            ((WindowManager) getSystemService(Context.WINDOW_SERVICE)).addView(frame, lp);
        } catch (RuntimeException e) {
            frame = null;
        }
    }

    private void hideFrame() {
        if (frame == null) return;
        try {
            ((WindowManager) getSystemService(Context.WINDOW_SERVICE)).removeView(frame);
        } catch (RuntimeException ignored) {
        }
        frame = null;
    }

    @Override public void onInterrupt() { }

    @Override public boolean onUnbind(Intent intent) {
        instance = null;
        endGuide();
        RemoteService.islandContextChanged();
        return super.onUnbind(intent);
    }
}
