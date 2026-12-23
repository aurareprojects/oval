package app.aurare.island;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.provider.Settings;

/**
 * « L'îlot est coupé » : le service d'accessibilité a tourné puis a disparu (Samsung l'arrête, ou un « Forcer l'arrêt »
 * l'a tué : Android le laisse alors allumé dans ses réglages mais ne le relance jamais).
 * Mirror ne peut pas le relancer seul : on le dit, avec un seul bouton qui ouvre la page des réglages.
 * Sans lui, l'îlot est une fenêtre ordinaire : pas d'écran de verrouillage, pas de HiFi ni de touche volume.
 */
final class AccessAlert {
    private static final String CHANNEL = "coupure";
    private static final int NOTE = 7;

    private AccessAlert() {}

    /** Le service a déjà tourné, ne tourne plus, et l'utilisateur n'a pas dit « plus me le dire ». */
    static boolean lost(Context ctx) {
        if (!Edition.full(ctx)) return false;
        SharedPreferences prefs = ctx.getSharedPreferences("island", Context.MODE_PRIVATE);
        return IslandService.instance == null && prefs.getBoolean("access.was", false) && !prefs.getBoolean("access.mute", false);
    }

    private static PendingIntent settings(Context ctx) {
        return PendingIntent.getActivity(ctx, 7, new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS), PendingIntent.FLAG_IMMUTABLE);
    }

    /** Pose ou retire la notification, selon l'état du service. Appelé au démarrage de la liaison et toutes les 3 minutes. */
    static void sync(Context ctx) {
        NotificationManager manager = ctx.getSystemService(NotificationManager.class);
        if (!lost(ctx)) { manager.cancel(NOTE); return; }
        manager.createNotificationChannel(new NotificationChannel(CHANNEL, Tr.t("Îlot coupé"), NotificationManager.IMPORTANCE_DEFAULT));
        Notification note = new Notification.Builder(ctx, CHANNEL)
                .setSmallIcon(android.R.drawable.ic_dialog_alert)
                .setContentTitle(Tr.t("L'îlot est coupé par Android"))
                .setContentText(Tr.t("Touche pour le réactiver (écran verrouillé, volume…)"))
                .setContentIntent(settings(ctx))
                .setAutoCancel(true)
                .build();
        manager.notify(NOTE, note);
    }

    /** À l'ouverture de Mirror : un message avec « Réactiver ». Le service met un instant à se lier, on attend un peu. */
    static void ask(Activity activity) {
        activity.getWindow().getDecorView().postDelayed(() -> {
            if (activity.isFinishing() || activity.isDestroyed() || !lost(activity)) return;
            new AlertDialog.Builder(activity, android.R.style.Theme_DeviceDefault_Dialog_Alert)
                    .setTitle(Tr.t("L'îlot est coupé"))
                    .setMessage(Tr.t("Android a arrêté le service de Mirror (souvent après « Forcer l'arrêt »). Sans lui, l'îlot ne s'affiche pas sur l'écran verrouillé. Dans la page qui s'ouvre, touche « Mirror, îlot » puis rallume-le."))
                    .setPositiveButton(Tr.t("Réactiver"), (d, w) -> activity.startActivity(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)))
                    .setNeutralButton(Tr.t("Plus me le dire"), (d, w) -> {
                        activity.getSharedPreferences("island", Context.MODE_PRIVATE).edit().putBoolean("access.mute", true).apply();
                        sync(activity);
                    })
                    .setNegativeButton(Tr.t("Plus tard"), null)
                    .show();
        }, 1800);
    }
}
