package app.aurare.island;

import android.Manifest;
import android.app.Activity;
import android.content.ComponentName;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.PowerManager;
import android.provider.Settings;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;

/**
 * « Dernière étape » juste après l'appairage : les autorisations dont Mirror a besoin, une à une, avec un seul gros bouton.
 * Chaque appui ouvre la bonne page d'Android ; au retour on passe tout seul à la suivante, et à la fin la télécommande s'ouvre.
 */
final class SetupScreen {
    private enum Step { NOTIFICATIONS, BATTERY, ACCESS }

    private final Activity activity;
    private final Runnable done;
    private final android.os.Handler handler = new android.os.Handler(android.os.Looper.getMainLooper());
    private Step launched;          // l'étape qu'on vient d'ouvrir : si elle est faite au retour, on enchaîne
    private LinearLayout box;

    SetupScreen(Activity activity, Runnable done) {
        this.activity = activity;
        this.done = done;
    }

    /** Les étapes pas encore faites, dans l'ordre. */
    private List<Step> missing() {
        List<Step> list = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= 33 && activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) list.add(Step.NOTIFICATIONS);
        PowerManager power = (PowerManager) activity.getSystemService(Activity.POWER_SERVICE);
        if (power != null && !power.isIgnoringBatteryOptimizations(activity.getPackageName())) list.add(Step.BATTERY);
        if (Edition.full(activity) && !accessOn()) list.add(Step.ACCESS);
        return list;
    }

    private boolean accessOn() {
        String enabled = Settings.Secure.getString(activity.getContentResolver(), Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES);
        return IslandService.instance != null || enabled != null && enabled.contains(activity.getPackageName() + "/");
    }

    /** À montrer au retour d'une page d'Android (et à l'ouverture) : met l'écran à jour, enchaîne ou se termine. */
    void refresh() {
        List<Step> left = missing();
        if (left.isEmpty()) { handler.removeCallbacksAndMessages(null); done.run(); return; }
        draw(left);
        if (launched != null && !left.contains(launched)) {      // l'étape qu'on vient de faire est passée : la suivante s'ouvre toute seule
            launched = null;
            handler.postDelayed(() -> run(left.get(0)), 650);
        }
    }

    /** Vrai s'il n'y a rien à demander (alors on ne montre même pas l'écran). */
    boolean nothingToAsk() { return missing().isEmpty(); }

    private String title(Step s) {
        switch (s) {
            case NOTIFICATIONS: return Tr.t("Notifications");
            case BATTERY: return Tr.t("Rester actif en arrière-plan");
            default: return Tr.t("L'îlot sur ton écran");
        }
    }

    private String detail(Step s) {
        switch (s) {
            case NOTIFICATIONS: return Tr.t("Garde le lien avec ton Mac ouvert");
            case BATTERY: return Tr.t("Sinon Android coupe le lien écran éteint");
            default: return Tr.t("Affiche l'îlot au-dessus des autres applis");
        }
    }

    private String instruction(Step s) {
        switch (s) {
            case NOTIFICATIONS: return Tr.t("Appuie sur « Autoriser » dans la fenêtre qui s'ouvre.");
            case BATTERY: return Tr.t("Appuie sur « Autoriser » (ou choisis « Sans restriction » pour Mirror).");
            default: return accessPath();
        }
    }

    /** Où toucher dans l'accessibilité d'Android : la liste des apps s'appelle autrement selon la marque. */
    private String accessPath() {
        String maker = Build.MANUFACTURER == null ? "" : Build.MANUFACTURER.toLowerCase(java.util.Locale.ROOT);
        if (maker.contains("samsung")) return Tr.t("Touche « Applications installées », puis Mirror, puis l'interrupteur.");
        if (maker.contains("oppo") || maker.contains("oneplus") || maker.contains("realme")) return Tr.t("Touche « Applications téléchargées », puis Mirror, puis l'interrupteur.");
        return Tr.t("Touche Mirror dans la liste (ou « Applications téléchargées »), puis l'interrupteur.");
    }

    /** Ce qu'on va voir dans les réglages d'Android, surligné : trois lignes à toucher dans l'ordre (Android ne laisse rien surligner par-dessus). */
    private View accessPreview(float d) {
        LinearLayout list = new LinearLayout(activity);
        list.setOrientation(LinearLayout.VERTICAL);
        list.setBackground(Look.rounded(activity, 0x14FFFFFF, 18));
        list.setPadding(Math.round(12 * d), Math.round(8 * d), Math.round(12 * d), Math.round(8 * d));
        String maker = Build.MANUFACTURER == null ? "" : Build.MANUFACTURER.toLowerCase(java.util.Locale.ROOT);
        String apps = maker.contains("samsung") ? Tr.t("Applications installées") : Tr.t("Applications téléchargées");
        String[] rows = { apps, "Mirror", Tr.t("Utiliser Mirror") };
        for (int i = 0; i < rows.length; i++) {
            LinearLayout row = new LinearLayout(activity);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(Math.round(10 * d), Math.round(9 * d), Math.round(10 * d), Math.round(9 * d));
            row.setBackground(Look.rounded(activity, 0x338B5CF6, 12));
            TextView n = Look.label(activity, String.valueOf(i + 1), 13, 0xFFFFFFFF);
            n.setBackground(Look.rounded(activity, 0xFF8B5CF6, 11));
            row.addView(n, new LinearLayout.LayoutParams(Math.round(22 * d), Math.round(22 * d)));
            TextView t = Look.label(activity, rows[i], 15, 0xFFFFFFFF);
            t.setGravity(Gravity.START);
            LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, -2, 1);
            tp.leftMargin = Math.round(12 * d);
            row.addView(t, tp);
            ImageView mark = new ImageView(activity);
            mark.setImageResource(i == 2 ? R.drawable.ic_check : R.drawable.ic_chevron_right);
            mark.setColorFilter(0xFFC4B5FD);
            row.addView(mark, new LinearLayout.LayoutParams(Math.round(18 * d), Math.round(18 * d)));
            LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(-1, -2);
            rp.topMargin = Math.round(i == 0 ? 0 : 6 * d);
            list.addView(row, rp);
        }
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.topMargin = Math.round(18 * d);
        list.setLayoutParams(lp);
        return list;
    }

    private void draw(List<Step> left) {
        float d = activity.getResources().getDisplayMetrics().density;
        box = new LinearLayout(activity);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER_HORIZONTAL);
        box.setPadding(Math.round(28 * d), Math.round(56 * d), Math.round(28 * d), Math.round(24 * d));
        ImageView name = new ImageView(activity);
        name.setImageResource(R.drawable.wordmark);
        name.setContentDescription("Mirror");
        box.addView(name, new LinearLayout.LayoutParams(Math.round(150 * d), Math.round(49 * d)));
        TextView head = Look.label(activity, Tr.t("Dernière étape"), 26, Color_WHITE);
        head.setTypeface(null, android.graphics.Typeface.BOLD);
        LinearLayout.LayoutParams hp = new LinearLayout.LayoutParams(-1, -2);
        hp.topMargin = Math.round(40 * d);
        box.addView(head, hp);
        LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(-1, -2);
        sp.topMargin = Math.round(8 * d);
        box.addView(Look.label(activity, Tr.t("Quelques autorisations, et ton Mac est dans ta poche."), 15, 0xFFB4B1C2), sp);

        for (Step s : Step.values()) {
            if (s == Step.ACCESS && !Edition.full(activity)) continue;
            if (s == Step.NOTIFICATIONS && Build.VERSION.SDK_INT < 33) continue;
            boolean ok = !left.contains(s);
            LinearLayout row = new LinearLayout(activity);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setBackground(Look.rounded(activity, ok ? 0x14FFFFFF : 0x1FFFFFFF, 18));
            row.setPadding(Math.round(14 * d), Math.round(14 * d), Math.round(14 * d), Math.round(14 * d));
            ImageView mark = new ImageView(activity);
            mark.setImageResource(ok ? R.drawable.ic_check : R.drawable.ic_chevron_right);
            mark.setColorFilter(ok ? 0xFFFFFFFF : 0xFFC4B5FD);
            int pad = Math.round(7 * d);
            mark.setPadding(pad, pad, pad, pad);
            mark.setBackground(Look.rounded(activity, ok ? 0xFF22A06B : 0x338B5CF6, 15));
            row.addView(mark, new LinearLayout.LayoutParams(Math.round(30 * d), Math.round(30 * d)));
            LinearLayout words = new LinearLayout(activity);
            words.setOrientation(LinearLayout.VERTICAL);
            TextView t = Look.label(activity, title(s), 15.5f, Color_WHITE);
            t.setTypeface(null, android.graphics.Typeface.BOLD);
            t.setGravity(Gravity.START);
            words.addView(t);
            TextView sub = Look.label(activity, detail(s), 13, 0xFF8A8793);
            sub.setGravity(Gravity.START);
            words.addView(sub);
            LinearLayout.LayoutParams wp = new LinearLayout.LayoutParams(0, -2, 1);
            wp.leftMargin = Math.round(14 * d);
            row.addView(words, wp);
            LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(-1, -2);
            rp.topMargin = Math.round(12 * d);
            box.addView(row, rp);
        }

        View spacer = new View(activity);
        box.addView(spacer, new LinearLayout.LayoutParams(1, 0, 1));
        Step next = left.get(0);
        if (next == Step.ACCESS) box.addView(accessPreview(d));
        TextView how = Look.label(activity, instruction(next), 13.5f, 0xFFC4B5FD);
        LinearLayout.LayoutParams ip = new LinearLayout.LayoutParams(-1, -2);
        ip.topMargin = Math.round(20 * d);
        box.addView(how, ip);
        Button go = new Button(activity);
        go.setText(Tr.t("Continuer"));
        go.setAllCaps(false);
        go.setTextSize(17);
        go.setTextColor(Color_WHITE);
        go.setStateListAnimator(null);
        go.setBackground(Look.rounded(activity, 0xFF8B5CF6, 18));
        go.setOnClickListener(v -> run(next));
        LinearLayout.LayoutParams gp = new LinearLayout.LayoutParams(-1, Math.round(56 * d));
        gp.topMargin = Math.round(12 * d);
        box.addView(go, gp);
        TextView later = Look.label(activity, Tr.t("Plus tard"), 14, 0xFF8A8793);
        later.setPadding(0, Math.round(14 * d), 0, Math.round(6 * d));
        later.setOnClickListener(v -> { activity.getSharedPreferences("island", Activity.MODE_PRIVATE).edit().putBoolean("setup.skipped", true).apply(); handler.removeCallbacksAndMessages(null); done.run(); });
        box.addView(later, new LinearLayout.LayoutParams(-2, -2));
        Look.page(activity, box);
    }

    private static final int Color_WHITE = 0xFFFFFFFF;

    /** Ouvre la page d'Android de cette étape, au plus près de l'interrupteur à toucher. */
    private void run(Step step) {
        launched = step;
        try {
            switch (step) {
                case NOTIFICATIONS:
                    activity.requestPermissions(new String[] { Manifest.permission.POST_NOTIFICATIONS }, 2);
                    break;
                case BATTERY:
                    if (asked("android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"))
                        activity.startActivity(new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:" + activity.getPackageName())));
                    else activity.startActivity(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS));
                    break;
                default:
                    // Android garde l'utilisateur dans ses réglages après l'interrupteur : le service, une fois allumé, nous ramène ici (IslandService).
                    activity.getSharedPreferences("island", Activity.MODE_PRIVATE).edit().putBoolean("setup.pending", true).apply();
                    android.widget.Toast.makeText(activity, accessPath(), android.widget.Toast.LENGTH_LONG).show();
                    openAccess();
            }
        } catch (RuntimeException e) {
            activity.startActivity(new Intent(Settings.ACTION_SETTINGS));
        }
    }

    /** La page de Mirror dans l'accessibilité (un seul interrupteur) quand Android sait y aller ; sinon la liste. */
    private void openAccess() {
        try {
            Intent direct = new Intent("android.settings.ACCESSIBILITY_DETAILS_SETTINGS")
                    .putExtra(Intent.EXTRA_COMPONENT_NAME, new ComponentName(activity, IslandService.class).flattenToString());
            if (direct.resolveActivity(activity.getPackageManager()) != null) { activity.startActivity(direct); return; }
        } catch (RuntimeException ignored) { }
        activity.startActivity(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS));
    }

    private boolean asked(String permission) {
        try {
            String[] list = activity.getPackageManager().getPackageInfo(activity.getPackageName(), android.content.pm.PackageManager.GET_PERMISSIONS).requestedPermissions;
            if (list != null) for (String p : list) if (permission.equals(p)) return true;
        } catch (android.content.pm.PackageManager.NameNotFoundException ignored) { }
        return false;
    }
}
