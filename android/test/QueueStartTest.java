package app.aurare.island;

import java.util.Arrays;
import java.util.List;

public final class QueueStartTest {
    private static int failures;

    private static void check(String what, int expected, int got) {
        if (expected == got) return;
        failures++;
        System.out.println("ÉCHEC " + what + " : attendu " + expected + ", obtenu " + got);
    }

    public static void main(String[] args) {
        List<String> q = Arrays.asList("Avant", "En cours", "Suivant", "Après");
        check("numéro juste", 2, QueueStart.of(q, 1, "En cours"));
        check("numéro en retard d'un titre", 2, QueueStart.of(q, 0, "En cours"));
        check("numéro inconnu", 2, QueueStart.of(q, -1, "En cours"));
        check("titre inconnu : on croit le numéro", 2, QueueStart.of(q, 1, null));
        check("titre absent de la file", 1, QueueStart.of(q, 0, "Ailleurs"));
        check("même titre deux fois de suite", 1, QueueStart.of(Arrays.asList("Focus", "Focus", "B"), 0, "Focus"));
        check("parenthèses", 2, QueueStart.of(Arrays.asList("A", "Passat (feat. Maes)", "C"), 0, "Passat"));
        if (failures > 0) System.exit(1);
        System.out.println("QueueStart : tout passe");
    }
}
