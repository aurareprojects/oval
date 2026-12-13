package app.aurare.island;

import android.Manifest;
import android.app.Activity;
import android.content.*;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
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
        prefs = getSharedPreferences("island", MODE_PRIVATE);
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
        if (Build.VERSION.SDK_INT >= 37) wanted.add("android.permission.ACCESS_LOCAL_NETWORK");
        if (!wanted.isEmpty()) requestPermissions(wanted.toArray(new String[0]), 1);
    }

    private void show() {
        Uri link = getIntent().getData();
        String linkHost = link == null ? null : link.getQueryParameter("host");
        String linkPin = link == null ? null : link.getQueryParameter("pin");
        String token = prefs.getString("token", null);
        // Android peut représenter un ancien lien (après une mise à jour) : un code
        // déjà utilisé ne doit pas redemander l'appairage.
        boolean newPin = linkPin != null && !linkPin.equals(prefs.getString("usedPin", null));
        if (token == null || newPin) form(linkHost, linkPin);
        else remote(token);
    }

    private void form(String linkHost, String linkPin) {
        web = null;
        int pad = (int) (28 * getResources().getDisplayMetrics().density);
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        box.setPadding(pad, pad, pad, pad);
        box.setBackgroundColor(Color.BLACK);

        TextView text = new TextView(this);
        text.setText("Sur le Mac : icône pilule → « Connecter mon téléphone »");
        text.setTextColor(Color.LTGRAY);
        text.setGravity(Gravity.CENTER);
        host = field("Adresse du Mac (192.168.…)", InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        host.setText(linkHost != null ? linkHost : prefs.getString("host", ""));
        pin = field("Code à 6 chiffres", InputType.TYPE_CLASS_NUMBER);
        if (linkPin != null) pin.setText(linkPin);
        Button connect = new Button(this);
        connect.setText("Connecter");
        connect.setOnClickListener(v -> pair(connect));

        for (View view : new View[] {text, host, pin, connect}) {
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-1, -2);
            params.bottomMargin = pad / 2;
            box.addView(view, params);
        }
        setContentView(box);
    }

    private EditText field(String hint, int type) {
        EditText field = new EditText(this);
        field.setHint(hint);
        field.setInputType(type);
        field.setTextColor(Color.WHITE);
        field.setHintTextColor(Color.GRAY);
        field.setGravity(Gravity.CENTER);
        return field;
    }

    private void pair(Button button) {
        String address = host.getText().toString().trim(), code = pin.getText().toString().trim();
        button.setEnabled(false);
        new Thread(() -> {
            String failure = null;
            try (Link link = new Link(address)) {
                link.send(new JSONObject().put("type", "pair").put("pin", code).put("name", Build.MODEL));
                JSONObject answer = link.read();
                if ("welcome".equals(answer.optString("type"))) {
                    prefs.edit().putString("host", address).putString("token", answer.getString("token"))
                            .putString("usedPin", code).apply();
                } else {
                    failure = "Code refusé : rouvre la fenêtre sur le Mac.";
                }
            } catch (javax.net.ssl.SSLException e) {
                failure = "Certificat du Mac non reconnu : installe-le d'abord.";
            } catch (Exception e) {
                failure = "Mac injoignable : vérifie l'adresse et le Wi-Fi.";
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

    private void remote(String token) {
        String address = prefs.getString("host", "");
        startForegroundService(new Intent(this, RemoteService.class));
        web = new WebView(this);
        web.setBackgroundColor(Color.BLACK);
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(true);
        // Le seul pont entre la page du Mac et le téléphone : l'interrupteur du mode miroir.
        web.addJavascriptInterface(new Bridge(), "Island");
        web.setWebViewClient(new WebViewClient() {
            // On reste sur la page du Mac.
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return !address.equals(request.getUrl().getHost());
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
        // Les marges vont sur un cadre : une WebView ignore son propre « padding ».
        FrameLayout frame = new FrameLayout(this);
        frame.setBackgroundColor(Color.BLACK);
        frame.addView(web);
        setContentView(frame);
        frame.setOnApplyWindowInsetsListener((view, insets) -> {
            android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.ime());
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return WindowInsets.CONSUMED;
        });
        // Le jeton passe après « # » : il n'est jamais envoyé dans la requête.
        web.loadUrl("https://" + address + ":" + Link.PAGE_PORT + "/#token=" + Uri.encode(token));
    }

    private final class Bridge {
        @JavascriptInterface public boolean mirrorOn() {
            return prefs.getBoolean("mirror", false) && Mirror.allowed(MainActivity.this);
        }

        @JavascriptInterface public void setMirror(boolean on) {
            prefs.edit().putBoolean("mirror", on).apply();
            runOnUiThread(() -> {
                if (on && !Mirror.allowed(MainActivity.this)) {
                    Toast.makeText(MainActivity.this, "Active « Island » dans la liste, puis reviens.", Toast.LENGTH_LONG).show();
                    startActivity(new Intent(android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS));
                } else {
                    startForegroundService(new Intent(MainActivity.this, RemoteService.class));
                }
            });
        }
    }

    /** Appli ouverte : les boutons de volume vont au Mac. */
    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        int code = event.getKeyCode();
        if (web != null && (code == KeyEvent.KEYCODE_VOLUME_UP || code == KeyEvent.KEYCODE_VOLUME_DOWN)) {
            if (event.getAction() == KeyEvent.ACTION_DOWN) {
                startForegroundService(new Intent(this, RemoteService.class)
                        .setAction(code == KeyEvent.KEYCODE_VOLUME_UP ? "volumeUp" : "volumeDown"));
            }
            return true;
        }
        return super.dispatchKeyEvent(event);
    }

    @Override protected void onResume() {
        super.onResume();
        // Jeton refusé ou oublié par le Mac : retour à l'appairage.
        if (web != null && prefs.getString("token", null) == null) show();
        Updater.check(this, prefs.getString("host", ""));
        // Au retour des réglages Android : le mode miroir démarre si l'accès vient d'être donné.
        if (web != null) startForegroundService(new Intent(this, RemoteService.class));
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
