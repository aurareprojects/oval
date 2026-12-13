package app.aurare.island;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.widget.Toast;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.json.JSONObject;

/**
 * « Partager → Island » depuis Apple Music : on envoie le lien au Mac, qui joue.
 * Aucun écran, juste un message ; le téléphone ne lit rien.
 */
public class ShareActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        String text = getIntent().getStringExtra(Intent.EXTRA_TEXT);
        Matcher link = Pattern.compile("https://music\\.apple\\.com/\\S+").matcher(text == null ? "" : text);
        SharedPreferences prefs = getSharedPreferences("island", MODE_PRIVATE);
        String host = prefs.getString("host", null), token = prefs.getString("token", null);
        if (!link.find()) {
            done("Partage un titre ou un album depuis Apple Music.");
        } else if (host == null || token == null) {
            done("Ouvre d'abord Island pour la connecter au Mac.");
        } else {
            String url = link.group();
            new Thread(() -> send(host, token, url)).start();
        }
    }

    private void send(String host, String token, String url) {
        String answer;
        try (Link link = new Link(host)) {
            link.send(new JSONObject().put("type", "auth").put("token", token));
            link.send(new JSONObject().put("type", "share").put("url", url));
            JSONObject message;
            do {
                message = link.read();
            } while (!"shared".equals(message.optString("type")) && !"error".equals(message.optString("type")));
            answer = "shared".equals(message.optString("type")) ? message.optString("text")
                    : "Le Mac a refusé : reconnecte l'appli.";
        } catch (Exception e) {
            android.util.Log.w("Island", "partage impossible", e);
            answer = "Mac injoignable.";
        }
        String text = answer;
        runOnUiThread(() -> done(text));
    }

    private void done(String text) {
        Toast.makeText(getApplicationContext(), text, Toast.LENGTH_LONG).show();
        finish();
    }
}
