package app.aurare.island;

import android.accessibilityservice.AccessibilityService;
import android.content.Context;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.RectF;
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
        // Au démarrage du téléphone : relancer la liaison avec le Mac, si le téléphone est appairé.
        try {
            if (getSharedPreferences("island", MODE_PRIVATE).getString("token", null) != null)
                startForegroundService(new Intent(this, RemoteService.class));
        } catch (RuntimeException ignored) {
        }
        RemoteService.islandContextChanged();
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

    /** Pendant le guidage seulement : écouter aussi le contenu des fenêtres (défilement, changement de page). */
    private void listen(boolean content) {
        android.accessibilityservice.AccessibilityServiceInfo info = getServiceInfo();
        if (info == null) return;
        int base = AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED | AccessibilityEvent.TYPE_WINDOWS_CHANGED;
        info.eventTypes = content
                ? base | AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED | AccessibilityEvent.TYPE_VIEW_SCROLLED
                : base;
        setServiceInfo(info);
    }

    private void endGuide() {
        if (guide.length > 0) listen(false);
        guide = new String[0];
        main.removeCallbacks(expire);
        hideFrame();
    }

    private boolean covered;

    /** Où est la barre de volume du système à l'écran (son curseur), ou null si on ne la trouve pas. */
    static Rect volumeBar() {
        IslandService s = instance;
        if (s == null) return null;
        try {
            for (android.view.accessibility.AccessibilityWindowInfo w : s.getWindows()) {
                if (w.getType() != android.view.accessibility.AccessibilityWindowInfo.TYPE_SYSTEM) continue;
                AccessibilityNodeInfo root = w.getRoot();
                if (root == null || !"com.android.systemui".contentEquals(String.valueOf(root.getPackageName()))) continue;
                Rect found = seekBar(root, 0);
                if (found != null) return found;
            }
        } catch (RuntimeException ignored) {
        }
        return null;
    }

    private static Rect seekBar(AccessibilityNodeInfo node, int depth) {
        if (node == null || depth > 14) return null;
        CharSequence kind = node.getClassName();
        if (kind != null && kind.toString().contains("SeekBar") && node.isVisibleToUser()) {
            Rect r = new Rect();
            node.getBoundsInScreen(r);
            if (r.height() > r.width() || r.top > 0) return r;
        }
        for (int i = 0; i < node.getChildCount(); i++) {
            Rect r = seekBar(node.getChild(i), depth + 1);
            if (r != null) return r;
        }
        return null;
    }

    /**
     * Le volet des notifications (ou l'écran de verrouillage) est une fenêtre du système qui couvre une grande
     * partie de l'écran : l'îlot, posé au-dessus de tout, doit alors s'effacer au lieu de le recouvrir.
     */
    private void checkShade() {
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
        if (now == covered) return;
        covered = now;
        RemoteService.islandCovered(now);
    }

    @Override public void onAccessibilityEvent(AccessibilityEvent event) {
        int type = event.getEventType();
        if (type == AccessibilityEvent.TYPE_WINDOWS_CHANGED || type == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) checkShade();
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
