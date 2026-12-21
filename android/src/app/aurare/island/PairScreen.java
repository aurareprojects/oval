package app.aurare.island;

import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.text.InputType;
import android.view.*;
import android.widget.*;
import org.json.JSONObject;

/** L'écran du premier lancement : adresse du Mac et code, avec la comparaison d'empreinte quand l'adresse est tapée à la main. */
final class PairScreen {
    private final android.app.Activity activity;
    private final SharedPreferences prefs;
    private final Runnable paired;
    private EditText host, pin;
    private static final java.util.concurrent.atomic.AtomicBoolean BUSY = new java.util.concurrent.atomic.AtomicBoolean();
    private static String autoPin;     // le dernier code déjà tenté tout seul : un code ne sert qu'une fois
    private final String linkKey;      // empreinte du Mac, donnée par le QR code

    PairScreen(android.app.Activity activity, SharedPreferences prefs, Runnable paired) {
        this.activity = activity;
        this.prefs = prefs;
        this.paired = paired;
        Uri link = activity.getIntent().getData();
        this.linkKey = link == null ? null : link.getQueryParameter("key");
    }

    /** Écran de connexion : même dessin que la page d'installation (voir design/). */
    void form(String linkHost, String linkPin) {
        LinearLayout box = new LinearLayout(activity);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER_HORIZONTAL);
        box.setPadding(dp(28), sized(56), dp(28), dp(24));

        // Une vraie mini-pilule Mirror : montre tout de suite ce que l'appli est.
        LinearLayout pill = new LinearLayout(activity);
        pill.setOrientation(LinearLayout.HORIZONTAL);
        pill.setGravity(Gravity.CENTER_VERTICAL);
        pill.setPadding(dp(6), 0, dp(14), 0);
        pill.setBackground(rounded(0xFF050507, 22));
        View art = new View(activity);
        GradientDrawable cover = new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[] { 0xFFA78BFA, 0xFF4C1D95 });
        cover.setCornerRadius(dp(10));
        art.setBackground(cover);
        pill.addView(art, new LinearLayout.LayoutParams(dp(32), dp(32)));
        LinearLayout titles = new LinearLayout(activity);
        titles.setOrientation(LinearLayout.VERTICAL);
        TextView song = label("Nightcall", 11, Color.WHITE);
        song.setTypeface(null, android.graphics.Typeface.BOLD);
        song.setGravity(Gravity.START);
        titles.addView(song);
        TextView artist = label("Kavinsky", 10, 0x80FFFFFF);
        artist.setGravity(Gravity.START);
        titles.addView(artist);
        LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, -2, 1);
        tp.leftMargin = dp(9);
        pill.addView(titles, tp);
        int[] heights = { 8, 15, 10 };
        for (int h : heights) {
            View bar = new View(activity);
            bar.setBackground(rounded(Color.WHITE, 2));
            LinearLayout.LayoutParams bp = new LinearLayout.LayoutParams(dp(3), dp(h));
            bp.leftMargin = dp(3);
            pill.addView(bar, bp);
        }
        add(box, pill, sized(190), sized(44), 0);
        ImageView name = new ImageView(activity);
        name.setImageResource(R.drawable.wordmark);
        name.setContentDescription("Mirror");
        add(box, name, sized(177), sized(58), 30);
        add(box, label(Tr.t("La télécommande de ton Mac"), 15, 0xFFB4B1C2), -1, -2, 6);

        add(box, feature(R.drawable.sym_music_note, Tr.t("Ta musique, à portée de pouce"), Tr.t("Lecture, volume, file d'attente")), -1, -2, 30);
        add(box, feature(R.drawable.sym_bell_fill, Tr.t("Tes notifications Mac"), Tr.t("Sur ton téléphone, en un coup d'œil")), -1, -2, 14);
        add(box, feature(R.drawable.sym_doc_on_doc, Tr.t("Fichiers dans les deux sens"), Tr.t("Partager vers le Mac en un geste")), -1, -2, 14);
        View spacer = new View(activity);
        box.addView(spacer, new LinearLayout.LayoutParams(1, 0, 1));

        // Le chemin normal : scanner le QR code (connexion directe). Adresse et code ne s'affichent que pour un lien reçu.
        LinearLayout hand = new LinearLayout(activity);
        hand.setOrientation(LinearLayout.VERTICAL);
        hand.setVisibility(linkHost != null ? View.VISIBLE : View.GONE);
        add(box, hand, -1, -2, 20);

        host = field(Tr.t("Adresse du Mac (192.168....)"), InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        host.setText(linkHost != null ? linkHost : prefs.getString("host", ""));
        add(hand, host, -1, dp(56), 14);
        pin = field(Tr.t("Code à 6 chiffres"), InputType.TYPE_CLASS_NUMBER);
        if (linkPin != null) pin.setText(linkPin);
        add(hand, pin, -1, dp(56), 14);
        Button connect = new Button(activity);
        connect.setText(Tr.t("Connecter"));
        connect.setAllCaps(false);
        connect.setTextSize(17);
        connect.setTextColor(Color.WHITE);
        connect.setStateListAnimator(null);
        connect.setBackground(rounded(0x17FFFFFF, 18));
        connect.setOnClickListener(v -> pair(connect));
        add(hand, connect, -1, dp(56), 14);
        // Venu d'un QR code scanné (adresse + code frais) : on se connecte tout de suite.
        if (linkHost != null && linkPin != null && !linkPin.equals(prefs.getString("usedPin", null)) && !linkPin.equals(autoPin)) {
            autoPin = linkPin;
            connect.post(() -> connect.performClick());
        }

        add(box, Hints.whereOnMac(activity), -1, -2, 18);
        Button scan = new Button(activity);
        scan.setText(Tr.t("Connecter mon Mac"));
        scan.setAllCaps(false);
        scan.setTextSize(17);
        scan.setTextColor(Color.WHITE);
        scan.setStateListAnimator(null);
        scan.setBackground(rounded(0xFF8B5CF6, 18));
        scan.setOnClickListener(v -> activity.startActivity(new Intent(activity, ScanActivity.class)));
        add(box, scan, -1, dp(56), 12);
        // Le chemin de secours : adresse et code à la main (caméra refusée, QR illisible).
        TextView manual = label(Tr.t("Saisir l'adresse à la main"), 14, 0xFFC4B5FD);
        manual.setPadding(dp(8), dp(12), dp(8), dp(4));
        manual.setOnClickListener(v -> { manual.setVisibility(View.GONE); hand.setVisibility(View.VISIBLE); });
        if (linkHost == null) add(box, manual, -2, -2, 6);
        add(box, Hints.lock(activity, Tr.t("Connexion chiffrée, uniquement sur ton Wi-Fi")), -1, -2, 14);

        // La lumière derrière, qui ne bouge pas quand le clavier fait défiler.
        FrameLayout frame = new FrameLayout(activity);
        frame.setBackgroundColor(0xFF08080A);
        ImageView halo = new ImageView(activity);
        halo.setImageResource(R.drawable.halo);
        // Pleine largeur, sans bande sur les côtés : la hauteur suit le rapport de l'image (780 x 1920).
        halo.setScaleType(ImageView.ScaleType.FIT_XY);
        frame.addView(halo, new FrameLayout.LayoutParams(-1, Math.round(activity.getResources().getDisplayMetrics().widthPixels * 1920f / 780f), Gravity.TOP));
        ScrollView scroll = new ScrollView(activity);
        scroll.setFillViewport(true);
        scroll.addView(box);
        frame.addView(scroll);
        activity.setContentView(frame);
        // Sous les barres du téléphone : le fond monte jusqu'en haut et descend jusqu'en bas, le contenu reste entre les barres.
        android.view.Window window = activity.getWindow();
        window.getAttributes().layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
        window.setDecorFitsSystemWindows(false);
        window.setStatusBarColor(Color.TRANSPARENT);
        window.setNavigationBarColor(Color.TRANSPARENT);
        window.setNavigationBarContrastEnforced(false);
        final int basePad = box.getPaddingTop(), baseBottom = box.getPaddingBottom();
        frame.setOnApplyWindowInsetsListener((v, insets) -> {
            android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            int keyboard = insets.getInsets(WindowInsets.Type.ime()).bottom;
            box.setPadding(dp(28) + bars.left, basePad + bars.top, dp(28) + bars.right, baseBottom + Math.max(bars.bottom, keyboard));
            return WindowInsets.CONSUMED;
        });
        frame.requestApplyInsets();
    }

    /** Une ligne « icône + titre + précision » de l'accueil. */
    private View feature(int icon, String title, String detail) {
        LinearLayout row = new LinearLayout(activity);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        ImageView glyph = new ImageView(activity);
        glyph.setImageResource(icon);
        glyph.setColorFilter(0xFFE8E6F0);
        glyph.setPadding(dp(9), dp(9), dp(9), dp(9));
        glyph.setBackground(rounded(0x17FFFFFF, 12));
        row.addView(glyph, new LinearLayout.LayoutParams(dp(40), dp(40)));
        LinearLayout words = new LinearLayout(activity);
        words.setOrientation(LinearLayout.VERTICAL);
        TextView head = label(title, 15, Color.WHITE);
        head.setTypeface(null, android.graphics.Typeface.BOLD);
        head.setGravity(Gravity.START);
        words.addView(head);
        TextView small = label(detail, 13, 0xFF8A8793);
        small.setGravity(Gravity.START);
        words.addView(small);
        LinearLayout.LayoutParams wp = new LinearLayout.LayoutParams(0, -2, 1);
        wp.leftMargin = dp(14);
        row.addView(words, wp);
        return row;
    }

    private int dp(int value) {
        return Math.round(value * activity.getResources().getDisplayMetrics().density);
    }

    /** Taille du décor (pilule, logo) : pensée pour un écran de 411 dp de large, réduite sur les plus étroits. */
    private int sized(int value) {
        android.util.DisplayMetrics m = activity.getResources().getDisplayMetrics();
        float widthDp = Math.min(m.widthPixels, m.heightPixels) / m.density;
        return dp(Math.round(value * Math.min(1f, widthDp / 411f)));
    }

    private void add(LinearLayout box, View view, int width, int height, int above) {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(width, height);
        params.topMargin = dp(above);
        box.addView(view, params);
    }

    private GradientDrawable rounded(int color, int radius) {
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(color);
        shape.setCornerRadius(dp(radius));
        return shape;
    }

    private TextView label(String words, int size, int color) {
        TextView text = new TextView(activity);
        text.setText(words);
        text.setTextSize(size);
        text.setTextColor(color);
        text.setGravity(Gravity.CENTER);
        return text;
    }

    private EditText field(String hint, int type) {
        EditText field = new EditText(activity);
        field.setHint(hint);
        field.setInputType(type);
        field.setTextColor(Color.WHITE);
        field.setHintTextColor(0xFF8A8793);
        field.setGravity(Gravity.CENTER);
        field.setBackground(rounded(0x17FFFFFF, 18));
        return field;
    }

    private void pair(Button button) {
        String address = host.getText().toString().trim(), code = pin.getText().toString().trim();
        if (!BUSY.compareAndSet(false, true)) return;      // un seul essai à la fois
        button.setEnabled(false);
        // Empreinte du QR code, pour l'adresse qu'il donne ; tapée à la main : retenue à la connexion.
        Uri link_ = activity.getIntent().getData();
        boolean scanned = link_ != null && address.equals(link_.getQueryParameter("host"));
        new Thread(() -> {
            String failure = null;
            Pin trust = new Pin(scanned ? linkKey : null);
            try {
                // Adresse tapée à la main : rien ne prouve que c'est le bon Mac. On le joint d'abord sans rien dire, on montre son
                // empreinte à comparer avec celle de sa fenêtre, et seulement après on se représente avec le code (le Mac coupe au bout de 10 s).
                if (!scanned) {
                    Pin probe = new Pin(null);
                    new Link(address, probe).close();
                    if (!confirmMac(probe.seen)) {
                        BUSY.set(false);
                        activity.runOnUiThread(() -> button.setEnabled(true));
                        return;
                    }
                    trust = new Pin(probe.seen);
                }
            } catch (Exception e) {
                BUSY.set(false);
                activity.runOnUiThread(() -> { button.setEnabled(true); Toast.makeText(activity, Tr.t("Mac injoignable : vérifie l'adresse et le Wi-Fi."), Toast.LENGTH_LONG).show(); });
                return;
            }
            final Pin pinned = trust;
            try (Link link = new Link(address, pinned)) {
                link.send(new JSONObject().put("type", "pair").put("pin", code).put("name", RemoteService.deviceName(activity)));
                // La première réponse n'est pas forcément « welcome » (le Mac peut annoncer d'abord la liste des téléphones) : on lit jusqu'à la bonne.
                JSONObject answer = link.read();
                for (int i = 0; i < 8 && !"welcome".equals(answer.optString("type")) && !"error".equals(answer.optString("type")); i++) answer = link.read();
                android.util.Log.i("MirrorPair", "réponse du Mac : " + answer.optString("type") + " " + answer.optString("code"));
                if ("welcome".equals(answer.optString("type"))) {
                    prefs.edit().putString("host", address).putString("token", answer.getString("token"))
                            .putString("usedPin", code).putString("key", pinned.seen).apply();
                } else {
                    failure = Tr.t("Code refusé : rouvre la fenêtre sur le Mac.");
                }
            } catch (javax.net.ssl.SSLException e) {
                failure = Tr.t("Ce n'est pas le Mac du QR code : scanne-le à nouveau.");
            } catch (Exception e) {
                failure = Tr.t("Mac injoignable : vérifie l'adresse et le Wi-Fi.");
            }
            String message = failure;
            android.util.Log.i("MirrorPair", "appairage " + (message == null ? "réussi" : "refusé : " + message));
            BUSY.set(false);
            activity.runOnUiThread(() -> {
                button.setEnabled(true);
                if (message != null) {
                    activity.setIntent(new Intent());     // un lien déjà essayé ne doit pas se remplir (et se retenter) tout seul
                    Toast.makeText(activity, message, Toast.LENGTH_LONG).show();
                } else {
                    activity.setIntent(new Intent());
                    paired.run();
                }
            });
        }).start();
    }

    /** Montre l'empreinte du Mac atteint et attend le oui ou le non (sur un autre fil que l'écran). Vrai : c'est le bon Mac. */
    private boolean confirmMac(String fingerprint) throws InterruptedException {
        if (fingerprint == null || fingerprint.length() < 16) return false;
        StringBuilder groups = new StringBuilder();
        for (int i = 0; i < 16; i += 4) groups.append(i == 0 ? "" : " ").append(fingerprint, i, i + 4);
        final String shown = groups.toString().toUpperCase(java.util.Locale.ROOT);
        final java.util.concurrent.CountDownLatch answered = new java.util.concurrent.CountDownLatch(1);
        final boolean[] yes = {false};
        activity.runOnUiThread(() -> new android.app.AlertDialog.Builder(activity)
                .setTitle(Tr.t("C'est bien ton Mac ?"))
                .setMessage(Tr.t("La fenêtre « Téléphone » du Mac affiche la même empreinte :") + "\n\n" + shown)
                .setPositiveButton(Tr.t("Oui, c'est la même"), (d, w) -> { yes[0] = true; answered.countDown(); })
                .setNegativeButton(Tr.t("Non"), (d, w) -> answered.countDown())
                .setOnCancelListener(d -> answered.countDown())
                .show());
        answered.await();
        return yes[0];
    }
}
