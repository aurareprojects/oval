package app.aurare.island;

import static app.aurare.island.LiveRules.Kind.*;

public class LiveRulesTest {
    public static void main(String[] args) {
        is(CALL, LiveRules.of("com.google.android.dialer", "call", "ongoing", true, true, false, false), "appel en cours");
        is(CALL, LiveRules.of("com.whatsapp", "call", "voip", true, false, false, false), "appel WhatsApp");
        is(null, LiveRules.of("com.google.android.dialer", "call", "missed", false, false, false, false), "appel manqué");
        is(TIMER, LiveRules.of("com.google.android.deskclock", "", "Firing", true, true, true, false), "minuteur à compteur");
        is(ALARM, LiveRules.of("com.sec.android.app.clockpackage", "alarm", "notification_channel_firing_alarm_and_timer_in_dex", true, false, false, false), "minuteur ou réveil qui sonne (Samsung)");
        is(TIMER, LiveRules.of("com.google.android.deskclock", "", "Timers", true, false, false, false), "minuteur sans compteur déclaré");
        is(STOPWATCH, LiveRules.of("com.google.android.deskclock", "stopwatch", "x", true, false, false, false), "chrono par catégorie");
        is(STOPWATCH, LiveRules.of("com.google.android.deskclock", "", "Stopwatch", true, true, false, false), "chrono par canal");
        is(NAVIGATION, LiveRules.of("com.google.android.apps.maps", "navigation", "nav", true, false, false, false), "GPS");
        is(RECORD, LiveRules.of("com.google.android.apps.recorder", "", "rec", true, true, false, false), "dictaphone");
        is(RECORD, LiveRules.of("com.samsung.android.app.smartcapture", "navigation", "CHANNEL_ID_RECORDING_SCREEN", true, true, false, false), "enregistreur Samsung, même si sa catégorie dit trajet");
        is(NAVIGATION, LiveRules.of("com.google.android.apps.maps", "", "nav", true, false, false, false), "Maps");
        is(RECORD, LiveRules.of("com.android.systemui", "", "screen_record", true, false, false, false), "enregistrement d'écran");
        is(null, LiveRules.of("com.android.systemui", "", "battery", true, false, false, false), "autre notif du système");
        is(null, LiveRules.of("deezer.android.app", "transport", "player", true, true, false, true), "la musique a déjà l'îlot");
        is(null, LiveRules.of("com.ubercab", "progress", "trip", true, false, false, false), "notif en cours quelconque");
        is(TIMER, LiveRules.of("com.google.android.deskclock", "", "Timers", false, false, false, false), "minuteur Google, pas marqué en cours");
        is(null, LiveRules.of("com.google.android.deskclock", "", "Missed Alarms", false, false, false, false), "alarme manquée");
        same("300", String.valueOf(LiveRules.timerLeft("1 0|x10|RUNNING|19:34:08.030|0:05:00|0:00:00|\u23f30:05:00")));
        same("-1", String.valueOf(LiveRules.timerLeft("autre chose")));
        same("250 m", LiveRules.distance("Dans 250 m, tournez à droite"));
        same("1,2 km", LiveRules.distance("1,2 km · Rue de la Paix"));
        same("0.3 mi", LiveRules.distance("0.3 mi"));
        same("", LiveRules.distance("Tournez à droite dans 5 minutes"));
        same("", LiveRules.distance(null));
        same("0:00", LiveRules.clock(-3));
        same("1:15", LiveRules.clock(75));
        same("12:05", LiveRules.clock(725));
        same("1:02:05", LiveRules.clock(3725));
        // Le chiffre change à la seconde du compteur, pas à celle de l'horloge.
        if (LiveRules.nextTick(10_700, true, 5_000) != 715) throw new AssertionError("minuteur : 5,7 s restantes, change dans 0,7 s");
        if (LiveRules.nextTick(10_700, true, 5_700) != 1015) throw new AssertionError("minuteur : pile 5 s restantes, change dans 1 s");
        if (LiveRules.nextTick(5_300, false, 7_000) != 315) throw new AssertionError("chrono : 1,7 s écoulées, change dans 0,3 s");
        System.out.println("LiveRules : tout est bon");
    }

    private static void is(Object wanted, Object got, String what) {
        if (wanted != got) throw new AssertionError(what + " : " + got + " au lieu de " + wanted);
    }
    private static void same(String wanted, String got) {
        if (!wanted.equals(got)) throw new AssertionError("« " + got + " » au lieu de « " + wanted + " »");
    }
}
