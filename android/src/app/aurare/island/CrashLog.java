package app.aurare.island;

import android.content.Context;

/**
 * Garde la cause du dernier plantage (visible dans Réglages > « Voir ce que permet l'app qui joue » > Dernier incident),
 * puis laisse Android faire comme d'habitude. Sans ça, on ne sait jamais pourquoi l'appli a planté.
 */
final class CrashLog {
    private CrashLog() { }

    static void install(Context context) {
        final Context app = context.getApplicationContext();
        final Thread.UncaughtExceptionHandler before = Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler((thread, error) -> {
            try {
                StringBuilder text = new StringBuilder("Plantage (" + thread.getName() + ") : " + error);
                StackTraceElement[] frames = error.getStackTrace();
                for (int i = 0; i < Math.min(frames.length, 6); i++) text.append("\n  ").append(frames[i]);
                app.getSharedPreferences("island", Context.MODE_PRIVATE).edit().putString("crash.note", text.toString()).commit();
            } catch (Throwable ignored) { }
            if (before != null) before.uncaughtException(thread, error);
        });
    }
}
