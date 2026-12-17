package app.aurare.island;

import android.content.Context;
import android.content.Intent;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.os.SystemClock;
import android.view.HapticFeedbackConstants;
import android.view.View;

/** Secouer le téléphone, îlot ouvert, ouvre « Envoyer au Mac ». Le capteur n'est écouté que pendant que l'îlot est ouvert. */
final class Shake implements SensorEventListener {
    private final Context ctx;
    private final View feel;
    private final SensorManager sensors;
    private boolean on;
    private long first, last;
    private int jolts;

    Shake(Context context, View haptics) {
        ctx = context;
        feel = haptics;
        sensors = context.getSystemService(SensorManager.class);
    }

    void watch(boolean wanted) {
        if (wanted == on || sensors == null) return;
        on = wanted;
        jolts = 0;
        Sensor sensor = sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
        if (wanted && sensor != null) sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI);
        else sensors.unregisterListener(this);
    }

    @Override public void onSensorChanged(SensorEvent e) {
        float x = e.values[0], y = e.values[1], z = e.values[2];
        double g = Math.sqrt(x * x + y * y + z * z) / SensorManager.GRAVITY_EARTH;
        long t = SystemClock.elapsedRealtime();
        if (g < 2.2 || t - last < 120) return;
        if (jolts == 0 || t - first > 900) { jolts = 0; first = t; }
        last = t;
        if (++jolts < 3) return;                     // trois à-coups en moins d'une seconde : pas un faux pas
        jolts = 0;
        if (!RemoteService.linked()) return;
        watch(false);
        feel.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
        try {
            ctx.startActivity(new Intent(ctx, SendActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        } catch (RuntimeException ignored) {
        }
    }

    @Override public void onAccuracyChanged(Sensor sensor, int accuracy) { }
}
