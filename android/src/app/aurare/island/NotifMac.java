package app.aurare.island;

import android.app.ActivityOptions;
import android.app.KeyguardManager;
import android.app.Notification;
import android.app.PendingIntent;
import android.app.RemoteInput;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Outline;
import android.graphics.PixelFormat;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewOutlineProvider;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.drawable.BitmapDrawable;
import android.os.SystemClock;
import android.util.Base64;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/** Les notifications du téléphone partagées avec le Mac : les lui envoyer, répondre et effacer depuis là-bas, et l'inverse. */
final class NotifMac {
    private NotifMac() { }

    static void tellMac(Context ctx, StatusBarNotification sbn, NotifCard.Content c) {
        if (!RemoteService.linked()) return;
        try {
            JSONArray lines = new JSONArray();
            for (String[] line : c.lines) lines.put(new JSONObject().put("from", line[0]).put("text", line[1]));
            String icon = "";
            Drawable d = NotifCard.picture(ctx, sbn);
            if (d != null) {
                Bitmap b = Bitmap.createBitmap(72, 72, Bitmap.Config.ARGB_8888);
                android.graphics.Rect old = d.copyBounds();
                d.setBounds(0, 0, 72, 72);
                d.draw(new android.graphics.Canvas(b));
                d.setBounds(old);
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                b.compress(Bitmap.CompressFormat.PNG, 100, out);
                if (out.size() < 30_000) icon = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP);
            }
            // Une photo de personne devant : le logo de l'app en petit dans son coin, comme sur Samsung et iPhone.
            String badge = "";
            if (sbn.getNotification().getLargeIcon() != null) {
                try {
                    Drawable app = ctx.getPackageManager().getApplicationIcon(sbn.getPackageName());
                    Bitmap b = Bitmap.createBitmap(48, 48, Bitmap.Config.ARGB_8888);
                    app.setBounds(0, 0, 48, 48);
                    app.draw(new android.graphics.Canvas(b));
                    java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                    b.compress(Bitmap.CompressFormat.PNG, 100, out);
                    if (out.size() < 20_000) badge = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP);
                } catch (android.content.pm.PackageManager.NameNotFoundException ignored) {
                }
            }
            remember(sbn);
            RemoteService.sendMac("phone_notif", new JSONObject().put("app", c.app).put("conv", c.conv).put("lines", lines).put("icon", icon).put("badge", badge)
                    .put("key", sbn.getKey()).put("reply", NotifCard.replyAction(sbn) != null));
        } catch (org.json.JSONException ignored) {
        }
    }

    static void tellGone(JSONArray keys) {
        if (keys.length() == 0 || !RemoteService.linked()) return;
        try {
            RemoteService.sendMac("notif_remove", new JSONObject().put("keys", keys));
        } catch (org.json.JSONException ignored) {
        }
    }

    // --- Le Mac garde une liste des notifications : répondre et effacer depuis là-bas, et l'inverse ---------

    /** Celles qu'on a passées au Mac, par leur repère (les 80 dernières). */
    static final Map<String, StatusBarNotification> known = new java.util.LinkedHashMap<String, StatusBarNotification>() {
        @Override protected boolean removeEldestEntry(Map.Entry<String, StatusBarNotification> e) { return size() > 80; }
    };

    static synchronized void remember(StatusBarNotification sbn) { known.put(sbn.getKey(), sbn); }
    static synchronized StatusBarNotification recall(String key) { return known.get(key); }
    static synchronized boolean forget(String key) { return known.remove(key) != null; }

    /** Effacées sur le Mac : elles partent d'ici aussi (l'originale, ou sa copie dans le volet). */
    static void removeFromMac(Context ctx, JSONArray keys) {
        for (int i = 0; keys != null && i < keys.length(); i++) {
            String key = keys.optString(i);
            if (!forget(key)) continue;
            ctx.getSystemService(android.app.NotificationManager.class).cancel(key, 1);
            PhoneWatch.cancel(key);
        }
    }

    /** Une réponse tapée sur le Mac : elle part par le bouton « Répondre » de la notification. */
    static void replyFromMac(Context ctx, String key, String message) {
        StatusBarNotification sbn = recall(key);
        Notification.Action action = sbn == null ? null : NotifCard.replyAction(sbn);
        if (action == null || message.isEmpty()) return;
        Intent fill = new Intent();
        Bundle results = new Bundle();
        for (RemoteInput in : action.getRemoteInputs()) results.putCharSequence(in.getResultKey(), message);
        RemoteInput.addResultsToIntent(action.getRemoteInputs(), fill, results);
        try {
            action.actionIntent.send(ctx, 0, fill);
        } catch (PendingIntent.CanceledException ignored) {
        }
    }
}
