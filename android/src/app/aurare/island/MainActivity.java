package app.aurare.island;

import android.Manifest;
import android.app.Activity;
import android.content.*;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.InputType;
import android.view.*;
import android.webkit.*;
import android.widget.*;
import org.json.JSONObject;

/** Premier lancement : adresse et code. Ensuite : la télécommande, servie par le Mac. */
public class MainActivity extends Activity {
    private SharedPreferences prefs;
    private WebView web;
    private EditText host, pin;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        Tr.init(this);
        CrashLog.install(this);
        prefs = getSharedPreferences("island", MODE_PRIVATE);
        Updater.watchCrashes(this);
        // Développement (émulateur seulement) : un faux titre pour voir l'îlot sans Mac (voir RemoteService.demo).
        if (emulator() && getIntent() != null && getIntent().hasExtra("demo")) {
            startForegroundService(new Intent(this, RemoteService.class).setAction("demo")
                    .putExtra("demo", getIntent().getStringExtra("demo"))
                    .putExtra("filedemo", getIntent().getStringExtra("filedemo"))
                    .putExtra("playing", getIntent().getBooleanExtra("playing", true)));
        }
        // Développement : lance le guidage sur un mot (--es guide "wi-fi") puis ouvre les Réglages.
        if (emulator() && getIntent() != null && getIntent().hasExtra("guide")) {
            final String w = getIntent().getStringExtra("guide").toLowerCase();
            new Handler(Looper.getMainLooper()).postDelayed(() -> {
                IslandService.startGuide(w); // après onResume, qui arrête tout guidage
                startActivity(new Intent(android.provider.Settings.ACTION_SETTINGS));
            }, 1500);
        }
        // Développement : règle le calibrage comme le font les boutons des réglages (--ef nudgeY 10).
        if (emulator() && getIntent() != null && getIntent().hasExtra("nudgeY")) {
            prefs.edit().putFloat("nudge.y", getIntent().getFloatExtra("nudgeY", 0)).apply();
            new android.os.Handler(getMainLooper()).postDelayed(RemoteService::recalibrate, 2500);
        }
        Experiments.resetOnce(this);
        askPermissions();
        show();
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        if (Updater.handle(this, intent)) return;
        setIntent(intent);
        show();
    }

    private void askPermissions() {
        java.util.List<String> wanted = new java.util.ArrayList<>();
        if (Build.VERSION.SDK_INT >= 33) wanted.add(Manifest.permission.POST_NOTIFICATIONS);
        if (Build.VERSION.SDK_INT >= 31 && Edition.full(this) && prefs.getBoolean("live.island", false)) wanted.add(Manifest.permission.BLUETOOTH_CONNECT);
        if (Build.VERSION.SDK_INT >= 37) wanted.add("android.permission.ACCESS_LOCAL_NETWORK");
        wanted.removeIf(p -> checkSelfPermission(p) == android.content.pm.PackageManager.PERMISSION_GRANTED);
        if (wanted.isEmpty()) return;
        // Première ouverture : on dit d'abord, en deux phrases, ce que Mirror demande et pourquoi (et ce qu'il ne demande pas).
        if (prefs.getBoolean("onboard.seen", false)) { requestPermissions(wanted.toArray(new String[0]), 1); return; }
        new android.app.AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
                .setTitle(Tr.t("Mirror, la télécommande de ton Mac"))
                .setMessage(Tr.t("Pour parler à ton Mac, Android va te demander deux autorisations : le réseau local (c'est le Wi-Fi de la maison) et les notifications (celle qui garde le lien ouvert).\n\nMirror ne lit ni tes messages, ni tes photos, ni ton écran. Les fonctions qui en ont besoin sont dans Réglages › Expérimental, éteintes tant que tu ne les allumes pas."))
                .setCancelable(false)
                .setPositiveButton(Tr.t("Continuer"), (d, w) -> {
                    prefs.edit().putBoolean("onboard.seen", true).apply();
                    requestPermissions(wanted.toArray(new String[0]), 1);
                })
                .show();
    }

    private String linkKey;                       // empreinte du Mac, donnée par le QR code

    private void show() {
        Uri link = getIntent().getData();
        String linkHost = link == null ? null : link.getQueryParameter("host");
        String linkPin = link == null ? null : link.getQueryParameter("pin");
        linkKey = link == null ? null : link.getQueryParameter("key");
        String token = prefs.getString("token", null);
        // Android peut représenter un ancien lien (après une mise à jour) : un code
        // déjà utilisé ne doit pas redemander l'appairage.
        boolean newPin = linkPin != null && !linkPin.equals(prefs.getString("usedPin", null));
        if (devPage() != null && token == null) token = "dev";   // développement : page de test
        if (token == null || newPin) form(linkHost, linkPin);
        else remote(token);
    }

    /** Écran de connexion : même dessin que la page d'installation (voir design/). */
    private void form(String linkHost, String linkPin) {
        web = null;
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER_HORIZONTAL);
        box.setPadding(dp(28), dp(92), dp(28), dp(28));

        View pill = new View(this);
        pill.setBackground(rounded(0xFF050507, 32));
        add(box, pill, dp(168), dp(64), 0);
        ImageView name = new ImageView(this);
        name.setImageResource(R.drawable.wordmark);
        name.setContentDescription("Mirror");
        add(box, name, dp(177), dp(58), 34);
        add(box, label(Tr.t("La télécommande de ton Mac"), 16, 0xFFB4B1C2), -1, -2, 14);

        host = field(Tr.t("Adresse du Mac (192.168....)"), InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        host.setText(linkHost != null ? linkHost : prefs.getString("host", ""));
        add(box, host, -1, dp(56), 72);
        pin = field(Tr.t("Code à 6 chiffres"), InputType.TYPE_CLASS_NUMBER);
        if (linkPin != null) pin.setText(linkPin);
        add(box, pin, -1, dp(56), 14);
        Button connect = new Button(this);
        connect.setText(Tr.t("Connecter"));
        connect.setAllCaps(false);
        connect.setTextSize(17);
        connect.setTextColor(Color.WHITE);
        connect.setStateListAnimator(null);
        connect.setBackground(rounded(0xFF8B5CF6, 18));
        connect.setOnClickListener(v -> pair(connect));
        add(box, connect, -1, dp(56), 14);
        add(box, label(Tr.t("Sur le Mac : Préférences → Téléphone"), 14, 0xFF8A8793), -1, -2, 24);

        // La lumière derrière, qui ne bouge pas quand le clavier fait défiler.
        FrameLayout frame = new FrameLayout(this);
        frame.setBackgroundColor(0xFF08080A);
        ImageView halo = new ImageView(this);
        halo.setImageResource(R.drawable.halo);
        halo.setScaleType(ImageView.ScaleType.FIT_START);
        halo.setAdjustViewBounds(true);
        frame.addView(halo, -1, -2);
        ScrollView scroll = new ScrollView(this);
        scroll.addView(box);
        frame.addView(scroll);
        setContentView(frame);
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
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
        TextView text = new TextView(this);
        text.setText(words);
        text.setTextSize(size);
        text.setTextColor(color);
        text.setGravity(Gravity.CENTER);
        return text;
    }

    private EditText field(String hint, int type) {
        EditText field = new EditText(this);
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
        button.setEnabled(false);
        // Empreinte du QR code, pour l'adresse qu'il donne ; tapée à la main : retenue à la connexion.
        Uri link_ = getIntent().getData();
        boolean scanned = link_ != null && address.equals(link_.getQueryParameter("host"));
        Pin trust = new Pin(scanned ? linkKey : null);
        new Thread(() -> {
            String failure = null;
            try (Link link = new Link(address, trust)) {
                link.send(new JSONObject().put("type", "pair").put("pin", code).put("name", RemoteService.deviceName(this)));
                JSONObject answer = link.read();
                if ("welcome".equals(answer.optString("type"))) {
                    prefs.edit().putString("host", address).putString("token", answer.getString("token"))
                            .putString("usedPin", code).putString("key", trust.seen).apply();
                } else {
                    failure = Tr.t("Code refusé : rouvre la fenêtre sur le Mac.");
                }
            } catch (javax.net.ssl.SSLException e) {
                failure = Tr.t("Ce n'est pas le Mac du QR code : scanne-le à nouveau.");
            } catch (Exception e) {
                failure = Tr.t("Mac injoignable : vérifie l'adresse et le Wi-Fi.");
            }
            String message = failure;
            runOnUiThread(() -> {
                button.setEnabled(true);
                if (message != null) {
                    Toast.makeText(this, message, Toast.LENGTH_LONG).show();
                } else {
                    setIntent(new Intent());
                    show();
                }
            });
        }).start();
    }

    /**
     * Page de test donnée en extra « url » (développement). Cette activité est ouverte à toute appli du téléphone, et la
     * page chargée reçoit le pont OvalApp : on ne l'accepte que sur l'émulateur, et seulement vers la machine de développement.
     */
    /** Les extras de développement (demo, guide, nudgeY, url) ne marchent que sur l'émulateur : l'activité est ouverte à toute appli. */
    private static boolean emulator() { return Build.HARDWARE.contains("ranchu") || Build.HARDWARE.contains("goldfish"); }

    private String devPage() {
        if (getIntent() == null) return null;
        String url = getIntent().getStringExtra("url");
        if (url == null || !emulator()) return null;
        String host = Uri.parse(url).getHost();
        return "10.0.2.2".equals(host) || "127.0.0.1".equals(host) ? url : null;
    }

    private void remote(String token) {
        String address = prefs.getString("host", "");
        if (devPage() == null) startForegroundService(new Intent(this, RemoteService.class));
        web = new WebView(this);
        web.setBackgroundColor(Color.BLACK);
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(true);
        web.setWebViewClient(new WebViewClient() {
            // On reste sur la page du Mac.
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return !"127.0.0.1".equals(request.getUrl().getHost());
            }
            /** La page des réglages vient de l'appli elle-même, pas du Mac : elle s'ouvre même sans lui. */
            @Override public android.webkit.WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                Uri u = request.getUrl();
                if (!"127.0.0.1".equals(u.getHost()) || u.getPort() != Link.PAGE_PORT) return null;
                String name = u.getPath() == null || u.getPath().equals("/") ? "remote.html" : u.getPath().substring(1);
                String type = name.endsWith(".html") ? "text/html" : name.endsWith(".css") ? "text/css"
                        : name.endsWith(".js") ? "text/javascript" : name.endsWith(".png") ? "image/png"
                        : name.endsWith(".webmanifest") ? "application/manifest+json" : null;
                if (type == null) return null;
                try {
                    return new android.webkit.WebResourceResponse(type, "utf-8", getAssets().open(name));
                } catch (java.io.IOException e) {
                    return null;                       // pas dans l'appli : on laisse le relais demander au Mac
                }
            }

            @Override public void onPageFinished(WebView view, String url) {
                sendBars();
            }
            @Override public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                if (request.isForMainFrame()) {
                    view.loadData("<body style='background:#000;color:#aaa;font-family:sans-serif;padding:40px;text-align:center'>"
                            + "Mac injoignable. Touche l'écran pour réessayer.</body>", "text/html", "utf-8");
                    view.setOnTouchListener((v, e) -> {
                        view.setOnTouchListener(null);
                        show();
                        return true;
                    });
                }
            }
        });
        // Ce que la page des réglages demande à l'appli (la page vient du Mac appairé, et lui seul).
        web.addJavascriptInterface(new Bridge(), "OvalApp");
        // Les marges vont sur un cadre : une WebView ignore son propre « padding ».
        FrameLayout frame = new FrameLayout(this);
        frame.setBackgroundColor(Color.BLACK);
        frame.addView(web);
        setContentView(frame);
        // La page passe sous les barres du téléphone : son dégradé les colore. On lui
        // donne leur hauteur pour qu'elle n'y mette rien d'important.
        Window window = getWindow();
        window.setDecorFitsSystemWindows(false);
        window.setStatusBarColor(Color.TRANSPARENT);
        window.setNavigationBarColor(Color.TRANSPARENT);
        window.setNavigationBarContrastEnforced(false);
        frame.setOnApplyWindowInsetsListener((view, insets) -> {
            android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars());
            int keyboard = insets.getInsets(WindowInsets.Type.ime()).bottom;
            view.setPadding(bars.left, 0, bars.right, keyboard);
            barTop = bars.top;
            barBottom = keyboard > 0 ? 0 : bars.bottom;
            sendBars();
            return WindowInsets.CONSUMED;
        });
        // La page arrive par le relais local ; le jeton passe après « # », jamais envoyé.
        if (getIntent() != null && devPage() != null) { web.loadUrl(devPage()); return; }
        try {
            Tunnel.start(address, prefs.getString("key", ""));
        } catch (java.io.IOException e) {
            Toast.makeText(this, Tr.t("Impossible d'ouvrir le relais : redémarre l'appli."), Toast.LENGTH_LONG).show();
            return;
        }
        // Développement : une page de test à la place du Mac (--es url http://10.0.2.2:8799/test2.html).
        if (getIntent() != null && devPage() != null) { web.loadUrl(devPage()); return; }
        web.loadUrl("http://127.0.0.1:" + Link.PAGE_PORT + "/#token=" + Uri.encode(token));
    }

    private int barTop, barBottom;

    /** Appelé par la page, hors du fil de l'interface. */
    private class Bridge {
        @JavascriptInterface public String info() {
            try {
                JSONObject info = new JSONObject()
                        .put("build", getPackageManager().getPackageInfo(getPackageName(), 0).getLongVersionCode())
                        .put("notifications", getSystemService(android.app.NotificationManager.class).areNotificationsEnabled())
                        .put("overlay", IslandService.instance != null || android.provider.Settings.canDrawOverlays(MainActivity.this))
                        .put("access", IslandService.instance != null)
                        // Le service a déjà tourné et ne tourne plus (Samsung le coupe tout seul) : la page propose de le réactiver.
                        .put("accessLost", IslandService.instance == null && prefs.getBoolean("access.was", false) && !prefs.getBoolean("access.mute", false))
                        .put("full", Edition.full(MainActivity.this))
                        .put("notifIsland", NotifCard.enabled(MainActivity.this))
                        .put("live", Live.enabled(MainActivity.this))
                        .put("media", Experiments.otherMedia(MainActivity.this))
                        .put("replace", OneUi.on(MainActivity.this))
                        .put("nudgeX", prefs.getFloat("nudge.x", Experiments.nudge("x"))).put("nudgeY", prefs.getFloat("nudge.y", Experiments.nudge("y")))
                        .put("nudgeW", prefs.getFloat("nudge.w", Experiments.nudge("w"))).put("nudgeH", prefs.getFloat("nudge.h", Experiments.nudge("h")))
                        .put("updateNote", prefs.getString("update.note", ""))
                        .put("crashNote", prefs.getString("crash.note", ""))
                        .put("maker", Build.MANUFACTURER == null ? "" : Build.MANUFACTURER.toLowerCase(java.util.Locale.ROOT))
                        .put("listener", android.provider.Settings.Secure.getString(getContentResolver(), "enabled_notification_listeners") != null
                                && android.provider.Settings.Secure.getString(getContentResolver(), "enabled_notification_listeners")
                                        .contains(getPackageName()));
                info.put("localNetwork", Build.VERSION.SDK_INT >= 37
                        ? checkSelfPermission("android.permission.ACCESS_LOCAL_NETWORK") == android.content.pm.PackageManager.PERMISSION_GRANTED
                        : JSONObject.NULL);
                return info.toString();
            } catch (Exception e) {
                return "null";
            }
        }

        /** Ce qui joue en ce moment (Mac ou téléphone), pour la pilule en haut des réglages. */
        @JavascriptInterface public String now() {
            Island island = RemoteService.islandNow();
            return island == null ? "null" : island.liveJson();
        }

        @JavascriptInterface public void dock(boolean on) { RemoteService.dock(on); }

        @JavascriptInterface public String pillSpot() {
            Island island = RemoteService.islandNow();
            if (island == null || web == null) return "null";
            int[] at = new int[2];
            web.getLocationOnScreen(at);
            float d = getResources().getDisplayMetrics().density;
            try {
                JSONObject spot = new JSONObject(island.pillSpot());
                return spot.put("x", spot.getDouble("x") - at[0] / d).put("y", spot.getDouble("y") - at[1] / d).toString();
            } catch (org.json.JSONException e) {
                return "null";
            }
        }

        @JavascriptInterface public void toggleReplace() { OneUi.toggle(MainActivity.this); }

        @JavascriptInterface public void setNotifIsland(boolean on) { prefs.edit().putBoolean("notifs.island", on).apply(); }
        @JavascriptInterface public void setLive(boolean on) {
            prefs.edit().putBoolean("live.island", on).apply();
            runOnUiThread(() -> Live.sync(MainActivity.this));
            // Batterie des écouteurs : l'autorisation « appareils à proximité » se demande ici, pas à l'installation.
            if (on && Build.VERSION.SDK_INT >= 31 && Edition.full(MainActivity.this))
                runOnUiThread(() -> requestPermissions(new String[] {Manifest.permission.BLUETOOTH_CONNECT}, 2));
        }
        @JavascriptInterface public void setMedia(boolean on) { prefs.edit().putBoolean("exp.media", on).apply(); PhoneWatch.refollow(); }

        /** La notification d'essai, deux secondes après le toucher. */
        @JavascriptInterface public void testNotif() {
            new android.os.Handler(getMainLooper()).postDelayed(() -> SystemReceiver.test(getApplicationContext()), 2000);
        }

        @JavascriptInterface public String language() { return Tr.code(); }
        @JavascriptInterface public String languageChoice() { return Tr.choice(); }
        @JavascriptInterface public void setLanguage(String choice) { Tr.setChoice(choice); }
        /** Après un changement de langue : l'îlot se redessine dans la nouvelle langue. */
        @JavascriptInterface public void relabel() { RemoteService.relabel(); }

        @JavascriptInterface public void openSettings() {
            runOnUiThread(() -> startActivity(new Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", getPackageName(), null))));
        }

        /** Cale l'îlot sur la caméra : `axis` x, y ou w (dp), `delta` en dp ; « reset » remet tout à zéro. */
        @JavascriptInterface public void nudge(String axis, float delta) {
            android.content.SharedPreferences.Editor edit = prefs.edit();
            if ("reset".equals(axis)) edit.remove("nudge.x").remove("nudge.y").remove("nudge.w").remove("nudge.h");
            else if ("x".equals(axis) || "y".equals(axis) || "w".equals(axis) || "h".equals(axis)) {
                String key = "nudge." + axis;
                boolean tall = "h".equals(axis);
                edit.putFloat(key, Math.max(tall ? -10 : -80, Math.min(tall ? 14 : 80, prefs.getFloat(key, Experiments.nudge(axis)) + delta)));
            }
            edit.apply();
            RemoteService.recalibrate();
        }

        /**
         * L'îlot ou le lecteur du système (Now Bar / notifications en direct de Samsung, etc.) double le nôtre :
         * on ne peut pas le couper à la place de la personne, mais on l'amène au bon réglage.
         * `which` : « notifications » (liste des notifications) ou « lock » (écran de verrouillage).
         */
        /** Ce qu'Android sait du lecteur du téléphone (pour comprendre ce que l'app permet). */
        @JavascriptInterface public String phoneDiag() { return PhoneWatch.diagnose(); }

        @JavascriptInterface public void openSystemIsland(String which) {
            runOnUiThread(() -> {
                String maker = Build.MANUFACTURER == null ? "" : Build.MANUFACTURER.toLowerCase(java.util.Locale.ROOT);
                // Guidage : entoure la ligne à toucher dans les Réglages (si le service d'accessibilité est actif).
                if ("lock".equals(which))
                    IslandService.startGuide("now bar", "now brief", "écran de verrouillage et aod", "écran de verrouillage", "lock screen");
                else
                    IslandService.startGuide("notifications en direct", "live notifications", "notifications en temps réel",
                            "lecteur multimédia", "media", "musique", "music");
                java.util.List<Intent> tries = new java.util.ArrayList<>();
                if ("lock".equals(which)) {
                    if (maker.contains("samsung")) {
                        tries.add(new Intent().setClassName("com.android.settings", "com.samsung.android.settings.lockscreen.LockScreenSettings"));
                        tries.add(new Intent().setClassName("com.android.settings", "com.android.settings.Settings$LockScreenSettingsActivity"));
                    }
                    tries.add(new Intent("android.settings.LOCK_SCREEN_SETTINGS"));
                    tries.add(new Intent(android.provider.Settings.ACTION_SECURITY_SETTINGS));
                } else {
                    tries.add(new Intent("android.settings.NOTIFICATION_SETTINGS"));
                }
                tries.add(new Intent(android.provider.Settings.ACTION_SETTINGS));
                for (Intent intent : tries) {
                    try {
                        startActivity(intent);
                        return;
                    } catch (RuntimeException ignored) {
                    }
                }
            });
        }

        /** « Plus me le dire » : jusqu'à la prochaine réactivation du service. */
        @JavascriptInterface public void muteAccessWarn() { prefs.edit().putBoolean("access.mute", true).apply(); }

        /** Le service d'accessibilité qui pose l'îlot au-dessus de la barre d'état. */
        @JavascriptInterface public void openAccessSettings() {
            runOnUiThread(() -> startActivity(new Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)));
        }

        /** Autoriser l'îlot à s'afficher par-dessus les autres applis. */
        @JavascriptInterface public void openOverlaySettings() {
            runOnUiThread(() -> startActivity(new Intent(android.provider.Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.fromParts("package", getPackageName(), null))));
        }

        /** L'accès aux notifications d'Android, qui laisse lire ce que joue le téléphone. */
        @JavascriptInterface public void openListenerSettings() {
            runOnUiThread(() -> startActivity(new Intent(android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)));
        }

        @JavascriptInterface public void update() {
            runOnUiThread(() -> {
                Toast.makeText(MainActivity.this, Tr.t("Téléchargement de la mise à jour…"), Toast.LENGTH_SHORT).show();
                Updater.force(MainActivity.this, prefs.getString("host", ""), prefs.getString("key", ""));
            });
        }

        @JavascriptInterface public void forget() {
            runOnUiThread(() -> {
                prefs.edit().remove("token").remove("host").remove("key").apply();
                stopService(new Intent(MainActivity.this, RemoteService.class));
                setIntent(new Intent());
                show();
            });
        }
    }

    private void sendBars() {
        if (web == null) return;
        float density = getResources().getDisplayMetrics().density;
        web.evaluateJavascript("document.documentElement.style.setProperty('--bar-top','" + Math.round(barTop / density)
                + "px');document.documentElement.style.setProperty('--bar-bottom','" + Math.round(barBottom / density)
                + "px');dispatchEvent(new Event('resize'))", null);
    }

    /** Appli ouverte : les boutons de volume vont au Mac. */
    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        int code = event.getKeyCode();
        if (web != null && !RemoteService.macIdle
                && (code == KeyEvent.KEYCODE_VOLUME_UP || code == KeyEvent.KEYCODE_VOLUME_DOWN)) {
            if (event.getAction() == KeyEvent.ACTION_DOWN) {
                startForegroundService(new Intent(this, RemoteService.class)
                        .setAction(code == KeyEvent.KEYCODE_VOLUME_UP ? "volumeUp" : "volumeDown"));
            }
            return true;
        }
        return super.dispatchKeyEvent(event);
    }

    // Quitter d'un swipe vers le haut : Android annule notre toucher dès les premiers pixels du geste, bien avant
    // onPause (mesuré : 0,1 s contre 3 s). La pilule part donc remonter à cet instant.
    private float downY;

    @Override public boolean dispatchTouchEvent(android.view.MotionEvent e) {
        int action = e.getActionMasked();
        if (action == android.view.MotionEvent.ACTION_DOWN) downY = e.getRawY();
        else if (action == android.view.MotionEvent.ACTION_CANCEL
                && downY > getResources().getDisplayMetrics().heightPixels - 56 * getResources().getDisplayMetrics().density) {
            leaving();
            // Geste abandonné (le doigt revient) : on est toujours là, elle redescend.
            getWindow().getDecorView().postDelayed(() -> { if (hasWindowFocus()) back(); }, 1800);
        }
        return super.dispatchTouchEvent(e);
    }

    @Override public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus);
        if (focus) back(); else leaving();
    }

    private void leaving() {
        if (web != null) web.evaluateJavascript("window.mirrorLeft && mirrorLeft()", null);
    }

    private void back() {
        if (web != null) web.evaluateJavascript("window.mirrorBack && mirrorBack()", null);
    }

    @Override protected void onResume() {
        super.onResume();
        RemoteService.calibrating(true);
        if (web != null) web.evaluateJavascript("window.mirrorBack && mirrorBack()", null);
        IslandService.stopGuide(); // retour dans Mirror : fin du guidage
        // Jeton refusé ou oublié par le Mac : retour à l'appairage.
        if (web != null && prefs.getString("token", null) == null) show();
        Updater.check(this, prefs.getString("host", ""), prefs.getString("key", ""));
    }

    @Override protected void onPause() {
        super.onPause();
        RemoteService.calibrating(false);
        leaving();
        // Filet : la page rend la vraie pilule à la fin de sa remontée ; si elle ne dessine plus, on la rend d'ici.
        getWindow().getDecorView().postDelayed(() -> { if (!hasWindowFocus()) RemoteService.dock(false); }, 360);
    }

    @Override public void onBackPressed() {
        if (web == null) {
            moveTaskToBack(true);
            return;
        }
        // La page ferme d'abord ce qui est ouvert ; sinon on quitte l'écran.
        web.evaluateJavascript("window.islandBack ? islandBack() : false", handled -> {
            if (!"true".equals(handled)) moveTaskToBack(true);
        });
    }
}
