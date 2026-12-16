package app.aurare.island;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.RemoteInput;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInstaller;
import android.os.Bundle;
import android.widget.Toast;

/**
 * Ce qu'Android nous dit quand Mirror n'est pas à l'écran : une mise à jour posée (on relance la liaison avec
 * le Mac) ou qui attend un accord. Il porte aussi la notification d'essai des réglages.
 */
public class SystemReceiver extends BroadcastReceiver {
    static final String REPLY = "app.aurare.island.TEST_REPLY";
    static final int TEST_ID = 4242, UPDATE_ID = 4243;
    private static final String KEY = "reply";

    @Override public void onReceive(Context ctx, Intent intent) {
        String action = intent.getAction();
        NotificationManager manager = ctx.getSystemService(NotificationManager.class);
        if (Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)) {
            Tr.init(ctx);
            if (ctx.getSharedPreferences("island", Context.MODE_PRIVATE).getString("token", null) == null) return;
            try {
                ctx.startForegroundService(new Intent(ctx, RemoteService.class));
            } catch (RuntimeException ignored) {   // le service d'accessibilité la relancera
            }
        } else if (Updater.RESULT.equals(action)) {
            if (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -1) != PackageInstaller.STATUS_PENDING_USER_ACTION) return;
            Intent confirm = intent.getParcelableExtra(Intent.EXTRA_INTENT);
            if (confirm == null) return;
            Tr.init(ctx);
            manager.createNotificationChannel(new NotificationChannel("update", "Mirror", NotificationManager.IMPORTANCE_DEFAULT));
            manager.notify(UPDATE_ID, new Notification.Builder(ctx, "update").setSmallIcon(R.drawable.ic_stat)
                    .setContentTitle(Tr.t("Une mise à jour de Mirror attend ton accord")).setAutoCancel(true)
                    .setOnlyAlertOnce(true)
                    .setContentIntent(PendingIntent.getActivity(ctx, 4, confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE)).build());
        } else if (REPLY.equals(action)) {
            Bundle results = RemoteInput.getResultsFromIntent(intent);
            CharSequence text = results == null ? null : results.getCharSequence(KEY);
            manager.cancel(TEST_ID);
            Toast.makeText(ctx, "Réponse reçue : " + text, Toast.LENGTH_LONG).show();
        }
    }

    /** Une vraie notification, avec « Répondre », pour essayer l'îlot sans déranger personne. */
    static void test(Context ctx) {
        NotificationManager manager = ctx.getSystemService(NotificationManager.class);
        manager.createNotificationChannel(new NotificationChannel("test", "Essai", NotificationManager.IMPORTANCE_HIGH));
        PendingIntent send = PendingIntent.getBroadcast(ctx, 5, new Intent(ctx, SystemReceiver.class).setAction(REPLY),
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_MUTABLE);
        Notification.Action reply = new Notification.Action.Builder(null, "Répondre", send)
                .addRemoteInput(new RemoteInput.Builder(KEY).build()).build();
        manager.notify(TEST_ID, new Notification.Builder(ctx, "test").setSmallIcon(R.drawable.ic_stat)
                .setContentTitle("Claude").setContentText("Alors, ça sort bien de ta caméra ? Réponds-moi.")
                .setWhen(System.currentTimeMillis()).addAction(reply).build());
    }
}
